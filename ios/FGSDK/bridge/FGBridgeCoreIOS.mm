//
//  FGBridgeCoreIOS.mm — mirror 1:1 KA/bridge/FGBridgeCore.kt (Unity 4.1.1-beta.3, engine-agnostic).
//
//  73 method dây (4.1.1-beta.3: + purchase / setPurchaseHandler / purchaseHandlerResult) + wiring event nằm ở đây; glue
//  theo engine chỉ nối kênh vào `emit` / `handle:` (xem header).
//  Đặc tả: `.claude/wiki/sources/impl-4.1.0/AG6-bridge.md` §7 · test hành vi tham chiếu: FGBridgeCoreTest.kt.
//
#import "FGBridgeCoreIOS.h"
#import "../FGSDKIOS.h"
#import "../ads/FGAds.h"
#import "../event/FGEvent.h"
#import "../event/FGPublicEvent.h"
#import "../event/FGAdsInfo.h"
#import "../event/FGEventTypes.h"
#import "../init/FGInitStateMachine.h"
#import "../util/FGCSharpFormat.h"
#import "../util/FGMainThreadDispatcher.h"
#import "../util/FGLogHelper.h"

#include <climits>
#include <cmath>
#include <cstring>
#include <exception>
#include <vector>

static void (^gEmit)(NSString *) = nil;

/**
 * PurchaseHandler qua script — câu hỏi đang chờ script trả lời. Mỗi đơn (productId + orderId) chỉ có MỘT câu hỏi treo trên
 * một kênh `emit`: wrapper trả lời mọi event nhận được bằng handler HIỆN TẠI của nó, nên hỏi lại cùng đơn (đặt lại handler
 * ⇒ đơn in-flight quay về held rồi giao lại) khi event cũ còn trong hàng là game cộng đồ 2 lần. Mirror Android
 * FGBridgeCore.PurchaseAsk. Chỉ chạm trên main (handle: đưa về main; IAP gọi handler trên main).
 */
@interface FGBridgePurchaseAsk : NSObject
@property (nonatomic, copy) NSString *OrderKey;
@property (nonatomic, strong) id Channel;               // block emit lúc hỏi — so con trỏ: engine gắn lại kênh ⇒ hỏi mới
@property (nonatomic, copy) void (^Done)(BOOL granted); // done MỚI NHẤT của đơn (giao lại ⇒ trỏ sang done mới)
@end

@implementation FGBridgePurchaseAsk
@end

static NSMutableDictionary<NSString *, FGBridgePurchaseAsk *> *gPurchaseAsks = nil; // id → câu hỏi
static NSMutableDictionary<NSString *, NSString *> *gPurchaseAskByOrder = nil;      // "productId\norderId" → id
static long long gPurchaseSeq = 0;

// Gson của bản Android không escape "/" — giữ JSON ra giống hệt (URL trong chuỗi RC / params lồng).
static const NSJSONWritingOptions kFGJsonOut = NSJSONWritingWithoutEscapingSlashes;

// ── JSON ─────────────────────────────────────────────────────────────────────
/// NSDictionary / NSArray → chuỗi JSON gọn (⇔ JsonElement.toString). Không hợp lệ (NaN…) → nil, không ném.
static NSString *_Nullable fgJsonText(id obj) {
    if (obj == nil || ![NSJSONSerialization isValidJSONObject:obj]) return nil;
    NSError *e = nil;
    NSData *d = [NSJSONSerialization dataWithJSONObject:obj options:kFGJsonOut error:&e];
    if (d == nil) return nil;
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

/// NSJSONSerialization ném NSInvalidArgumentException với NaN/Inf → đổi sang null thay vì làm hỏng cả event.
static id fgNum(double d) {
    return std::isfinite(d) ? (id)@(d) : (id)NSNull.null;
}

static BOOL fgIsBool(id v) { return [FGCSharpFormat IsBool:v]; }

/// ⇔ `JsonPrimitive.asString` (m / cb / phần tử providers): chuỗi giữ nguyên, số → văn bản, bool → "true"/"false".
static NSString *_Nullable fgPrimText(id v) {
    if ([v isKindOfClass:NSString.class]) return (NSString *)v;
    if ([v isKindOfClass:NSNumber.class]) {
        if (fgIsBool(v)) return [v boolValue] ? @"true" : @"false";
        return [(NSNumber *)v stringValue];
    }
    return nil;
}

// ── Outbound (mirror ret / fail / push / pushInfo / pushArgs / emitObj) ──────────────
static void fgEmitObj(NSString *event, NSDictionary *_Nullable body) {
    void (^out)(NSString *) = gEmit;
    if (out == nil) return;
    NSMutableDictionary *o = [NSMutableDictionary dictionaryWithObject:event forKey:@"e"];
    if (body.count > 0) [o addEntriesFromDictionary:body];
    NSString *json = fgJsonText(o);
    if (json == nil) {
        FG_ERR(@"[Bridge] không serialize được event %@", event);
        return;
    }
    out(json);
}

/// Lượt `handleSync:` đang chạy (main thread, không lồng nhau) — chỉ bắt `ret`/`failed` đúng `cb`, đúng MỘT lần.
/// Event công khai bắn trùng lúc (ad.*, iap.*) không đi qua đây nên không bị nuốt.
static NSString *_Nullable gSyncCb = nil;
static NSString *_Nullable gSyncJson = nil;

static BOOL fgDeliverSync(NSString *event, NSString *cb, NSDictionary *body) {
    if (gSyncCb == nil || gSyncJson != nil || ![gSyncCb isEqualToString:cb]) return NO;
    NSMutableDictionary *o = [NSMutableDictionary dictionaryWithObject:event forKey:@"e"];
    [o addEntriesFromDictionary:body];
    NSString *json = fgJsonText(o);
    if (json == nil) {
        FG_ERR(@"[Bridge] không serialize được %@ (sync)", event);
        return NO;
    }
    gSyncJson = json;
    return YES;
}

static void fgRet(NSString *_Nullable cb, id _Nullable value) {
    if (cb == nil) return;
    NSDictionary *body = @{ @"cb": cb, @"v": value ?: (id)NSNull.null };
    if (fgDeliverSync(@"ret", cb, body)) return;
    fgEmitObj(@"ret", body);
}

/// `ret` gọi nhiều lần cho cùng cb (purchase): `keep: true` = wrapper KHÔNG xoá cb (còn kết quả sau).
static void fgRetKeep(NSString *_Nullable cb, id _Nullable value, BOOL keep) {
    if (cb == nil) return;
    NSMutableDictionary *body = [NSMutableDictionary dictionaryWithDictionary:@{ @"cb": cb, @"v": value ?: (id)NSNull.null }];
    if (keep) body[@"keep"] = @YES;
    if (fgDeliverSync(@"ret", cb, body)) return;
    fgEmitObj(@"ret", body);
}

static void fgFail(NSString *_Nullable cb, NSString *_Nullable reason) {
    if (cb == nil) return;
    NSDictionary *body = @{ @"cb": cb, @"v": reason ?: @"" };
    if (fgDeliverSync(@"failed", cb, body)) return;
    fgEmitObj(@"failed", body);
}

static void fgPush(NSString *event) { fgEmitObj(event, nil); }

/// Ghi tay 10 key verbatim (như bản Android — chống R8 bên đó; ở đây để key/kiểu trùng tuyệt đối).
static id fgInfoJson(FGAdsInfo *_Nullable i) {
    if (i == nil) return NSNull.null;
    return @{
        @"AdID":               i.AdID ?: @"",
        @"AdFormat":           i.AdFormat ?: @"",
        @"NetworkName":        i.NetworkName ?: @"",
        @"NetworkPlacement":   i.NetworkPlacement ?: @"",
        @"Placement":          i.Placement ?: @"",
        @"CreativeIdentifier": i.CreativeIdentifier ?: @"",
        @"Revenue":            fgNum(i.Revenue),
        @"RevenuePrecision":   i.RevenuePrecision ?: @"",
        @"LatencyMillis":      @(i.LatencyMillis),
        @"DspName":            i.DspName ?: @"",
    };
}

/// 4.1.0: FailedToLoad / Banner-MRec Shown-Hidden mang `info: null` (giữ key để wrapper vẫn truyền 1 tham số).
static void fgPushInfo(NSString *event, FGAdsInfo *_Nullable info) {
    fgEmitObj(event, @{ @"info": fgInfoJson(info) });
}

static void fgPushArgs(NSString *event, NSArray *args) {
    fgEmitObj(event, @{ @"args": args });
}

// ── Inbound args — chịu được kiểu lệch (số dạng chuỗi, bool dạng số) thay vì ném cả lệnh ──────────
/// Chuỗi số (trim) → NSNumber; cả chuỗi phải là số (⇔ `toBigDecimalOrNull`).
static NSNumber *_Nullable fgParseNumber(NSString *s) {
    NSString *t = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (t.length == 0) return nil;
    NSScanner *sc = [NSScanner scannerWithString:t]; // locale nil → dấu chấm thập phân, không theo máy
    long long ll = 0;
    if ([sc scanLongLong:&ll] && sc.isAtEnd) return @(ll);
    sc = [NSScanner scannerWithString:t];
    double d = 0;
    if ([sc scanDouble:&d] && sc.isAtEnd && std::isfinite(d)) return @(d);
    return nil;
}

/// ⇔ `JsonObject.num`: số JSON hoặc chuỗi số; bool / null / object → nil.
static NSNumber *_Nullable fgArgNum(NSDictionary *a, NSString *k) {
    id v = a[k];
    if ([v isKindOfClass:NSNumber.class]) return fgIsBool(v) ? nil : (NSNumber *)v;
    if ([v isKindOfClass:NSString.class]) return fgParseNumber((NSString *)v);
    return nil;
}

/// Phần lẻ cắt về 0 như cast C# (⇔ `BigDecimal.toLong()`).
static long long fgTruncLL(NSNumber *n) {
    if (![FGCSharpFormat IsFloatNumber:n]) {
        const char *t = n.objCType;
        if (t != NULL && std::strcmp(t, "Q") == 0) return (long long)n.unsignedLongLongValue;
        return n.longLongValue;
    }
    double d = std::trunc(n.doubleValue);
    if (!std::isfinite(d)) return 0;
    if (d >= 9223372036854775807.0) return LLONG_MAX;
    if (d <= -9223372036854775808.0) return LLONG_MIN;
    return (long long)d;
}

static NSString *fgArgStr(NSDictionary *a, NSString *k) {
    id v = a[k];
    if (v == nil || v == (id)NSNull.null) return @"";
    NSString *prim = fgPrimText(v);
    if (prim != nil) return prim;
    return fgJsonText(v) ?: @""; // object/array → chuỗi JSON (⇔ JsonElement.toString)
}

/// C# int (32 bit): tràn → lấy 32 bit thấp như `BigDecimal.toInt()`.
static NSInteger fgArgInt(NSDictionary *a, NSString *k) {
    NSNumber *n = fgArgNum(a, k);
    return n != nil ? (NSInteger)(int32_t)fgTruncLL(n) : 0;
}

static int64_t fgArgLong(NSDictionary *a, NSString *k) {
    NSNumber *n = fgArgNum(a, k);
    return n != nil ? (int64_t)fgTruncLL(n) : 0;
}

static double fgArgDbl(NSDictionary *a, NSString *k) {
    NSNumber *n = fgArgNum(a, k);
    return n != nil ? n.doubleValue : 0.0;
}

/// FGVector2 bên Kotlin là float — ép qua float để toạ độ MRec trùng từng bit với Android.
static CGFloat fgArgFlt(NSDictionary *a, NSString *k) {
    NSNumber *n = fgArgNum(a, k);
    return n != nil ? (CGFloat)(float)n.doubleValue : 0;
}

/// bool JSON; số ≠ 0; chuỗi "true" (không phân biệt hoa thường).
static BOOL fgArgBool(NSDictionary *a, NSString *k) {
    id v = a[k];
    if ([v isKindOfClass:NSNumber.class]) return fgIsBool(v) ? [v boolValue] : ([v doubleValue] != 0.0);
    if ([v isKindOfClass:NSString.class]) {
        NSString *t = [(NSString *)v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        return [t caseInsensitiveCompare:@"true"] == NSOrderedSame;
    }
    return NO;
}

/// ⇔ `JsonObject.has` — key có mặt (kể cả null), như bản Kotlin.
static BOOL fgArgHas(NSDictionary *a, NSString *k) { return a[k] != nil; }

/**
 * QD4 ⚠️11 (⇔ `paramValue`): số nguyên (NSJSONSerialization trả objCType khác `d`/`f` cho văn bản không có `.`/`e`)
 * → long long (Firebase `int_value` như C# int/long); có phần thập phân/mũ → double. null giữ key; object/array lồng
 * → chuỗi JSON (Unity: kiểu lạ → ToString()).
 */
static id fgParamValue(id v) {
    if (v == nil || v == (id)NSNull.null) return NSNull.null;
    if (fgIsBool(v)) return v;
    if ([v isKindOfClass:NSNumber.class]) {
        NSNumber *n = (NSNumber *)v;
        if ([FGCSharpFormat IsFloatNumber:n]) return @(n.doubleValue);
        const char *t = n.objCType;
        if (t != NULL && std::strcmp(t, "Q") == 0 && n.unsignedLongLongValue > (unsigned long long)LLONG_MAX) {
            return @(n.doubleValue); // không vừa Long → Double như `toLongOrNull() ?: asDouble`
        }
        return @(n.longLongValue);
    }
    if ([v isKindOfClass:NSString.class]) return v;
    return fgJsonText(v) ?: [v description];
}

/// Không phải object → nil (⇔ `JsonObject.params`).
static FGParams _Nullable fgArgParams(NSDictionary *a, NSString *k) {
    id o = a[k];
    if (![o isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary<NSString *, id> *m = [NSMutableDictionary dictionaryWithCapacity:[(NSDictionary *)o count]];
    [(NSDictionary *)o enumerateKeysAndObjectsUsingBlock:^(id key, id v, BOOL *stop) {
        if ([key isKindOfClass:NSString.class]) m[key] = fgParamValue(v);
    }];
    return m;
}

/**
 * QD5: ProviderType.AppLovin không còn (AppLovin là mirror sau router) → bỏ khỏi list + log; tên lạ cũng bỏ + log.
 * Trả NO khi key không phải mảng (⇔ `providers()` trả null → overload không providers).
 */
static BOOL fgArgProviders(NSDictionary *a, NSString *k, std::vector<ProviderType> &out) {
    id arr = a[k];
    if (![arr isKindOfClass:NSArray.class]) return NO;
    for (id el in (NSArray *)arr) {
        NSString *name = fgPrimText(el) ?: (el == (id)NSNull.null ? @"null" : (fgJsonText(el) ?: [el description]));
        if ([name isEqualToString:@"Firebase"]) {
            out.push_back(ProviderTypeFirebase);
        } else if ([name isEqualToString:@"AppsFlyer"]) {
            out.push_back(ProviderTypeAppsFlyer);
        } else if ([name isEqualToString:@"Facebook"]) {
            // Facebook đã gỡ khỏi SDK (2026-10-08) — vẫn nhận để code game cũ chạy; router bỏ qua (không còn service).
            out.push_back(ProviderTypeFacebook);
        } else if ([name isEqualToString:@"AppLovin"]) {
            FG_WARN(@"[Bridge] provider \"AppLovin\" không còn hỗ trợ (4.1.0) — bỏ qua. Event AppLovin do SDK tự mirror; "
                    @"game_shop_enter dùng logShopEnter().");
        } else {
            FG_WARN(@"[Bridge] provider lạ \"%@\" — bỏ qua.", name);
        }
    }
    return YES;
}

/// ⇔ `try { body } catch (Throwable)` — nuốt cả NSException lẫn C++ exception, trả message để log.
static NSString *_Nullable fgRunCatching(dispatch_block_t body) {
    NSString *failure = nil;
    try {
        @try {
            body();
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

@interface FGBridgeCoreIOS ()
+ (void)dispatchMethod:(NSString *)m args:(NSDictionary *)a cb:(nullable NSString *)cb;
+ (void)logEvent:(NSDictionary *)a;
+ (void)showInterstitial:(NSDictionary *)a cb:(nullable NSString *)cb;
+ (void)showRewarded:(NSDictionary *)a cb:(nullable NSString *)cb;
+ (void)showMRec:(NSDictionary *)a;
+ (nullable NSString *)remoteConfigJson:(NSString *)key;
+ (void)purchase:(NSDictionary *)a cb:(nullable NSString *)cb;
+ (void)setPurchaseHandler:(BOOL)enabled;
+ (void)purchaseHandlerResult:(NSString *)handlerId granted:(BOOL)granted;
@end

@implementation FGBridgeCoreIOS

+ (void (^)(NSString *))emit { return gEmit; }
+ (void)setEmit:(void (^)(NSString *))emit { gEmit = [emit copy]; }

// ── Inbound dispatch ───────────────────────────────────────────────────────────
+ (void)handle:(NSString *)json {
    if (![json isKindOfClass:NSString.class]) return;
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    if (data == nil) return;
    id cmd = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![cmd isKindOfClass:NSDictionary.class]) return;

    NSString *m = fgPrimText(cmd[@"m"]);
    if (m == nil) return;
    NSDictionary *args = [cmd[@"args"] isKindOfClass:NSDictionary.class] ? cmd[@"args"] : @{};
    NSString *cb = fgPrimText(cmd[@"cb"]);

    // Kênh script có thể gọi từ thread khác (Flutter platform thread, JS thread) — state SDK chỉ chạm trên main.
    // Đang ở main (Cocos iOS) thì chạy ngay, getter trả `ret` đồng bộ như Android.
    [FGMainThreadDispatcher enqueue:^{
        NSString *err = fgRunCatching(^{ [FGBridgeCoreIOS dispatchMethod:m args:args cb:cb]; });
        if (err != nil) FG_ERR(@"[Bridge] dispatch %@ lỗi: %@", m, err);
    }];
}

+ (nullable NSString *)handleSync:(NSString *)json {
    if (![NSThread isMainThread]) {
        FG_ERR(@"[Bridge] handleSync gọi ngoài main thread — bỏ qua");
        return nil;
    }
    if (![json isKindOfClass:NSString.class]) return nil;
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    if (data == nil) return nil;
    id cmd = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![cmd isKindOfClass:NSDictionary.class]) return nil;
    NSString *cb = fgPrimText(cmd[@"cb"]);
    if (cb == nil) { [FGBridgeCoreIOS handle:json]; return nil; }

    NSString *prevCb = gSyncCb, *prevJson = gSyncJson;   // lồng nhau không xảy ra, nhưng giữ cho an toàn
    gSyncCb = cb; gSyncJson = nil;
    [FGBridgeCoreIOS handle:json];
    NSString *out = gSyncJson;
    gSyncCb = prevCb; gSyncJson = prevJson;
    return out;
}

+ (void)dispatchMethod:(NSString *)m args:(NSDictionary *)a cb:(NSString *)cb {
#define FG_IS(name) [m isEqualToString:@name]
    // ── Core / identity / attribution / consent ──
    if (FG_IS("getSdkVersion")) {
        fgRet(cb, FGSDKIOS.sdkVersion);
    } else if (FG_IS("isInit")) {
        fgRet(cb, @(FGSDKIOS.isInit));
    } else if (FG_IS("getUserId")) {
        fgRet(cb, [FGSDKIOS GetUserId]);
    } else if (FG_IS("isFromUACampaign")) {
        fgRet(cb, @([FGSDKIOS IsFromUACampaign]));
    } else if (FG_IS("getUserSource")) {
        fgRet(cb, @((NSInteger)[FGSDKIOS GetUserSource])); // int 0/1/2 — wrapper map sang chuỗi
    } else if (FG_IS("getMediaSource")) {
        fgRet(cb, [FGSDKIOS GetMediaSource]);
    } else if (FG_IS("getCampaignName")) {
        fgRet(cb, [FGSDKIOS GetCampaignName]);
    } else if (FG_IS("getFirstInterEcpm")) {
        fgRet(cb, fgNum([FGSDKIOS GetFirstInterEcpm]));
    } else if (FG_IS("getFirstRewardEcpm")) {
        fgRet(cb, fgNum([FGSDKIOS GetFirstRewardEcpm]));
    } else if (FG_IS("showPrivacyOptionsForm")) {
        [FGSDKIOS ShowPrivacyOptionsForm:^(BOOL shown) { fgRet(cb, @(shown)); }];
    } else if (FG_IS("isConsentFormAvailable")) {
        fgRet(cb, @([FGSDKIOS IsConsentFormAvailable]));
    } else if (FG_IS("canRequestAds")) {
        fgRet(cb, @([FGSDKIOS CanRequestAds]));
    } else if (FG_IS("hasConsentForAds")) {
        fgRet(cb, @([FGSDKIOS HasConsentForAds]));
    } else if (FG_IS("resetConsentState")) {
        [FGSDKIOS ResetConsentState];
    } else if (FG_IS("isRemoveAds")) {
        fgRet(cb, @([FGSDKIOS IsRemoveAds]));
    // QA — extension port (Unity: MaxSdk.ShowMediationDebugger / FGNativeAdsRouter.OpenAdInspector).
    } else if (FG_IS("showMediationDebugger")) {
        [FGSDKIOS showMediationDebugger];
    } else if (FG_IS("openAdInspector")) {
        [FGSDKIOS OpenAdInspector];

    // ── Tracking — số ép đúng chữ ký C# (QD4 ⚠️11) ──
    } else if (FG_IS("logEvent")) {
        [self logEvent:a];
    } else if (FG_IS("setUserProperties")) {
        FGParams props = fgArgParams(a, @"props");
        if (props != nil) [FGSDKIOS SetUserProperties:props];
    } else if (FG_IS("logLevelStart")) {
        [FGSDKIOS LogLevelStart:fgArgInt(a, @"level") playCount:fgArgInt(a, @"playCount") loseCount:fgArgInt(a, @"loseCount")
                       playMode:fgArgStr(a, @"playMode") additionalParams:fgArgParams(a, @"extra")];
    } else if (FG_IS("logLevelEnd")) {
        [FGSDKIOS LogLevelEnd:fgArgInt(a, @"level") playCount:fgArgInt(a, @"playCount") loseCount:fgArgInt(a, @"loseCount")
                     playMode:fgArgStr(a, @"playMode") playDuration:fgArgLong(a, @"playDuration")
                      success:fgArgBool(a, @"success") reason:fgArgStr(a, @"reason")
             additionalParams:fgArgParams(a, @"extra")];
    } else if (FG_IS("logEarnResource")) {
        [FGSDKIOS LogEarnResource:fgArgStr(a, @"playMode") level:fgArgInt(a, @"level") itemType:fgArgStr(a, @"itemType")
                             name:fgArgStr(a, @"name") amount:fgArgInt(a, @"amount") earnPlacement:fgArgStr(a, @"earnPlacement")
                             item:fgArgStr(a, @"item") booster:fgArgStr(a, @"booster") balance:fgArgInt(a, @"balance")
                 additionalParams:fgArgParams(a, @"extra")];
    } else if (FG_IS("logSpendResource")) {
        [FGSDKIOS LogSpendResource:fgArgStr(a, @"playMode") level:fgArgInt(a, @"level") itemType:fgArgStr(a, @"itemType")
                              name:fgArgStr(a, @"name") amount:fgArgInt(a, @"amount") spendPlacement:fgArgStr(a, @"spendPlacement")
                       spendReason:fgArgStr(a, @"spendReason") item:fgArgStr(a, @"item") booster:fgArgStr(a, @"booster")
                           balance:fgArgInt(a, @"balance") additionalParams:fgArgParams(a, @"extra")];
    } else if (FG_IS("logTutorial")) {
        [FGSDKIOS LogTutorial:fgArgStr(a, @"actionName") actionValue:fgArgStr(a, @"actionValue")
             additionalParams:fgArgParams(a, @"extra")];
    } else if (FG_IS("logShopEnter")) {
        [FGSDKIOS LogShopEnter];
    } else if (FG_IS("logLoadingStart")) {
        [FGSDKIOS LogLoadingStart:fgArgStr(a, @"placement") additionalParams:fgArgParams(a, @"extra")];
    } else if (FG_IS("logLoadingEnd")) {
        [FGSDKIOS LogLoadingEnd:fgArgStr(a, @"placement") isLoad:fgArgBool(a, @"isLoad") loadTime:fgArgDbl(a, @"loadTime")
               additionalParams:fgArgParams(a, @"extra")];
    } else if (FG_IS("logIAPShow")) {
        [FGSDKIOS LogIAPShow:fgArgStr(a, @"playMode") level:fgArgDbl(a, @"level") location:fgArgStr(a, @"location")
                        type:fgArgStr(a, @"type") productId:fgArgStr(a, @"productId") additionalParams:fgArgParams(a, @"extra")];
    } else if (FG_IS("logIAPClick")) {
        [FGSDKIOS LogIAPClick:fgArgStr(a, @"playMode") level:fgArgDbl(a, @"level") location:fgArgStr(a, @"location")
                         type:fgArgStr(a, @"type") productId:fgArgStr(a, @"productId") additionalParams:fgArgParams(a, @"extra")];

    // ── Ads (`group` thiếu = "" = group đầu) ──
    } else if (FG_IS("loadInterstitial")) {
        [FGSDKIOS LoadInterstitial:fgArgStr(a, @"group")];
    } else if (FG_IS("isInterstitialReady")) {
        fgRet(cb, @([FGSDKIOS IsInterstitialReady:fgArgStr(a, @"group")]));
    } else if (FG_IS("showInterstitial")) {
        [self showInterstitial:a cb:cb];
    } else if (FG_IS("loadRewarded")) {
        [FGSDKIOS LoadRewarded];
    } else if (FG_IS("isRewardedReady")) {
        fgRet(cb, @([FGSDKIOS IsRewardedReady]));
    } else if (FG_IS("showRewarded")) {
        [self showRewarded:a cb:cb];
    } else if (FG_IS("loadAppOpen")) {
        [FGSDKIOS LoadAppOpen:fgArgStr(a, @"group")];
    } else if (FG_IS("isAppOpenReady")) {
        fgRet(cb, @([FGSDKIOS IsAppOpenReady:fgArgStr(a, @"group")]));
    } else if (FG_IS("showAppOpen")) {
        // Không callback (Unity ShowAppOpen là void) ⇒ QD3b không cần fallback.
        [FGSDKIOS ShowAppOpen:fgArgStr(a, @"placement") playMode:fgArgStr(a, @"playMode") currentLevel:fgArgDbl(a, @"level")
                        group:fgArgStr(a, @"group") parameters:fgArgParams(a, @"params")];
    } else if (FG_IS("loadBanner")) {
        [FGSDKIOS LoadBanner];
    } else if (FG_IS("showBanner")) {
        [FGSDKIOS ShowBanner:fgArgStr(a, @"placement") playMode:fgArgStr(a, @"playMode") currentLevel:fgArgDbl(a, @"level")
                  parameters:fgArgParams(a, @"params")];
    } else if (FG_IS("hideBanner")) {
        [FGSDKIOS HideBanner];
    } else if (FG_IS("loadMRec")) {
        [FGSDKIOS LoadMRec];
    } else if (FG_IS("showMRec")) {
        [self showMRec:a];
    } else if (FG_IS("updateMRecPosition")) {
        if (fgArgHas(a, @"adPosition")) [FGSDKIOS UpdateMRecPositionPreset:fgArgInt(a, @"adPosition")];
        else                            [FGSDKIOS UpdateMRecPosition:CGPointMake(fgArgFlt(a, @"x"), fgArgFlt(a, @"y"))];
    } else if (FG_IS("hideMRec")) {
        [FGSDKIOS HideMRec];
    } else if (FG_IS("destroyMRec")) {
        [FGSDKIOS DestroyMRec];
    } else if (FG_IS("isMRecReady")) {
        fgRet(cb, @([FGSDKIOS IsMRecReady]));
    } else if (FG_IS("getMRecSize")) {
        CGPoint s = [FGSDKIOS GetMRecSize]; // {x: rộng px, y: cao px}
        fgRet(cb, @{ @"x": fgNum(s.x), @"y": fgNum(s.y) });
    } else if (FG_IS("removeAds")) {
        [FGSDKIOS RemoveAds];

    // ── Native advance (iOS: facade trả NO / no-op; ShowNativeInter gọi onClosed ngay) ──
    } else if (FG_IS("isNativeAdsAvailable")) {
        fgRet(cb, @([FGSDKIOS IsNativeAdsAvailable]));
    } else if (FG_IS("loadNativeAd")) {
        [FGSDKIOS LoadNativeAd:fgArgStr(a, @"group")];
    } else if (FG_IS("isNativeAdReady")) {
        fgRet(cb, @([FGSDKIOS IsNativeAdReady:fgArgStr(a, @"group")]));
    } else if (FG_IS("showNativeInter")) {
        // Facade đã bảo đảm onClosed đúng 1 lần (bus null → gọi ngay) ⇒ không cần fallback QD3b.
        [FGSDKIOS ShowNativeInter:fgArgStr(a, @"group") playMode:fgArgStr(a, @"playMode") level:fgArgDbl(a, @"level")
                        placement:fgArgStr(a, @"placement") onClosed:^{ fgRet(cb, @YES); }];
    } else if (FG_IS("showNativeInline")) {
        [FGSDKIOS ShowNativeInline:fgArgStr(a, @"group") playMode:fgArgStr(a, @"playMode") level:fgArgDbl(a, @"level")
                         placement:fgArgStr(a, @"placement")];
    } else if (FG_IS("hideNativeAd")) {
        [FGSDKIOS HideNativeAd:fgArgStr(a, @"group")];
    } else if (FG_IS("setNativeExpanded")) {
        [FGSDKIOS SetNativeExpanded:fgArgStr(a, @"group") expanded:fgArgBool(a, @"expanded")];
    } else if (FG_IS("isNativeExpanded")) {
        fgRet(cb, @([FGSDKIOS IsNativeExpanded:fgArgStr(a, @"group")]));

    // ── RemoteConfig ──
    } else if (FG_IS("getRemoteConfigInt")) {
        fgRet(cb, @([FGSDKIOS GetRemoteConfigInt:fgArgStr(a, @"key") defaultValue:fgArgInt(a, @"default")]));
    } else if (FG_IS("getRemoteConfigBool")) {
        fgRet(cb, @([FGSDKIOS GetRemoteConfigBool:fgArgStr(a, @"key") defaultValue:fgArgBool(a, @"default")]));
    } else if (FG_IS("getRemoteConfigString")) {
        fgRet(cb, [FGSDKIOS GetRemoteConfigString:fgArgStr(a, @"key") defaultValue:fgArgStr(a, @"default")]);
    } else if (FG_IS("getRemoteConfigJson")) {
        // ⇔ GetRemoteConfigValue<T>: native chỉ trả chuỗi JSON thô (null = không có), wrapper tự parse + default.
        fgRet(cb, [self remoteConfigJson:fgArgStr(a, @"key")]);
    } else if (FG_IS("isRemoteConfigReady")) {
        fgRet(cb, @([FGSDKIOS IsRemoteConfigReady]));

    // ── IAP ──
    } else if (FG_IS("activateRemoveAds")) {
        [FGSDKIOS ActivateRemoveAds];
    } else if (FG_IS("buyProduct")) {
        // Giao thức giữ `[ok, tx]`; 4.1.1: thanh toán hoãn không trả false (cb chờ tới khi tiền về / lỗi).
        [FGSDKIOS BuyProduct:fgArgStr(a, @"productId") location:fgArgStr(a, @"location") playMode:fgArgStr(a, @"playMode")
                       level:fgArgInt(a, @"level") offerId:fgArgStr(a, @"offerId")
                      result:^(BOOL ok, NSString *tx) { fgRet(cb, @[ @(ok), tx ?: @"" ]); }];
    } else if (FG_IS("purchase")) {
        [self purchase:a cb:cb];
    } else if (FG_IS("setPurchaseHandler")) {
        [self setPurchaseHandler:fgArgBool(a, @"enabled")];
    } else if (FG_IS("purchaseHandlerResult")) {
        [self purchaseHandlerResult:fgArgStr(a, @"id") granted:fgArgBool(a, @"granted")];
    } else if (FG_IS("restorePurchases")) {
        [FGSDKIOS RestorePurchases:^(BOOL ok) { fgRet(cb, @(ok)); }];
    } else if (FG_IS("productIsPurchased")) {
        fgRet(cb, @([FGSDKIOS ProductIsPurchased:fgArgStr(a, @"productId")]));
    } else if (FG_IS("getProductPurchaseCount")) {
        fgRet(cb, @([FGSDKIOS GetProductPurchaseCount:fgArgStr(a, @"productId")]));
    } else if (FG_IS("getProductTitle")) {
        fgRet(cb, [FGSDKIOS GetProductTitle:fgArgStr(a, @"productId")] ?: @"");
    } else if (FG_IS("getProductPrice")) {
        fgRet(cb, [FGSDKIOS GetProductPrice:fgArgStr(a, @"productId")] ?: @"");
    } else if (FG_IS("getProductInfo")) {
        fgRet(cb, [FGSDKIOS GetProductInfo:fgArgStr(a, @"productId")]); // nil ⇒ null (khớp Android)

    // ── Deeplink — [action: String, value: Int] | null ──
    } else if (FG_IS("getDeeplinkResult")) {
        fgRet(cb, [FGSDKIOS GetDeeplinkResult]);

    } else {
        FG_WARN(@"[Bridge] method lạ: %@", m);
    }
#undef FG_IS
}

+ (void)logEvent:(NSDictionary *)a {
    NSString *name = fgArgStr(a, @"name");
    FGParams params = fgArgParams(a, @"params");
    std::vector<ProviderType> providers;
    BOOL hasProviders = fgArgProviders(a, @"providers", providers);
    if (params != nil && hasProviders) [FGSDKIOS LogEvent:name parameters:params providers:providers];
    else if (params != nil)            [FGSDKIOS LogEvent:name parameters:params];
    else if (hasProviders)             [FGSDKIOS LogEvent:name providers:providers];
    else                               [FGSDKIOS LogEvent:name];
}

/**
 * QD3b (SỬA ở bridge, native giữ 100% Unity): ads chưa wire (bus null — config thiếu/chặn/tắt, chưa qua consent) hoặc
 * config chỉ-native (bus có, orchestrator nil) ⇒ Unity không gọi callback ⇒ Promise game treo. Bridge báo "xong" ngay.
 * Orchestrator có rồi (kể cả đang Initializing) thì native tự gọi callback.
 */
+ (void)showInterstitial:(NSDictionary *)a cb:(NSString *)cb {
    if (!FGEvent::Ads::ShowInterstitial || !FGAds.HasOrchestrator) {
        FG_LOG(@"[Bridge] showInterstitial: ads chưa sẵn sàng (chưa wire / không có waterfall) — trả callback ngay (QD3b).");
        fgRet(cb, @YES);
        return;
    }
    [FGSDKIOS ShowInterstitial:fgArgStr(a, @"placement") playMode:fgArgStr(a, @"playMode") currentLevel:fgArgDbl(a, @"level")
                         group:fgArgStr(a, @"group") parameters:fgArgParams(a, @"params")
        onInterstitialComplete:^{ fgRet(cb, @YES); }];
}

/**
 * QD11: Promise chỉ resolve khi CÓ thưởng (`ret`); không thưởng → `failed` cùng cb (reason Unity: disabled / not_ready /
 * sdk_not_ready / user_closed / display_failed). QD3b: chỉ fallback khi bus null — config chỉ-native thì FGAds tự trả
 * `sdk_not_ready`, fallback thêm sẽ thành 2 lần.
 */
+ (void)showRewarded:(NSDictionary *)a cb:(NSString *)cb {
    if (!FGEvent::Ads::ShowRewarded) {
        FG_LOG(@"[Bridge] showRewarded: ads chưa wire — onFailed(sdk_not_ready) (QD3b).");
        fgFail(cb, @"sdk_not_ready");
        return;
    }
    [FGSDKIOS ShowRewarded:fgArgStr(a, @"placement") playMode:fgArgStr(a, @"playMode") currentLevel:fgArgDbl(a, @"level")
                onRewarded:^{ fgRet(cb, @YES); }
                parameters:fgArgParams(a, @"params")
                  onFailed:^(NSString *reason) { fgFail(cb, reason); }];
}

+ (void)showMRec:(NSDictionary *)a {
    NSString *p = fgArgStr(a, @"placement");
    NSString *pm = fgArgStr(a, @"playMode");
    double lv = fgArgDbl(a, @"level");
    FGParams params = fgArgParams(a, @"params");
    if (fgArgHas(a, @"adPosition")) {
        [FGSDKIOS ShowMRec:p playMode:pm currentLevel:lv adPosition:fgArgInt(a, @"adPosition") parameters:params];
    } else if (fgArgHas(a, @"x")) {
        [FGSDKIOS ShowMRec:p playMode:pm currentLevel:lv screenPos:CGPointMake(fgArgFlt(a, @"x"), fgArgFlt(a, @"y"))
                parameters:params];
    } else {
        [FGSDKIOS ShowMRec:p playMode:pm currentLevel:lv parameters:params];
    }
}

/**
 * 4.1.1-beta.2 `purchase` — callback có thể về NHIỀU lần: `{e:"ret", cb, v:[status, message]}`, status = tên enum
 * FGPurchaseStatus verbatim; `Pending` kèm `keep: true` để wrapper giữ cb chờ kết quả cuối.
 */
+ (void)purchase:(NSDictionary *)a cb:(NSString *)cb {
    [FGSDKIOS Purchase:fgArgStr(a, @"productId") location:fgArgStr(a, @"location") playMode:fgArgStr(a, @"playMode")
                 level:fgArgInt(a, @"level") offerId:fgArgStr(a, @"offerId")
                result:^(FGPurchaseStatus status, NSString *message) {
        fgRetKeep(cb, @[ FGPurchaseStatusName(status), message ?: @"" ], status == FGPurchaseStatusPending);
    }];
}

/**
 * 4.1.1-beta.3 `setPurchaseHandler {enabled}` — handler thật nằm ở script (đồng bộ, trả bool); native phát
 * `iap.purchaseHandler [id, productId, orderId]` rồi chờ `purchaseHandlerResult {id, granted}`.
 * KHÔNG xoá câu hỏi đang treo khi đặt lại / bỏ handler: event cũ vẫn tới script và được trả lời (wrapper dùng handler hiện
 * tại, không có thì trả false). Đơn được giao lại trong lúc câu hỏi cũ còn treo (cùng kênh) ⇒ không phát event mới, chỉ trỏ
 * câu trả lời của id cũ sang `done` mới — script được hỏi đúng 1 lần mỗi đơn. Mirror Android FGBridgeCore.setPurchaseHandler.
 * Đánh đổi: script mất event (VM JS khởi động lại đúng lúc đó) ⇒ đơn chờ tới lần mở app sau (chưa finish nên StoreKit trả lại).
 */
+ (void)setPurchaseHandler:(BOOL)enabled {
    if (!enabled) {
        [FGSDKIOS SetPurchaseHandlerAsync:nil];
        return;
    }
    [FGSDKIOS SetPurchaseHandlerAsync:^(NSString *productId, NSString *orderId, void (^done)(BOOL)) {
        void (^channel)(NSString *) = gEmit;
        if (channel == nil) {
            // Không còn kênh tới script (engine tháo) → không ai trả lời được: giữ đơn ngay thay vì treo in-flight.
            FG_WARN(@"[Bridge] iap.purchaseHandler: chưa nối kênh script — giữ đơn %@ (%@).", productId, orderId);
            [gPurchaseAsks removeAllObjects];
            [gPurchaseAskByOrder removeAllObjects];
            done(NO);
            return;
        }
        if (gPurchaseAsks == nil) gPurchaseAsks = [NSMutableDictionary dictionary];
        if (gPurchaseAskByOrder == nil) gPurchaseAskByOrder = [NSMutableDictionary dictionary];

        NSString *key = [NSString stringWithFormat:@"%@\n%@", productId ?: @"", orderId ?: @""];
        NSString *prevId = gPurchaseAskByOrder[key];
        FGBridgePurchaseAsk *prev = prevId != nil ? gPurchaseAsks[prevId] : nil;
        if (prev != nil && prev.Channel == (id)channel) {
            prev.Done = done;
            FG_LOG(@"[Bridge] iap.purchaseHandler: %@ (%@) đang chờ script trả lời (id %@) — không hỏi lại.",
                   productId, orderId, prevId);
            return;
        }
        // Câu hỏi cũ thuộc kênh đã thay (engine gắn lại) → không ai trả lời nữa, hỏi mới.
        if (prevId != nil) [gPurchaseAsks removeObjectForKey:prevId];

        NSString *handlerId = [NSString stringWithFormat:@"%lld", ++gPurchaseSeq];
        FGBridgePurchaseAsk *ask = [[FGBridgePurchaseAsk alloc] init];
        ask.OrderKey = key;
        ask.Channel = channel;
        ask.Done = done;
        gPurchaseAsks[handlerId] = ask;
        gPurchaseAskByOrder[key] = handlerId;
        fgPushArgs(@"iap.purchaseHandler", @[ handlerId, productId ?: @"", orderId ?: @"" ]);
    }];
}

+ (void)purchaseHandlerResult:(NSString *)handlerId granted:(BOOL)granted {
    FGBridgePurchaseAsk *ask = handlerId.length > 0 ? gPurchaseAsks[handlerId] : nil;
    if (ask == nil) {
        FG_WARN(@"[Bridge] purchaseHandlerResult: không có đơn id \"%@\" đang chờ — bỏ qua.", handlerId);
        return;
    }
    [gPurchaseAsks removeObjectForKey:handlerId];
    if ([gPurchaseAskByOrder[ask.OrderKey] isEqualToString:handlerId]) [gPurchaseAskByOrder removeObjectForKey:ask.OrderKey];
    void (^done)(BOOL) = ask.Done;
    if (done) done(granted);
}

+ (NSString *)remoteConfigJson:(NSString *)key {
    if (!FGEvent::RemoteConfig::GetJson) return nil;
    __block NSString *json = nil;
    NSString *err = fgRunCatching(^{ json = FGEvent::RemoteConfig::GetJson(key); });
    if (err != nil) {
        FG_WARN(@"[RemoteConfig] Lỗi khi lấy giá trị json cho key: %@. Error: %@", key, err);
        return nil;
    }
    return json;
}

// ── Outbound wiring (mirror FGBridgeCore.start / wireAdEvents / wireIapEvents) ──
static void fgWireFull(NSString *prefix, FGPublicEvent::FullscreenEvents &e) {
    NSString *request = [prefix stringByAppendingString:@".request"];
    NSString *loaded = [prefix stringByAppendingString:@".loaded"];
    NSString *failedToLoad = [prefix stringByAppendingString:@".failed_to_load"];
    NSString *shown = [prefix stringByAppendingString:@".shown"];
    NSString *failedToShow = [prefix stringByAppendingString:@".failed_to_show"];
    NSString *clicked = [prefix stringByAppendingString:@".clicked"];
    NSString *closed = [prefix stringByAppendingString:@".closed"];
    e.Request.add     ([request](NSString *u)      { fgPushArgs(request, @[ u ?: @"" ]); });
    e.Loaded.add      ([loaded](FGAdsInfo *i)       { fgPushInfo(loaded, i); });
    e.FailedToLoad.add([failedToLoad](FGAdsInfo *i) { fgPushInfo(failedToLoad, i); });
    e.Shown.add       ([shown](FGAdsInfo *i)        { fgPushInfo(shown, i); });
    e.FailedToShow.add([failedToShow](FGAdsInfo *i) { fgPushInfo(failedToShow, i); });
    e.Clicked.add     ([clicked](FGAdsInfo *i)      { fgPushInfo(clicked, i); });
    e.Closed.add      ([closed](FGAdsInfo *i)       { fgPushInfo(closed, i); });
}

static void fgWireBanner(NSString *prefix, FGPublicEvent::BannerEvents &e) {
    NSString *request = [prefix stringByAppendingString:@".request"];
    NSString *loaded = [prefix stringByAppendingString:@".loaded"];
    NSString *failedToLoad = [prefix stringByAppendingString:@".failed_to_load"];
    NSString *shown = [prefix stringByAppendingString:@".shown"];
    NSString *hidden = [prefix stringByAppendingString:@".hidden"];
    NSString *clicked = [prefix stringByAppendingString:@".clicked"];
    NSString *revenuePaid = [prefix stringByAppendingString:@".revenue_paid"];
    e.Request.add     ([request](NSString *u)      { fgPushArgs(request, @[ u ?: @"" ]); });
    e.Loaded.add      ([loaded](FGAdsInfo *i)       { fgPushInfo(loaded, i); });
    e.FailedToLoad.add([failedToLoad](FGAdsInfo *i) { fgPushInfo(failedToLoad, i); });
    e.Shown.add       ([shown](FGAdsInfo *i)        { fgPushInfo(shown, i); });
    e.Hidden.add      ([hidden](FGAdsInfo *i)       { fgPushInfo(hidden, i); });
    e.Clicked.add     ([clicked](FGAdsInfo *i)      { fgPushInfo(clicked, i); });
    e.RevenuePaid.add ([revenuePaid](FGAdsInfo *i)  { fgPushInfo(revenuePaid, i); });
}

static void fgWireAdEvents(void) {
    fgWireFull(@"ad.interstitial", FGPublicEvent::Interstitial);
    fgWireFull(@"ad.app_open", FGPublicEvent::AppOpen);

    // ⚠️ format = "reward" (KHÔNG phải "rewarded"); có Completed.
    FGPublicEvent::RewardedEvents &r = FGPublicEvent::Rewarded;
    r.Request.add     ([](NSString *u)  { fgPushArgs(@"ad.reward.request", @[ u ?: @"" ]); });
    r.Loaded.add      ([](FGAdsInfo *i) { fgPushInfo(@"ad.reward.loaded", i); });
    r.FailedToLoad.add([](FGAdsInfo *i) { fgPushInfo(@"ad.reward.failed_to_load", i); });
    r.Shown.add       ([](FGAdsInfo *i) { fgPushInfo(@"ad.reward.shown", i); });
    r.FailedToShow.add([](FGAdsInfo *i) { fgPushInfo(@"ad.reward.failed_to_show", i); });
    r.Clicked.add     ([](FGAdsInfo *i) { fgPushInfo(@"ad.reward.clicked", i); });
    r.Closed.add      ([](FGAdsInfo *i) { fgPushInfo(@"ad.reward.closed", i); });
    r.Completed.add   ([](FGAdsInfo *i) { fgPushInfo(@"ad.reward.completed", i); });

    fgWireBanner(@"ad.banner", FGPublicEvent::Banner);
    fgWireBanner(@"ad.mrec", FGPublicEvent::MRec);
}

static void fgWireIapEvents(void) {
    FGEvent::IAP::OnIAPInitialized.add           ([](BOOL ok)                  { fgPushArgs(@"iap.initialized", @[ @(ok) ]); });
    FGEvent::IAP::OnPurchaseProcessing.add       ([](NSString *p)              { fgPushArgs(@"iap.processing", @[ p ?: @"" ]); });
    FGEvent::IAP::OnPurchaseCompleted.add        ([](NSString *p, NSString *t) { fgPushArgs(@"iap.completed", @[ p ?: @"", t ?: @"" ]); });
    FGEvent::IAP::OnPurchaseFailed.add           ([](NSString *p, NSString *r) { fgPushArgs(@"iap.failed", @[ p ?: @"", r ?: @"" ]); });
    FGEvent::IAP::OnRestorePurchasesCompleted.add([](BOOL ok)                  { fgPushArgs(@"iap.restored", @[ @(ok) ]); });
}

+ (void)start {
    static BOOL started = NO;
    if (!started) {
        started = YES;
        fgWireAdEvents();
        fgWireIapEvents();
        FGEvent::InitEvent::OnSDKReady.add([] { fgPush(@"sdk.ready"); });
        // Bản CÔNG KHAI (bắn sau khi ads đã xử lý bản nội bộ FGEvent::RemoteConfig) — y Unity cho game.
        FGPublicEvent::RemoteConfig::OnRemoteConfigFetched.add([] { fgPush(@"remoteconfig.fetched"); });
        FGPublicEvent::Attribution::OnUserSourceResolved.add([](FGUserSource s) {
            fgPushArgs(@"attribution.user_source_resolved", @[ @((NSInteger)s) ]);
        });
        // iOS không có native ads (U: FGNativeJni no-op ngoài Android) ⇒ signal không bao giờ bắn; nối cho khớp protocol.
        FGPublicEvent::Native::OnPauseChanged.add([](BOOL paused) {
            fgEmitObj(@"native.pause", @{ @"paused": @(paused) });
        });
    }
    if ([FGInitStateMachine IsReady]) fgPush(@"sdk.ready");
}

@end
