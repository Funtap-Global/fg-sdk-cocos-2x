//
//  FGIAPManager.mm — U:IAP/FGIAPManager.cs (4.1.1-beta.3) trên StoreKit 1, mirror KA/iap/FGIAPManager.kt (README):
//  Unity IAP / Google Play Billing → SKProductsRequest + SKPaymentQueue; ConfirmPurchase (consume/acknowledge) →
//  finishTransaction (mọi loại); orderId / transactionId của Unity → `transactionIdentifier` (cũng là khoá fg_iap_granted).
//  Giao đồ TRƯỚC, confirm SAU: finishTransaction chỉ sau khi game đã nhận (callback lượt mua / PurchaseHandler) — đơn chưa
//  ai nhận thì GIỮ (StoreKit trả lại ở lần mở app sau), không bao giờ finish mà game chưa cộng đồ.
//  ⚠️ quirk 15: verify server bypass (khối verify-iap Unity để comment — endpoint ghi ở wiki iap, không port).
//  Lệch / khác nền tảng: `.claude/wiki/sources/delta-4.1.1-beta.3/ios.md`.
//
#import "FGIAPManager.h"
#import "FGIAPModels.h"
#import "../event/FGEvent.h"
#import "../util/FGCSharpFormat.h"
#import "../util/FGLogHelper.h"
#import "../util/FGMainThreadDispatcher.h"
#import "../util/FGPlayerprefHelper.h"
#import "../util/FGSDKDefines.h"

#if UNITY_IAP_ENABLE
#import <StoreKit/StoreKit.h>
#endif

#include <atomic>
#include <exception>
#include <functional>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

static NSString *const kFGIAPTag = @"FGIAP";
static NSString *const kFGIAPPacksResourceName = @"iap_packs"; // iap_packs.json — NSBundle thay assets (README)
// Android: SharedPreferences "FGSDK_IAP" → NSUserDefaults; key + format JSON map<productId,count> VERBATIM
static NSString *const kFGIAPOrdersKey = @"ConfirmedOrders";
static NSString *const kFGIAPPurchaseDeferredMessage = @"Purchase deferred: waiting for payment"; // U:…:75

/** ⇔ PurchaseRequest (U:FGIAPManager.cs:65-69) — lượt mua đang chờ của MỘT productId. */
struct FGIAPPurchaseRequest {
    std::function<void(FGPurchaseStatus, NSString *)> Callback;
    bool ReportPending = false;      // Purchase: báo Pending; BuyProduct: im lặng chờ
    bool SuccessWithOrderId = false; // BuyProduct: message thành công = transactionId (giao thức cũ `[ok, tx]` của port)
};

static BOOL sRegistered = NO;
static std::atomic<bool> sIsInitialized{false}; // Kotlin @Volatile

// Chỉ chạm trên main (callback StoreKit + API công khai đều đưa về main).
static NSMutableDictionary<NSString *, FGProductInfo *> *sProducts;  // productId → info
static NSMutableDictionary<NSString *, NSNumber *> *sTypeById;       // productId → loại (từ packs)
static NSMutableDictionary<NSString *, NSNumber *> *sOrders;         // ConfirmedOrders: productId → count
static std::unordered_map<std::string, FGIAPPurchaseRequest> sCallbacks;                 // _callbacks
static NSMutableDictionary<NSString *, NSDictionary<NSString *, id> *> *sTrackingParams; // _trackingParams
// Mọi callback RestorePurchase đang chờ restoreCompletedTransactions — gọi Restore lần 2 khi lần 1 chưa xong không được làm
// mất callback lần 1 (Promise script treo mãi); Android/Unity mỗi lần gọi đều nhận kết quả.
static std::vector<std::function<void(BOOL)>> sRestoreCbs;

static std::string FGIAPKey(NSString *productId) {
    const char *c = productId.UTF8String;
    return c ? std::string(c) : std::string();
}

/// ⇔ `try { f() } catch (Exception e)` quanh callback / handler của game — trả message khi ném.
template <typename F>
static NSString *_Nullable FGIAPTry(F &&f) {
    NSString *failure = nil;
    try {
        @try {
            f();
        } @catch (id ex) {
            failure = [ex isKindOfClass:NSException.class] ? (((NSException *)ex).reason ?: ((NSException *)ex).name)
                                                           : [ex description];
        }
    } catch (const std::exception &e) {
        failure = [NSString stringWithUTF8String:e.what()] ?: @"std::exception";
    } catch (...) {
        failure = @"unknown exception";
    }
    return failure;
}

/// ⇔ TakeCallback (U:…:444-451): lấy + xoá lượt mua đang chờ của productId.
static bool FGIAPTakeCallback(NSString *productId, FGIAPPurchaseRequest &out) {
    if (productId.length == 0) return false;
    auto it = sCallbacks.find(FGIAPKey(productId));
    if (it == sCallbacks.end()) return false;
    out = std::move(it->second);
    sCallbacks.erase(it);
    return true;
}

/// ⇔ FailCallback (U:…:453-457): bỏ tracking params + lượt mua rồi báo lỗi.
static void FGIAPFailCallback(NSString *productId, FGPurchaseStatus status, NSString *message) {
    if (productId != nil) [sTrackingParams removeObjectForKey:productId];
    FGIAPPurchaseRequest req;
    if (!FGIAPTakeCallback(productId, req) || !req.Callback) return;
    NSString *err = FGIAPTry([&] { req.Callback(status, message); });
    if (err != nil) FG_ERR(@"[IAP] callback %@ lỗi: %@", productId, err);
}

#if UNITY_IAP_ENABLE
static NSString *const kFGIAPGrantedKey = @"fg_iap_granted"; // U:…:76 — PlayerPrefs, transactionId nối '|'
static const NSUInteger kFGIAPGrantedMax = 50;              // U:…:77

static SKProductsRequest *sProductsRequest; // giữ strong — SKProductsRequest không tự retain khi chạy
static id sObserver;                        // FGIAPStoreObserver — giữ strong: addTransactionObserver KHÔNG retain observer
static BOOL sProductsFetchDone = NO;
static NSMutableArray<SKPaymentTransaction *> *sHeld;         // _heldOrders: đã trả tiền, game chưa nhận, CHƯA finish
static NSMutableSet<NSString *> *sHandledTransactions;        // _handledTransactions (cả phiên)

/// SKProductSubscriptionPeriod → ISO 8601 như Google `billingPeriod` (`P1W`, `P1M`, `P1Y`…). `times` nhân số đơn vị
/// (giá giới thiệu trả trước trọn gói: 1 lần cho `numberOfPeriods` kỳ).
static NSString *FGIAPPeriod(SKProductSubscriptionPeriod *p, NSInteger times) {
    if (p == nil) return @"";
    NSString *unit = @"M";
    switch (p.unit) {
        case SKProductPeriodUnitDay:   unit = @"D"; break;
        case SKProductPeriodUnitWeek:  unit = @"W"; break;
        case SKProductPeriodUnitMonth: unit = @"M"; break;
        case SKProductPeriodUnitYear:  unit = @"Y"; break;
    }
    return [NSString stringWithFormat:@"P%ld%@", (long)(p.numberOfUnits * MAX((NSInteger)1, times)), unit];
}
static NSMutableArray<SKPaymentTransaction *> *sBeforeFetch;  // `.purchased` về trước khi có danh sách product
static NSMutableArray<NSString *> *sGranted;                  // _granted (lazy)

/// ⇔ NotifyPending (U:…:459-465): chỉ lượt mua `Purchase` nhận Pending; lượt mua VẪN giữ (tiền về → cùng callback Success).
static void FGIAPNotifyPending(NSString *productId, NSString *message) {
    if (productId.length == 0) return;
    auto it = sCallbacks.find(FGIAPKey(productId));
    if (it == sCallbacks.end() || !it->second.ReportPending || !it->second.Callback) return;
    auto cb = it->second.Callback; // bản sao: callback có thể gọi Purchase lại (đổi map)
    NSString *err = FGIAPTry([&] { cb(FGPurchaseStatusPending, message); });
    if (err != nil) FG_ERR(@"[IAP] callback %@ lỗi: %@", productId, err);
}

/// "k=v, k=v" cho log (⇔ `string.Join(", ", param.Select(kv => $"{kv.Key}={kv.Value}"))`).
static NSString *FGIAPJoinParams(NSDictionary<NSString *, id> *param) {
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:param.count];
    [param enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
        [parts addObject:[NSString stringWithFormat:@"%@=%@", k, [FGCSharpFormat ToString:v] ?: @""]];
    }];
    return [parts componentsJoinedByString:@", "];
}

/// Đơn đang chờ PurchaseHandler async trả lời ("in-flight": không held, không granted). Token phân biệt câu trả lời của
/// lượt hỏi hiện tại với câu trả lời MUỘN của lượt hỏi cũ (game đổi handler ⇒ đơn quay về held rồi được hỏi lại).
@interface FGIAPInFlightOrder : NSObject
@property (nonatomic, strong) SKPaymentTransaction *Transaction;
@property (nonatomic, assign) long long Token;
@end

@implementation FGIAPInFlightOrder
@end

static NSMutableArray<FGIAPInFlightOrder *> *sInFlight;
static long long sInFlightSeq = 0;

/// Cùng một đơn (⇔ so `token` bên Android): cùng object, hoặc cùng transactionIdentifier.
static BOOL FGIAPSameTransaction(SKPaymentTransaction *a, SKPaymentTransaction *b) {
    if (a == b) return YES;
    NSString *ia = a.transactionIdentifier;
    return ia.length > 0 && [ia isEqualToString:b.transactionIdentifier];
}

/// SKError (StoreKit 1) → tên PurchaseFailureReason của Unity IAP (log + message khi lỗi không có mô tả) — cùng bộ tên bản
/// Android (FGIAPCore.ReasonOf).
static NSString *FGIAPReasonOf(NSError *_Nullable error) {
    if (error == nil || ![error.domain isEqualToString:SKErrorDomain]) return @"Unknown";
    switch (error.code) {
        case SKErrorPaymentCancelled:         return @"UserCancelled";
        case SKErrorPaymentNotAllowed:        return @"PurchasingUnavailable";
        case SKErrorStoreProductNotAvailable: return @"ProductUnavailable";
        case SKErrorPaymentInvalid:           return @"PaymentDeclined";
        default:                              return @"Unknown";
    }
}

/// U:FGIAPManager.cs:467-480 `ToStatus(PurchaseFailureReason)`.
static FGPurchaseStatus FGIAPToStatus(NSString *reason) {
    if ([reason isEqualToString:@"UserCancelled"]) return FGPurchaseStatusCancelled;
    if ([reason isEqualToString:@"PaymentDeclined"]) return FGPurchaseStatusPaymentDeclined;
    if ([reason isEqualToString:@"DuplicateTransaction"]) return FGPurchaseStatusAlreadyOwned;
    if ([reason isEqualToString:@"ProductUnavailable"]) return FGPurchaseStatusProductNotFound;
    if ([reason isEqualToString:@"PurchasingUnavailable"] || [reason isEqualToString:@"StoreNotConnected"])
        return FGPurchaseStatusStoreUnavailable;
    if ([reason isEqualToString:@"ExistingPurchasePending"]) return FGPurchaseStatusPending;
    return FGPurchaseStatusFailed;
}

static NSMutableArray<NSString *> *FGIAPGranted(void) {
    if (sGranted == nil) {
        NSString *raw = [FGPlayerprefHelper GetString:kFGIAPGrantedKey defaultValue:@""];
        sGranted = raw.length == 0 ? [NSMutableArray array] : [[raw componentsSeparatedByString:@"|"] mutableCopy];
    }
    return sGranted;
}

/** Delegate/observer StoreKit — instance ObjC riêng vì Kotlin object → class methods (README). */
@interface FGIAPStoreObserver : NSObject <SKProductsRequestDelegate, SKPaymentTransactionObserver>
@end
#endif

@interface FGIAPManager ()
+ (void)wireFacade;
+ (void)StartPurchase:(NSString *)productId
             location:(NSString *)location
             playMode:(NSString *)playMode
                level:(NSInteger)level
              offerId:(NSString *_Nullable)offerId
             callback:(std::function<void(FGPurchaseStatus, NSString *)>)callback
        reportPending:(BOOL)reportPending
   successWithOrderId:(BOOL)successWithOrderId;
+ (void)restorePurchases:(std::function<void(BOOL)>)cb;
+ (NSInteger)GetPurchaseCount:(NSString *)productId;
+ (BOOL)IsPurchased:(NSString *)productId;
#if UNITY_IAP_ENABLE
+ (void)initBilling;
+ (FGIAPPacks *)loadPacks;
+ (void)fetchProducts;
+ (void)cacheProduct:(SKProduct *)product;
+ (NSArray<NSDictionary *> *)offersOf:(SKProduct *)product
                                type:(FGProductType)type
                         priceString:(NSString *)priceString
                         priceMicros:(long long)priceMicros
                           formatter:(NSNumberFormatter *)fmt;
+ (void)onProductsFetched;
+ (void)onProductsFetchFinished;
+ (void)fetchPurchases:(std::function<void(BOOL)>)cb;
+ (void)reloadPurchases;
+ (void)handleTransaction:(SKPaymentTransaction *)t;
+ (void)OnPurchasePending:(SKPaymentTransaction *)t;
+ (void)DeliverPending:(SKPaymentTransaction *)t;
+ (void)OnHandlerDone:(long long)token transaction:(SKPaymentTransaction *)t granted:(BOOL)granted;
+ (void)Hold:(SKPaymentTransaction *)t;
+ (void)FinishGrant:(SKPaymentTransaction *)t
          productId:(NSString *)productId
      transactionId:(NSString *)transactionId
            orderId:(NSString *)orderId;
+ (void)FlushHeldOrders;
+ (void)OnPurchaseHandlerChanged;
+ (void)OnPurchaseDeferred:(SKPaymentTransaction *)t;
+ (void)OnPurchaseFailed:(SKPaymentTransaction *)t;
+ (void)processRestored:(SKPaymentTransaction *)t;
+ (void)fireTrackingSuccess:(NSString *)productId orderId:(NSString *)orderId;
+ (void)confirmOrder:(NSString *)productId transaction:(SKPaymentTransaction *)t;
+ (BOOL)IsGranted:(NSString *)transactionId;
+ (void)MarkGranted:(NSString *)transactionId;
+ (void)onRestoreFinished:(BOOL)success error:(nullable NSError *)error;
+ (void)loadOrders;
+ (void)saveOrders;
#endif
@end

@implementation FGIAPManager

+ (NSString *)PurchaseDeferredMessage { return kFGIAPPurchaseDeferredMessage; }

// ── Bootstrap ────────────────────────────────────────────────────────────────
+ (void)register {
    if (sRegistered) return;
    sRegistered = YES;
    sProducts = [NSMutableDictionary dictionary];
    sTypeById = [NSMutableDictionary dictionary];
    sOrders = [NSMutableDictionary dictionary];
    sTrackingParams = [NSMutableDictionary dictionary];
    [self wireFacade]; // wire luôn kể cả guard tắt (mirror Kotlin) — mua sẽ trả NotInitialized
#if !UNITY_IAP_ENABLE
    NSLog(@"[%@] UNITY_IAP_ENABLE=false → IAP off", kFGIAPTag);
#else
    sHeld = [NSMutableArray array];
    sHandledTransactions = [NSMutableSet set];
    sBeforeFetch = [NSMutableArray array];
    sInFlight = [NSMutableArray array];
    // U:…:146-147 — đặt / đổi PurchaseHandler → giao lại đơn đang giữ.
    FGEvent::IAP::PurchaseHandlerChanged.add([] { [FGIAPManager OnPurchaseHandlerChanged]; });
    [self loadOrders];
    [self initBilling];
#endif
}

+ (void)wireFacade {
    // U:…:544-549 — BuyProduct = StartPurchase(reportPending: false), callback bool = (status == Success).
    FGEvent::IAP::BuyProduct = [](NSString *productId, NSString *location, NSString *playMode, NSInteger level,
                                  NSString *offerId, std::function<void(BOOL, NSString *)> cb) {
        std::function<void(FGPurchaseStatus, NSString *)> adapter = [cb](FGPurchaseStatus status, NSString *message) {
            if (cb) cb(status == FGPurchaseStatusSuccess, message);
        };
        [FGIAPManager StartPurchase:productId location:location playMode:playMode level:level offerId:offerId
                           callback:adapter reportPending:NO successWithOrderId:YES];
    };
    // U:…:551-555 — Purchase = StartPurchase(reportPending: true).
    FGEvent::IAP::Purchase = [](NSString *productId, NSString *location, NSString *playMode, NSInteger level,
                                NSString *offerId, std::function<void(FGPurchaseStatus, NSString *)> cb) {
        [FGIAPManager StartPurchase:productId location:location playMode:playMode level:level offerId:offerId
                           callback:cb reportPending:YES successWithOrderId:NO];
    };
    // Lệch Unity có chủ ý — dict khớp Kotlin FGProductInfo.ToMap.
    FGEvent::IAP::GetProductInfo = [](NSString *productId) -> NSDictionary * {
        FGProductInfo *info = productId.length ? sProducts[productId] : nil;
        return info ? [info toDict] : nil;
    };
    FGEvent::IAP::GetProductTitle = [](NSString *productId) -> NSString * {
        FGProductInfo *info = productId ? sProducts[productId] : nil;
        return info ? info.title : @"";
    };
    // ⚠️ localizedPriceString (kèm ký hiệu tiền tệ)
    FGEvent::IAP::GetProductPrice = [](NSString *productId) -> NSString * {
        FGProductInfo *info = productId ? sProducts[productId] : nil;
        return info ? info.priceString : @"";
    };
    FGEvent::IAP::RestorePurchase = [](std::function<void(BOOL)> cb) {
        [FGIAPManager restorePurchases:std::move(cb)];
    };
    FGEvent::IAP::IsPurchased = [](NSString *productId) -> BOOL { return [FGIAPManager IsPurchased:productId]; };
    FGEvent::IAP::GetPurchaseCount = [](NSString *productId) -> NSInteger {
        return [FGIAPManager GetPurchaseCount:productId];
    };
}

// ── Buy ──────────────────────────────────────────────────────────────────────
/** U:FGIAPManager.cs:557-609. */
+ (void)StartPurchase:(NSString *)productId
             location:(NSString *)location
             playMode:(NSString *)playMode
                level:(NSInteger)level
              offerId:(NSString *)offerId
             callback:(std::function<void(FGPurchaseStatus, NSString *)>)callback
        reportPending:(BOOL)reportPending
   successWithOrderId:(BOOL)successWithOrderId {
    // Callback / handler chạy trên main như Unity — game có thể gọi từ thread khác; state IAP chỉ chạm trên main.
    if (!NSThread.isMainThread) {
        NSString *p = [productId copy];
        NSString *l = [location copy];
        NSString *pm = [playMode copy];
        NSString *o = [offerId copy];
        std::function<void(FGPurchaseStatus, NSString *)> cb = std::move(callback);
        [FGMainThreadDispatcher enqueue:^{
            [FGIAPManager StartPurchase:p location:l playMode:pm level:level offerId:o callback:cb
                          reportPending:reportPending successWithOrderId:successWithOrderId];
        }];
        return;
    }

    if (productId.length == 0) {
        NSString *err = FGIAPTry([&] {
            if (callback) callback(FGPurchaseStatusProductNotFound, @"Please register item IAP PACK");
        });
        if (err != nil) FG_ERR(@"[IAP] callback lỗi: %@", err);
        return;
    }

    FGIAPPurchaseRequest req;
    req.Callback = std::move(callback);
    req.ReportPending = reportPending;
    req.SuccessWithOrderId = successWithOrderId;
    sCallbacks[FGIAPKey(productId)] = std::move(req); // lượt mua mới của cùng gói thay lượt cũ (y Unity)
    sTrackingParams[productId] = @{
        @"location": location ?: @"",
        @"play_mode": playMode ?: @"",
        @"level": @(level),
    };

    if (!sIsInitialized.load()) {
        [FGLogHelper Error:@"[IAP] BuyProduct FAIL. Not initialized."];
        FGIAPFailCallback(productId, FGPurchaseStatusNotInitialized, @"BuyProduct FAIL. Not initialized.");
        return;
    }

#if UNITY_IAP_ENABLE
    FGProductInfo *info = sProducts[productId];
    SKProduct *product = [info.details isKindOfClass:[SKProduct class]] ? (SKProduct *)info.details : nil;
    if (product == nil) {
        FG_ERR(@"[IAP] Product %@ not found!", productId);
        FGIAPFailCallback(productId, FGPurchaseStatusProductNotFound, @"Product not found");
        return;
    }

    // Gói này còn đơn đã trả tiền mà game chưa nhận → giao luôn qua lượt mua này, KHÔNG addPayment (user trả 2 lần).
    SKPaymentTransaction *held = nil;
    for (SKPaymentTransaction *t in sHeld) {
        if ([t.payment.productIdentifier isEqualToString:productId]) { held = t; break; }
    }
    if (held != nil) {
        FG_LOG(@"[IAP] %@ có đơn đã trả tiền chưa giao — giao luôn, không mua lại.", productId);
        [sHeld removeObject:held];
        [self DeliverPending:held];
        return;
    }

    // Unity chặn mọi loại != Consumable; port giữ chỉ NonConsumable: ConfirmedOrders của port không biết subscription hết
    // hạn → chặn subscription thì user không gia hạn lại được.
    if (info.type == FGProductTypeNonConsumable && [self IsPurchased:productId]) {
        FG_WARN(@"[IAP] Product %@ already purchased!", productId);
        FGIAPFailCallback(productId, FGPurchaseStatusAlreadyOwned, @"Product already owned");
        return;
    }

    // offerId (lệch Unity có chủ ý, mirror Kotlin FGIAPPricing.Pick): rỗng = offer đang hiện; phải có trong offers, không
    // thì báo ProductNotFound thay vì lặng lẽ mua giá khác. "introductory" vẫn addPayment thường — Apple tự áp giá giới
    // thiệu nếu user đủ điều kiện (StoreKit 1 không chọn offer được); promotional offer cần chữ ký server ⇒ không hỗ trợ.
    if (offerId.length > 0) {
        BOOL known = NO;
        for (NSDictionary *o in info.offers) {
            if ([o[@"offerId"] isKindOfClass:NSString.class] && [o[@"offerId"] isEqualToString:offerId]) { known = YES; break; }
        }
        if (!known) {
            FG_ERR(@"[IAP] Offer %@ of %@ not found!", offerId, productId);
            FGIAPFailCallback(productId, FGPurchaseStatusProductNotFound, @"Offer not found");
            return;
        }
    }

    FG_LOG(@"[IAP] Initiating purchase: %@", productId);
    FGEvent::IAP::OnPurchaseProcessing.invoke(productId);
    // addPayment không trả lỗi đồng bộ — lỗi về qua updatedTransactions (.failed).
    [[SKPaymentQueue defaultQueue] addPayment:[SKPayment paymentWithProduct:product]];
#endif
}

// ── Restore ──────────────────────────────────────────────────────────────────
/** U:FGIAPManager.cs:659-676 — chỉ tải lại danh sách đơn, KHÔNG chạy lại luồng mua. */
+ (void)restorePurchases:(std::function<void(BOOL)>)cb {
    if (!NSThread.isMainThread) {
        std::function<void(BOOL)> heldCb = std::move(cb);
        [FGMainThreadDispatcher enqueue:^{ [FGIAPManager restorePurchases:heldCb]; }];
        return;
    }
    if (!sIsInitialized.load()) {
        [FGLogHelper Error:@"[IAP] RestorePurchases FAIL. Not initialized."];
        FGEvent::IAP::OnRestorePurchasesCompleted.invoke(NO);
        if (cb) cb(NO);
        return;
    }
#if UNITY_IAP_ENABLE
    // StoreKit 1: restoreCompletedTransactions — `.restored` chỉ khôi phục ConfirmedOrders + finish (processRestored),
    // callback khi restoreCompletedTransactionsFinished / FailedWithError (observer).
    if (cb) sRestoreCbs.push_back(std::move(cb));
    [[SKPaymentQueue defaultQueue] restoreCompletedTransactions];
#endif
}

+ (void)CheckPendingPurchases {
    [FGMainThreadDispatcher enqueue:^{
#if UNITY_IAP_ENABLE
        if (!sIsInitialized.load()) {
            [FGLogHelper Warning:@"[IAP] CheckPendingPurchases: not ready."];
            return;
        }
        [FGLogHelper Log:@"[IAP] Checking pending purchases..."];
        [FGIAPManager FlushHeldOrders];
        [FGIAPManager reloadPurchases];
#else
        [FGLogHelper Warning:@"[IAP] CheckPendingPurchases: not ready."];
#endif
    }];
}

// ── Getter ───────────────────────────────────────────────────────────────────
/** ConfirmedOrders persist (đơn vừa confirm trong phiên được cộng ngay ở confirmOrder ⇔ _sessionConfirmed). */
+ (NSInteger)GetPurchaseCount:(NSString *)productId {
    if (productId.length == 0) return 0;
    return sOrders[productId].integerValue;
}

+ (BOOL)IsPurchased:(NSString *)productId { return [self GetPurchaseCount:productId] > 0; }

#if UNITY_IAP_ENABLE

// ── Init: packs + billing ────────────────────────────────────────────────────
+ (void)initBilling {
    FGIAPPacks *packs = [self loadPacks];
    if (!packs) {
        NSLog(@"[%@] iap_packs.json thiếu/parse lỗi", kFGIAPTag);
        FGEvent::IAP::OnIAPInitialized.invoke(NO);
        return;
    }
    for (NSString *pid in packs.consumablePack) sTypeById[pid] = @(FGProductTypeConsumable);
    for (NSString *pid in packs.nonConsumablePack) sTypeById[pid] = @(FGProductTypeNonConsumable);
    for (NSString *pid in packs.subscriptionPack) sTypeById[pid] = @(FGProductTypeSubscription);

    // ≈ StoreController.Connect: StoreKit không có bước connect — addTransactionObserver xong fetch luôn (giao dịch chưa
    // finish về ngay qua updatedTransactions, được hoãn tới khi có danh sách product).
    sObserver = [[FGIAPStoreObserver alloc] init];
    [[SKPaymentQueue defaultQueue] addTransactionObserver:sObserver];
    [self fetchProducts];
}

+ (FGIAPPacks *)loadPacks {
    NSString *path = [[NSBundle mainBundle] pathForResource:kFGIAPPacksResourceName ofType:@"json"];
    if (!path) return nil;
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:nil];
    if (!data) return nil;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![json isKindOfClass:[NSDictionary class]]) return nil; // mirror runCatching.getOrNull
    return [FGIAPPacks fromDict:(NSDictionary *)json];
}

+ (void)fetchProducts {
    // StoreKit query 1 request cho TẤT CẢ productId (không tách INAPP/SUBS như Billing)
    if (sTypeById.count == 0) { [self onProductsFetched]; return; } // mirror remaining==0
    NSSet<NSString *> *ids = [NSSet setWithArray:sTypeById.allKeys];
    sProductsRequest = [[SKProductsRequest alloc] initWithProductIdentifiers:ids];
    sProductsRequest.delegate = sObserver;
    [sProductsRequest start];
}

+ (void)cacheProduct:(SKProduct *)product {
    NSString *pid = product.productIdentifier;
    NSNumber *typeNum = pid ? sTypeById[pid] : nil;
    if (!typeNum) return; // mirror typeById[id] ?: return
    // formattedPrice Billing → NSNumberFormatter currencyStyle + priceLocale (kèm ký hiệu tiền tệ)
    NSNumberFormatter *fmt = [[NSNumberFormatter alloc] init];
    fmt.numberStyle = NSNumberFormatterCurrencyStyle;
    fmt.locale = product.priceLocale;
    NSString *priceString = [fmt stringFromNumber:product.price] ?: @"";
    // priceAmountMicros Billing → price * 1e6; llround tránh sai số float khi cast
    long long priceMicros = (long long)llround(product.price.doubleValue * 1e6);
    NSString *currency = [product.priceLocale objectForKey:NSLocaleCurrencyCode] ?: @"";
    FGProductInfo *info = [[FGProductInfo alloc] initWithProductId:pid
                                                              type:(FGProductType)typeNum.integerValue
                                                             title:(product.localizedTitle ?: @"")
                                                       priceString:priceString
                                                       priceMicros:priceMicros
                                                          currency:currency
                                                           details:product];
    info.offers = [self offersOf:product type:info.type priceString:priceString priceMicros:priceMicros formatter:fmt];
    sProducts[pid] = info;
}

/**
 * Offer cho `getProductInfo` (lệch Unity có chủ ý, cùng hình JSON với Kotlin FGOffer.ToMap).
 *
 * KHÁC Android có chủ ý: `priceString` LUÔN là giá thường, giá giới thiệu chỉ nằm trong `offers`. StoreKit 1 trả
 * `introductoryPrice` cho MỌI user, kể cả người đã dùng trial — lấy nó làm giá chính là hiện giá mà Apple sẽ không thu
 * (Google thì chỉ trả offer user đủ điều kiện). Promotional offer (`discounts`) cần chữ ký server ⇒ không liệt kê.
 * Gói consumable / non-consumable: StoreKit không có cơ chế giảm giá ⇒ chỉ một offer giá thường.
 */
+ (NSArray<NSDictionary *> *)offersOf:(SKProduct *)product
                                type:(FGProductType)type
                         priceString:(NSString *)priceString
                         priceMicros:(long long)priceMicros
                           formatter:(NSNumberFormatter *)fmt {
    id null = NSNull.null;
    NSDictionary *regular = nil;
    if (type == FGProductTypeSubscription && product.subscriptionPeriod != nil) {
        regular = @{ @"price": priceString, @"priceMicros": @(priceMicros),
                     @"billingPeriod": FGIAPPeriod(product.subscriptionPeriod, 1),
                     @"billingCycleCount": @0, @"recurrenceMode": @1 };
    }
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    [out addObject:@{ @"offerId": null, @"basePlanId": null, @"price": priceString, @"priceMicros": @(priceMicros),
                      @"discountPercent": null, @"tags": @[], @"phases": regular ? @[ regular ] : @[] }];

    SKProductDiscount *intro = type == FGProductTypeSubscription ? product.introductoryPrice : nil;
    if (intro != nil && regular != nil) {
        BOOL upFront = intro.paymentMode == SKProductDiscountPaymentModePayUpFront;
        NSInteger cycles = upFront ? 1 : MAX((NSInteger)1, (NSInteger)intro.numberOfPeriods);
        long long introMicros = intro.paymentMode == SKProductDiscountPaymentModeFreeTrial
            ? 0 : (long long)llround(intro.price.doubleValue * 1e6);
        NSString *introPrice = [fmt stringFromNumber:@(introMicros / 1e6)] ?: @"";
        NSDictionary *phase = @{ @"price": introPrice, @"priceMicros": @(introMicros),
                                 @"billingPeriod": FGIAPPeriod(intro.subscriptionPeriod, upFront ? (NSInteger)intro.numberOfPeriods : 1),
                                 @"billingCycleCount": @(cycles), @"recurrenceMode": @(cycles > 1 ? 2 : 3) };
        id pct = null;
        if (priceMicros > 0 && introMicros < priceMicros) {
            NSInteger v = (NSInteger)llround((priceMicros - introMicros) * 100.0 / priceMicros);
            pct = @(MIN((NSInteger)100, MAX((NSInteger)1, v)));
        }
        [out addObject:@{ @"offerId": @"introductory", @"basePlanId": null, @"price": introPrice,
                          @"priceMicros": @(introMicros), @"discountPercent": pct, @"tags": @[],
                          @"phases": @[ phase, regular ] }];
    }
    return out;
}

/** U:…:312-332 — cache xong → OnIAPInitialized(true) → FetchPurchases; rồi mới xử lý đơn đã về sớm. */
+ (void)onProductsFetched {
    sProductsRequest = nil;
    sIsInitialized.store(true);
    FGEvent::IAP::OnIAPInitialized.invoke(YES);
    [self fetchPurchases:nullptr];
    [self onProductsFetchFinished];
}

/**
 * Đơn `.purchased` về trước khi có danh sách product (StoreKit đẩy giao dịch chưa finish ngay khi add observer) được hoãn
 * tới đây — Unity IAP chỉ giao đơn sau khi fetch product, và iap_sdk cần giá/tiền tệ. Fetch lỗi cũng xử lý (giá = 0).
 */
+ (void)onProductsFetchFinished {
    sProductsFetchDone = YES;
    NSArray<SKPaymentTransaction *> *early = [sBeforeFetch copy];
    [sBeforeFetch removeAllObjects];
    for (SKPaymentTransaction *t in early) [self OnPurchasePending:t];
}

// ── FetchPurchases ───────────────────────────────────────────────────────────
/**
 * ⇔ StoreController.FetchPurchases → OnPurchasesFetched (U:…:338-343): StoreKit 1 không có query — danh sách đơn đã
 * confirm = ConfirmedOrders (persist); đơn chưa finish StoreKit tự đẩy qua updatedTransactions (→ OnPurchasePending).
 */
+ (void)reloadPurchases {
    [FGLogHelper Log:@"[IAP] Purchases fetched successfully!"];
}

/** Init-time (mirror Kotlin fetchPurchases): như trên + cb + OnRestorePurchasesCompleted(true). */
+ (void)fetchPurchases:(std::function<void(BOOL)>)cb {
    [self reloadPurchases];
    if (cb) cb(YES);
    FGEvent::IAP::OnRestorePurchasesCompleted.invoke(YES);
}

// ── Transactions ─────────────────────────────────────────────────────────────
+ (void)handleTransaction:(SKPaymentTransaction *)t {
    switch (t.transactionState) {
        case SKPaymentTransactionStatePurchasing: // đang xử lý — bỏ qua
            break;
        case SKPaymentTransactionStateDeferred:   // Ask to Buy ⇔ OnPurchaseDeferred (Google PENDING)
            [self OnPurchaseDeferred:t];
            break;
        case SKPaymentTransactionStatePurchased:  // ⇔ OnPurchasePending (đơn đã trả tiền, chờ confirm)
            if (!sProductsFetchDone) {
                if (![sBeforeFetch containsObject:t]) [sBeforeFetch addObject:t];
                break;
            }
            [self OnPurchasePending:t];
            break;
        case SKPaymentTransactionStateFailed:
            [self OnPurchaseFailed:t];
            break;
        case SKPaymentTransactionStateRestored:
            [self processRestored:t];
            break;
    }
}

/** U:FGIAPManager.cs:349-376. */
+ (void)OnPurchasePending:(SKPaymentTransaction *)t {
    NSString *productId = t.payment.productIdentifier;
    if (productId.length == 0) {
        [FGLogHelper Error:@"[IAP] OnPurchasePending: No product ID found."];
        FGEvent::IAP::OnPurchaseFailed.invoke(@"unknown", @"No product ID found in order");
        return;
    }

    NSString *transactionId = t.transactionIdentifier ?: @"";
    if (transactionId.length > 0) {
        if ([sHandledTransactions containsObject:transactionId]) {
            FG_LOG(@"[IAP] %@: giao dịch đang được xử lý — bỏ qua lần gọi trùng.", productId);
            return;
        }
        [sHandledTransactions addObject:transactionId];
    }

    if ([self IsGranted:transactionId]) {
        FG_LOG(@"[IAP] %@: giao dịch đã giao đồ từ trước — chỉ confirm.", productId);
        // Chết giữa MarkGranted và lưu ConfirmedOrders → non-consumable vẫn phải hiện là đã mua.
        NSNumber *typeNum = sTypeById[productId];
        if (typeNum != nil && typeNum.integerValue != FGProductTypeConsumable && sOrders[productId] == nil) {
            sOrders[productId] = @1;
            [self saveOrders];
        }
        [[SKPaymentQueue defaultQueue] finishTransaction:t];
        return;
    }

    FG_LOG(@"[IAP] Purchase pending: %@", productId);
    FGEvent::IAP::OnPurchaseProcessing.invoke(productId);
    [self DeliverPending:t];
}

/**
 * U:FGIAPManager.cs:378-424 — 1) lượt mua của gói → Success → FinishGrant; 2) PurchaseHandler của game → YES → FinishGrant;
 * 3) không ai nhận → GIỮ (chưa finish). Handler port là async: chờ trả lời thì đơn "in-flight".
 */
+ (void)DeliverPending:(SKPaymentTransaction *)t {
    NSString *productId = t.payment.productIdentifier ?: @"";
    NSString *transactionId = t.transactionIdentifier ?: @"";
    NSString *orderId = transactionId; // iOS: orderId = transactionIdentifier

    FGIAPPurchaseRequest req;
    if (FGIAPTakeCallback(productId, req)) {
        NSString *message = req.SuccessWithOrderId ? orderId : @"Buy Success";
        NSString *err = FGIAPTry([&] { if (req.Callback) req.Callback(FGPurchaseStatusSuccess, message); });
        if (err != nil) FG_ERR(@"[IAP] BuyProduct callback %@ lỗi: %@", productId, err);

        [self FinishGrant:t productId:productId transactionId:transactionId orderId:orderId];
        return;
    }

    auto handler = FGEvent::IAP::PurchaseHandler; // bản sao: handler có thể đặt lại handler
    if (handler) {
        long long token = ++sInFlightSeq;
        FGIAPInFlightOrder *entry = [[FGIAPInFlightOrder alloc] init];
        entry.Transaction = t;
        entry.Token = token;
        [sInFlight addObject:entry];

        std::function<void(BOOL)> done = [token, t](BOOL granted) {
            [FGMainThreadDispatcher enqueue:^{ [FGIAPManager OnHandlerDone:token transaction:t granted:granted]; }];
        };
        NSString *err = FGIAPTry([&] { handler(productId, orderId, done); });
        if (err != nil) {
            FG_ERR(@"[IAP] PurchaseHandler %@ lỗi: %@", productId, err);
            [self OnHandlerDone:token transaction:t granted:NO]; // ⇔ granted = false → giữ (bỏ qua nếu đã kịp trả lời)
        }
        return;
    }

    [self Hold:t];
}

/**
 * Câu trả lời của PurchaseHandler async: YES → FinishGrant; NO → giữ. Trả lời MUỘN (token không còn: handler đã đổi nên đơn
 * đã quay về held / đang hỏi lại handler mới): YES mà đơn vẫn chưa giao thì vẫn FinishGrant — game đã cộng đồ, để đơn nằm
 * lại held là lượt mua / handler sau giao lần 2. NO muộn, hoặc đơn đã giao rồi (done lần 2) ⇒ bỏ. Mirror Android
 * FGIAPCore.OnHandlerResult.
 */
+ (void)OnHandlerDone:(long long)token transaction:(SKPaymentTransaction *)t granted:(BOOL)granted {
    FGIAPInFlightOrder *entry = nil;
    for (FGIAPInFlightOrder *e in sInFlight) {
        if (e.Token == token) { entry = e; break; }
    }
    if (entry != nil) {
        [sInFlight removeObject:entry];
        SKPaymentTransaction *tx = entry.Transaction;
        if (granted) {
            NSString *transactionId = tx.transactionIdentifier ?: @"";
            [self FinishGrant:tx productId:(tx.payment.productIdentifier ?: @"") transactionId:transactionId orderId:transactionId];
        } else {
            [self Hold:tx];
        }
        return;
    }

    NSString *productId = t.payment.productIdentifier ?: @"";
    NSString *transactionId = t.transactionIdentifier ?: @"";
    BOOL stillPending = NO;
    for (SKPaymentTransaction *h in sHeld) {
        if (FGIAPSameTransaction(h, t)) { stillPending = YES; break; }
    }
    for (FGIAPInFlightOrder *e in sInFlight) {
        if (FGIAPSameTransaction(e.Transaction, t)) { stillPending = YES; break; }
    }
    if (!granted || !stillPending) {
        FG_LOG(@"[IAP] %@ (%@): PurchaseHandler trả lời muộn — bỏ qua.", productId, transactionId);
        return;
    }
    FG_LOG(@"[IAP] %@ (%@): PurchaseHandler trả lời muộn nhưng game đã nhận — confirm.", productId, transactionId);
    // Lượt hỏi lại (nếu có) thành thừa: trả lời của nó về sau rơi vào nhánh "muộn" ở trên.
    NSMutableArray<FGIAPInFlightOrder *> *dup = [NSMutableArray array];
    for (FGIAPInFlightOrder *e in sInFlight) {
        if (FGIAPSameTransaction(e.Transaction, t)) [dup addObject:e];
    }
    [sInFlight removeObjectsInArray:dup];
    NSMutableArray<SKPaymentTransaction *> *heldDup = [NSMutableArray array];
    for (SKPaymentTransaction *h in sHeld) {
        if (FGIAPSameTransaction(h, t)) [heldDup addObject:h];
    }
    [sHeld removeObjectsInArray:heldDup];
    [self FinishGrant:t productId:productId transactionId:transactionId orderId:transactionId];
}

/** U:…:420-423. */
+ (void)Hold:(SKPaymentTransaction *)t {
    if (![sHeld containsObject:t]) [sHeld addObject:t];
    FG_WARN(@"[IAP] %@ (%@) đã trả tiền nhưng game chưa nhận — giữ đơn, chưa confirm. "
            @"Giao khi game gọi SetPurchaseHandler hoặc BuyProduct lại gói này.",
            t.payment.productIdentifier ?: @"", t.transactionIdentifier ?: @"");
}

/** U:FGIAPManager.cs:426-433 — đánh dấu đã giao TRƯỚC khi finish: chết giữa chừng thì lần sau chỉ finish, không giao 2 lần. */
+ (void)FinishGrant:(SKPaymentTransaction *)t
          productId:(NSString *)productId
      transactionId:(NSString *)transactionId
            orderId:(NSString *)orderId {
    [sHeld removeObject:t];
    [self MarkGranted:transactionId];
    [self confirmOrder:productId transaction:t];
    [self fireTrackingSuccess:productId orderId:orderId];
    // Port giữ payload (productId, transactionId) — bridge `iap.completed [productId, tx]` (Unity truyền receipt).
    FGEvent::IAP::OnPurchaseCompleted.invoke(productId, orderId);
}

/** U:…:435-442. */
+ (void)FlushHeldOrders {
    if (sHeld.count == 0) return;
    NSArray<SKPaymentTransaction *> *held = [sHeld copy];
    [sHeld removeAllObjects];
    for (SKPaymentTransaction *t in held) [self DeliverPending:t];
}

/**
 * PurchaseHandlerChanged: đơn đang chờ handler cũ → về held → giao lại hết với handler mới. Trả lời muộn của handler cũ:
 * YES mà đơn chưa giao vẫn FinishGrant, NO bị bỏ (OnHandlerDone).
 */
+ (void)OnPurchaseHandlerChanged {
    for (FGIAPInFlightOrder *e in sInFlight) {
        if (![sHeld containsObject:e.Transaction]) [sHeld addObject:e.Transaction];
    }
    [sInFlight removeAllObjects];
    [self FlushHeldOrders];
}

/** U:FGIAPManager.cs:482-487 — Ask to Buy: lượt mua giữ nguyên; tiền về trong phiên → `.purchased` → cùng callback Success. */
+ (void)OnPurchaseDeferred:(SKPaymentTransaction *)t {
    NSString *productId = t.payment.productIdentifier.length > 0 ? t.payment.productIdentifier : @"unknown";
    FG_WARN(@"[IAP] Purchase deferred — chờ thanh toán: %@", productId);
    FGIAPNotifyPending(productId, kFGIAPPurchaseDeferredMessage);
}

/** U:FGIAPManager.cs:503-540. */
+ (void)OnPurchaseFailed:(SKPaymentTransaction *)t {
    NSString *productId = t.payment.productIdentifier;
    if (productId.length == 0 && sCallbacks.size() == 1) {
        productId = [NSString stringWithUTF8String:sCallbacks.begin()->first.c_str()];
    }
    if (productId.length == 0) productId = @"unknown";

    NSError *error = t.error;
    NSString *reason = FGIAPReasonOf(error);
    FGPurchaseStatus status = FGIAPToStatus(reason);
    NSString *details = error.localizedDescription ?: @"";

    FG_ERR(@"[IAP] Purchase failed: %@, Reason: %@, Details: %@ (SKError %ld)", productId, reason, details,
           (long)(error ? error.code : 0));
    if (FGLogHelper.Enabled) {
        // Unity chỉ log (TODO bắn iap_purchase_failed) — port giữ y vậy.
        NSMutableDictionary<NSString *, id> *param =
            [@{ @"product_id": productId, @"reason": reason, @"details": details } mutableCopy];
        NSDictionary<NSString *, id> *trackingParam = sTrackingParams[productId];
        if (trackingParam != nil) [param addEntriesFromDictionary:trackingParam];
        FG_LOG(@"[IAP] Track iap_purchase_failed: %@", FGIAPJoinParams(param));
    }

    // ⇔ `failedOrder.Details ?? FailureReason.ToString()` — message của OnPurchaseFailed / callback (BuyProduct `[false, msg]`).
    NSString *errMsg = details.length > 0 ? details : reason;
    auto it = sCallbacks.find(FGIAPKey(productId));
    if (status == FGPurchaseStatusPending && it != sCallbacks.end() && it->second.ReportPending) {
        // ExistingPurchasePending của Unity — StoreKit 1 không có lỗi tương ứng, giữ nhánh cho đủ hợp đồng.
        auto cb = it->second.Callback;
        NSString *err = FGIAPTry([&] { if (cb) cb(FGPurchaseStatusPending, errMsg); });
        if (err != nil) FG_ERR(@"[IAP] callback %@ lỗi: %@", productId, err);
    } else {
        FGIAPFailCallback(productId, status, errMsg);
    }
    FGEvent::IAP::OnPurchaseFailed.invoke(productId, errMsg);

    // StoreKit bắt buộc finish giao dịch lỗi (không có tiền để giữ).
    [[SKPaymentQueue defaultQueue] finishTransaction:t];
}

/** Restored — chỉ khôi phục ConfirmedOrders (orders[id]=1 nếu chưa có) + finish, KHÔNG chạy luồng mua / callback. */
+ (void)processRestored:(SKPaymentTransaction *)t {
    NSString *pid = t.payment.productIdentifier ?: t.originalTransaction.payment.productIdentifier;
    if (pid && sOrders[pid] == nil) { sOrders[pid] = @1; [self saveOrders]; }
    [[SKPaymentQueue defaultQueue] finishTransaction:t];
}

/**
 * U:FGIAPManager.cs:954-991 — iap_sdk → CHỈ Firebase {product_id, value(localizedPrice), currency(iso), transaction_id
 * (transactionIdentifier của chính đơn), + location/play_mode/level của lượt mua}; `in_app_purchase` CHỈ iOS, cùng params.
 */
+ (void)fireTrackingSuccess:(NSString *)productId orderId:(NSString *)orderId {
    @try {
        FGProductInfo *info = sProducts[productId];
        NSMutableDictionary<NSString *, id> *param = [NSMutableDictionary dictionary];
        param[@"product_id"] = productId;
        param[@"value"] = @(info ? info.localizedPrice : 0.0);
        param[@"currency"] = info.currency ?: @"";
        param[@"transaction_id"] = orderId ?: @"";
        NSDictionary<NSString *, id> *trackingParam = sTrackingParams[productId];
        if (trackingParam != nil) [param addEntriesFromDictionary:trackingParam];
        [sTrackingParams removeObjectForKey:productId];

        if (FGLogHelper.Enabled) FG_LOG(@"[IAP] Track iap_sdk: %@", FGIAPJoinParams(param));
        if (FGEvent::Tracking::LogEventWithParams) {
            FGEvent::Tracking::LogEventWithParams(@"iap_sdk", param); // overload không provider → CHỈ Firebase
            FGEvent::Tracking::LogEventWithParams(@"in_app_purchase", param);
        }
        // af_purchase: PurchaseConnector tự bắn (không gọi thủ công)
    } @catch (id e) {
        FG_ERR(@"[IAP] Tracking fire failed: %@", [e isKindOfClass:NSException.class] ? ((NSException *)e).reason : e);
    }
}

/** ⇔ ConfirmOrder + _sessionConfirmed: orders++ (IsPurchased/Count thấy ngay) → finishTransaction (≈ consume/acknowledge). */
+ (void)confirmOrder:(NSString *)productId transaction:(SKPaymentTransaction *)t {
    if (productId.length > 0) {
        sOrders[productId] = @(sOrders[productId].intValue + 1);
        [self saveOrders];
    }
    [[SKPaymentQueue defaultQueue] finishTransaction:t];
}

// ── Granted (U:FGIAPManager.cs:630-654) ──────────────────────────────────────
+ (BOOL)IsGranted:(NSString *)transactionId {
    return transactionId.length > 0 && [FGIAPGranted() containsObject:transactionId];
}

+ (void)MarkGranted:(NSString *)transactionId {
    NSMutableArray<NSString *> *granted = FGIAPGranted();
    if (transactionId.length == 0 || [granted containsObject:transactionId]) return;

    [granted addObject:transactionId];
    if (granted.count > kFGIAPGrantedMax) [granted removeObjectsInRange:NSMakeRange(0, granted.count - kFGIAPGrantedMax)];
    [FGPlayerprefHelper SetString:kFGIAPGrantedKey value:[granted componentsJoinedByString:@"|"]];
    // ⇔ PlayerPrefs.Save(): finishTransaction chạy ngay sau — mất dấu này mà app chết trước finish là giao 2 lần.
    [[NSUserDefaults standardUserDefaults] synchronize];
}

+ (void)onRestoreFinished:(BOOL)success error:(NSError *)error {
    FG_LOG(@"[IAP] RestorePurchases result: %@, Error: %@", success ? @"True" : @"False",
           error.localizedDescription ?: @"");
    // U:…:669-674 — event trước, callback sau (như Android). Lấy hết callback đang chờ ra trước khi gọi: callback có thể
    // gọi Restore lại.
    std::vector<std::function<void(BOOL)>> cbs;
    cbs.swap(sRestoreCbs);
    FGEvent::IAP::OnRestorePurchasesCompleted.invoke(success);
    for (auto &cb : cbs) {
        NSString *err = FGIAPTry([&] { cb(success); });
        if (err != nil) FG_ERR(@"[IAP] RestorePurchases callback lỗi: %@", err);
    }
}

// ── ConfirmedOrders persistence ──────────────────────────────────────────────
+ (void)loadOrders {
    NSString *json = [[NSUserDefaults standardUserDefaults] stringForKey:kFGIAPOrdersKey];
    if (!json) return;
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) return;
    id map = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![map isKindOfClass:[NSDictionary class]]) return;
    [(NSDictionary *)map enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
        // mirror Kotlin Gson Map<String, Double> → toInt
        if ([k isKindOfClass:[NSString class]] && [v isKindOfClass:[NSNumber class]])
            sOrders[(NSString *)k] = @([(NSNumber *)v intValue]);
    }];
}

+ (void)saveOrders {
    NSData *data = [NSJSONSerialization dataWithJSONObject:sOrders options:0 error:nil];
    if (!data) return;
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    [[NSUserDefaults standardUserDefaults] setObject:json forKey:kFGIAPOrdersKey];
}

#endif // UNITY_IAP_ENABLE

@end

#if UNITY_IAP_ENABLE

@implementation FGIAPStoreObserver

// spec §14 — callback StoreKit về queue bất kỳ → marshal FGMainThreadDispatcher trước khi chạm state/gọi game

- (void)productsRequest:(SKProductsRequest *)request didReceiveResponse:(SKProductsResponse *)response {
    [FGMainThreadDispatcher enqueue:^{
        for (SKProduct *p in response.products) [FGIAPManager cacheProduct:p];
        for (NSString *invalid in response.invalidProductIdentifiers)
            NSLog(@"[%@] product id không có trên App Store Connect: %@", kFGIAPTag, invalid);
        FG_LOG(@"[IAP] Products fetched: %lu", (unsigned long)response.products.count);
        [FGIAPManager onProductsFetched];
    }];
}

- (void)request:(SKRequest *)request didFailWithError:(NSError *)error {
    [FGMainThreadDispatcher enqueue:^{
        // mirror nhánh billing setup fail Kotlin: log + OnIAPInitialized(false)
        NSLog(@"[%@] SKProductsRequest fail: %@", kFGIAPTag, error);
        sProductsRequest = nil;
        FGEvent::IAP::OnIAPInitialized.invoke(NO);
        [FGIAPManager onProductsFetchFinished];
    }];
}

- (void)paymentQueue:(SKPaymentQueue *)queue updatedTransactions:(NSArray<SKPaymentTransaction *> *)transactions {
    [FGMainThreadDispatcher enqueue:^{
        for (SKPaymentTransaction *t in transactions) [FGIAPManager handleTransaction:t];
    }];
}

- (void)paymentQueueRestoreCompletedTransactionsFinished:(SKPaymentQueue *)queue {
    [FGMainThreadDispatcher enqueue:^{
        [FGIAPManager onRestoreFinished:YES error:nil];
    }];
}

- (void)paymentQueue:(SKPaymentQueue *)queue restoreCompletedTransactionsFailedWithError:(NSError *)error {
    [FGMainThreadDispatcher enqueue:^{
        NSLog(@"[%@] restoreCompletedTransactions fail: %@", kFGIAPTag, error);
        [FGIAPManager onRestoreFinished:NO error:error];
    }];
}

@end

#endif // UNITY_IAP_ENABLE
