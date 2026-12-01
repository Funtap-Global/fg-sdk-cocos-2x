//
//  FGEventTypes.h — mirror KA/event/FGEventTypes.kt.
//  `Params` (typealias Kotlin) đã typedef `FGParams` ở util/FGSDKDefines.h — KHÔNG lặp ở đây.
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGEventTypes.h là ObjC++ — chỉ include từ file .mm"
#endif

/// spec §3.6 — FGEvent.ProviderType (U:Public/Common/FGEvent.cs:279-284). Tên VERBATIM theo Kotlin (không thêm prefix FG).
/// QD5: Unity 4.1.0 KHÔNG có AppLovin ở đây — AppLovin là service mirror sau router, không phải provider.
/// `ProviderTypeFacebook`: Facebook đã gỡ khỏi SDK (2026-10-08) — giá trị giữ để code game cũ biên dịch (bridge vẫn
/// nhận "Facebook"); event gửi Facebook bị bỏ qua vì không còn service nào mang type này.
typedef NS_ENUM(NSInteger, ProviderType) {
    ProviderTypeFirebase  = 0,
    ProviderTypeAppsFlyer = 1,
    ProviderTypeFacebook  = 2,
};

/// Kotlin `ProviderType.from(v)` — ngoài range fallback Firebase.
static inline ProviderType ProviderTypeFrom(NSInteger v) {
    switch (v) {
        case 1:  return ProviderTypeAppsFlyer;
        case 2:  return ProviderTypeFacebook;
        default: return ProviderTypeFirebase;
    }
}

/// Tên enum C# (log / router).
static inline NSString *ProviderTypeName(ProviderType t) {
    switch (t) {
        case ProviderTypeAppsFlyer: return @"AppsFlyer";
        case ProviderTypeFacebook:  return @"Facebook";
        default:                    return @"Firebase";
    }
}

/**
 * U:Public/Common/FGPurchaseStatus.cs (4.1.1-beta.2) — kết quả `Purchase`. Tên + thứ tự VERBATIM (bridge gửi tên enum).
 * `Pending` có thể tới trước `Success` của cùng lượt mua (Ask to Buy / thanh toán chậm) — callback vẫn được giữ.
 */
typedef NS_ENUM(NSInteger, FGPurchaseStatus) {
    FGPurchaseStatusSuccess          = 0,
    FGPurchaseStatusPending          = 1,
    FGPurchaseStatusCancelled        = 2,
    FGPurchaseStatusPaymentDeclined  = 3,
    FGPurchaseStatusAlreadyOwned     = 4,
    FGPurchaseStatusProductNotFound  = 5,
    FGPurchaseStatusStoreUnavailable = 6,
    FGPurchaseStatusNotInitialized   = 7,
    FGPurchaseStatusFailed           = 8,
};

/// Tên enum C# (`ToString()`) — giá trị `status` trên bridge.
static inline NSString *FGPurchaseStatusName(FGPurchaseStatus s) {
    switch (s) {
        case FGPurchaseStatusSuccess:          return @"Success";
        case FGPurchaseStatusPending:          return @"Pending";
        case FGPurchaseStatusCancelled:        return @"Cancelled";
        case FGPurchaseStatusPaymentDeclined:  return @"PaymentDeclined";
        case FGPurchaseStatusAlreadyOwned:     return @"AlreadyOwned";
        case FGPurchaseStatusProductNotFound:  return @"ProductNotFound";
        case FGPurchaseStatusStoreUnavailable: return @"StoreUnavailable";
        case FGPurchaseStatusNotInitialized:   return @"NotInitialized";
        case FGPurchaseStatusFailed:           return @"Failed";
    }
    return [NSString stringWithFormat:@"%ld", (long)s];
}

/**
 * spec §3.6 — FGEvent.FGInitState [Flags]. Bitmask.
 * ⚠️ Giữ nguyên chính tả gốc `Analystic` (thiếu chữ).
 */
typedef NS_OPTIONS(NSInteger, FGInitState) {
    FGInitStateNone      = 0,
    FGInitStateAnalystic = 1 << 0,
    FGInitStateAds       = 1 << 1,
    FGInitStateConsent   = 1 << 2, // tồn tại nhưng KHÔNG dùng trong state machine
};
