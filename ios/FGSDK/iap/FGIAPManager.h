//
//  FGIAPManager.h — U:IAP/FGIAPManager.cs (4.1.1-beta.3), mirror KA/iap/FGIAPManager.kt. StoreKit 1 thay Google Play Billing.
//  ⚠️ chỉ module này import StoreKit. Guard compile-time UNITY_IAP_ENABLE (tên verbatim dù là StoreKit).
//  Luồng (Unity 4.1.1: GIAO ĐỒ TRƯỚC, CONFIRM SAU; đơn chưa ai nhận thì GIỮ, chưa confirm):
//    Init: LoadPacksFromJson → SKProductsRequest → cache → OnIAPInitialized(true) → FetchPurchases
//    Purchase/BuyProduct → StartPurchase: lưu callback THEO productId → guard (init, product, đơn đang giữ → giao luôn,
//      non-consumable đã mua) → OnPurchaseProcessing → SKPayment addPayment
//    `.purchased` → OnPurchasePending: trùng trong phiên → bỏ; đã giao (fg_iap_granted) → chỉ finish; else DeliverPending:
//      callback của gói (Success) → không có thì PurchaseHandler của game → không ai nhận thì GIỮ (chưa finish)
//    FinishGrant: MarkGranted → ConfirmOrder (orders++ + finishTransaction) → FireTrackingSuccess → OnPurchaseCompleted
//    `.deferred` → chỉ callback Purchase nhận Pending, callback vẫn giữ · `.failed` → map SKError → FGPurchaseStatus
//  ⚠️ quirk 15: verify server bypass. af_purchase: PurchaseConnector tự bắn (tracking own) — KHÔNG gọi thủ công ở đây.
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGSDK iOS là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGIAPManager : NSObject

/// U:FGIAPManager.cs:75 — message của Pending khi thanh toán bị hoãn (Ask to Buy).
@property (class, nonatomic, readonly) NSString *PurchaseDeferredMessage;

/// Kotlin `register()` — idempotent; wire facade FGEvent::IAP luôn (kể cả guard tắt), rồi loadOrders + initBilling.
+ (void)register;

/// U:FGIAPManager.cs:679-690 — giao lại đơn đang giữ + tải lại danh sách đơn. Chưa init → Warning.
+ (void)CheckPendingPurchases;

@end

NS_ASSUME_NONNULL_END
