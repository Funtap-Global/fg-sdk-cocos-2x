//
//  FGFirebaseTrackingService.h — U:Analytics/Tracking/Providers/Firebase/FGFirebaseTrackingService.cs 4.1.1-beta.3 (mirror
//  KA/tracking/firebase/FGFirebaseTrackingService.kt). Chỉ thư mục firebase/ import Firebase Analytics (import trong .mm).
//  4.1.1-beta.1: Firebase init NGAY lúc mở app, TRƯỚC consent (`Prepare`) — set user id, gắn sink funnel, bắn
//  FirebaseInitComplete; `Initialize` (sau consent) chờ Prepare xong rồi chỉ áp consent + network user property.
//  Init lỗi → không gọi hàm Firebase nào nhưng vẫn báo ready (đúng 1 lần).
//
#pragma once
#import <Foundation/Foundation.h>
#import "../IFGTrackingService.h"

#if !defined(__OBJC__)
#error "FGFirebaseTrackingService.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

/// Kết quả map consent (U:…:137-160) — tách thuần để soát.
struct FGFirebaseConsentResult {
    BOOL AdUserData;
    BOOL AdPersonalization;
    BOOL AdStorage;
    BOOL AnalyticsStorage;
};

@interface FGFirebaseTrackingService : NSObject <IFGTrackingService>

/**
 * U:…:42-93 `Prepare()` — idempotent, gọi từ FGAnalyticsController register (⇔ FGAnalyticsController.Start). Vòng main
 * sau: configure FIRApp → user id + `fg_user_id` + `legacy_device_id` → AttachSink funnel → Complete(Firebase) →
 * `FGEvent::InitEvent::FirebaseReady = true` → FirebaseInitComplete. Lỗi → chỉ log (funnel dừng ở Firebase).
 */
+ (void)Prepare;

/// AdUserData = AdStorage = CanRequestAds && ATT; AdPersonalization = HasConsentForAds && ATT; AnalyticsStorage = isConsent.
+ (FGFirebaseConsentResult)ConsentMapping:(BOOL)canRequestAds
                         hasConsentForAds:(BOOL)hasConsentForAds
                                isConsent:(BOOL)isConsent
                          isATTAuthorized:(BOOL)isATTAuthorized;

/// U:…:217-241 — kết quả chỉ chứa NSString / NSNumber số nguyên (long long) / NSNumber số thực (double); NSNull bị bỏ.
+ (NSDictionary<NSString *, id> *)ConvertParameters:(FGParams _Nullable)parameters;

@end

NS_ASSUME_NONNULL_END
