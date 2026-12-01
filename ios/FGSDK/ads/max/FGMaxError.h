//
//  FGMaxError.h — U:Ads/Providers/Max/FGMaxAdsProvider.cs:392-440 (mirror KA/ads/max/FGMaxError.kt): `ClassifyAdError`
//  (load) / `ClassifyDisplayError` (display) → reason lowercase verbatim. Mã lỗi = `MaxSdkBase.ErrorCode` (plugin 8.6.0)
//  nhánh iOS: CÓ `FullscreenAdInvalidViewController` (-25, `#if UNITY_IOS`), KHÔNG có `DontKeepActivitiesEnabled`
//  (-5602, `#if UNITY_ANDROID`). `errorInfo == nil` → "unknown".
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class FGMaxErrorInfo;

@interface FGMaxError : NSObject

/// LOAD: NoFill→no_fill, NetworkTimeout→timeout, NetworkError/NoNetwork→network,
/// InvalidAdUnitId / FullscreenAdInvalidViewController→config, khác→unknown.
+ (NSString *)ClassifyAdError:(nullable FGMaxErrorInfo *)errorInfo;

/// DISPLAY: FullscreenAdNotReady→not_ready, FullscreenAdAlreadyShowing→already_used, AdDisplayFailed→render_error,
/// Network*→network, FullscreenAdInvalidViewController / FullscreenAdLoadWhileShowing→invalid_state, khác→unknown.
+ (NSString *)ClassifyDisplayError:(nullable FGMaxErrorInfo *)errorInfo;

/// `{errorInfo?.Code}` trong log C# = tên enum `MaxSdkBase.ErrorCode` bản iOS (mã lạ → số; nil → ""). Chỉ dùng cho log.
+ (NSString *)CodeName:(nullable FGMaxErrorInfo *)errorInfo;

@end

NS_ASSUME_NONNULL_END
