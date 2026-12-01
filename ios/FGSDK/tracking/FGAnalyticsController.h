//
//  FGAnalyticsController.h — U:Analytics/Internal/FGAnalyticsController.cs (mirror KA/tracking/FGAnalyticsController.kt).
//  Unity tạo orchestrator + nối bus TRONG `Initialize` (sau consent) nên event game bắn trước consent bị bỏ.
//  LỆCH CÓ CHỦ Ý (QD4-3): port tạo orchestrator + nối bus ngay ở `initSDK` → event trước consent nằm trong queue của
//  orchestrator (state NotInitialized) và được flush khi tracking ready, không mất.
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGAnalyticsController.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGAnalyticsController : NSObject

/// Gọi 1 lần ở `+[FGSDKIOS initSDK]`: tạo orchestrator, `FGTracking InitializeEvent`, nghe OnInitTracking; rồi (⇔ Start
/// Unity 4.1.1) `FGRemoteConfigFirebase RegisterEvent` + `FGFirebaseTrackingService Prepare` — Firebase lên trước consent.
+ (void)register;

/// Từ OnInitTracking (main thread) — exception bay lên để FGSDKIOS bắn OnConsentFailed như Unity.
+ (void)Initialize:(BOOL)isConsent isATTAuthorized:(BOOL)isATTAuthorized;

@end

NS_ASSUME_NONNULL_END
