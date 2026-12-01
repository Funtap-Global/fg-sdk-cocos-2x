//
//  FGAdmobFullscreenAd.h — lớp mỏng thay phần API C# `GoogleMobileAds.Api` (GMA Unity plugin 11.0.0, tag 4.1.0) mà
//  U:Ads/Providers/Admob/FGAdmobAdsProvider.cs dùng cho ad full màn: `InterstitialAd / RewardedAd / AppOpenAd.Load` + event
//  + `CanShowAd() / Show() / Destroy()`, `MobileAds.Initialize`, `AdValue / AdError / Reward`. Mirror phần tương ứng của
//  KA/ads/admob/FGAdmobGateway.kt (iOS không cần gateway giả — không có test đơn vị). Hành vi theo plugin iOS
//  `unity-plugin-library.a` (GADUInterstitial / GADURewardedAd / GADUAppOpenAd / GADUPluginUtil).
//  Header không import GMA (pod để public mọi header) — GMA chỉ ở .mm.
//
#pragma once
#import <UIKit/UIKit.h>
#import "../../util/FGSDKDefines.h"

NS_ASSUME_NONNULL_BEGIN

/// `LoadAdError` / `AdError` rút gọn: `GetCode()` (= `NSError.code` trên iOS), `GetMessage()` (= localizedDescription).
@interface FGAdmobAdError : NSObject
@property (nonatomic, readonly) NSInteger Code;
@property (nonatomic, copy, readonly, nullable) NSString *Message;
- (instancetype)initWithCode:(NSInteger)code message:(nullable NSString *)message NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
/// nil → nil.
+ (nullable FGAdmobAdError *)FromNSError:(nullable NSError *)error;
@end

/// `AdValue`: `Value` = MICROS (plugin iOS đổi `GADAdValue.value` đơn vị tiền × 10^6 → long), `CurrencyCode`.
@interface FGAdmobAdValue : NSObject
@property (nonatomic, readonly) int64_t ValueMicros;
@property (nonatomic, copy, readonly, nullable) NSString *CurrencyCode;
- (instancetype)initWithValueMicros:(int64_t)valueMicros currencyCode:(nullable NSString *)currencyCode NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
/// Plugin iOS: `[value decimalNumberByMultiplyingByPowerOf10:6].longLongValue`.
+ (int64_t)MicrosFromDecimal:(nullable NSDecimalNumber *)value;
@end

/// `Reward` (`Amount` double, `Type`).
@interface FGAdmobReward : NSObject
@property (nonatomic, readonly) double Amount;
@property (nonatomic, copy, readonly, nullable) NSString *Type;
- (instancetype)initWithAmount:(double)amount type:(nullable NSString *)type NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

#if FGSDK_HAS_ADMOB

@class FGAdmobFullscreenAd;
typedef void (^FGAdmobFullscreenLoadCallback)(FGAdmobFullscreenAd *_Nullable ad, FGAdmobAdError *_Nullable error);

/**
 * ⇔ C# `InterstitialAd` / `RewardedAd` / `AppOpenAd`. Event gọi trên thread GMA gọi delegate (main) — provider tự đưa về
 * main. Mọi lời gọi GMA chạy trên main (đang ở main → chạy ngay).
 */
@interface FGAdmobFullscreenAd : NSObject

@property (nonatomic, copy, nullable) void (^OnAdPaid)(FGAdmobAdValue *adValue);
@property (nonatomic, copy, nullable) void (^OnAdImpressionRecorded)(void);
@property (nonatomic, copy, nullable) void (^OnAdClicked)(void);
@property (nonatomic, copy, nullable) void (^OnAdFullScreenContentClosed)(void);
@property (nonatomic, copy, nullable) void (^OnAdFullScreenContentFailed)(FGAdmobAdError *_Nullable error);

- (instancetype)init NS_UNAVAILABLE;

/// GMA Unity giữ cờ `_canShowAd`: YES lúc vừa load, NO sau Show()/Destroy() — ad full màn chỉ show một lần.
- (BOOL)CanShowAd;
/// Inter / AppOpen.
- (void)Show;
/// Rewarded: `onUserEarnedReward` ⇔ `Show(Action<Reward>)`.
- (void)ShowWithReward:(void (^_Nullable)(FGAdmobReward *reward))onUserEarnedReward;
/// Chỉ hạ cờ CanShowAd (xem .mm).
- (void)Destroy;

+ (void)LoadInterstitial:(NSString *)adUnitId callback:(FGAdmobFullscreenLoadCallback)callback;
+ (void)LoadRewarded:(NSString *)adUnitId callback:(FGAdmobFullscreenLoadCallback)callback;
+ (void)LoadAppOpen:(NSString *)adUnitId callback:(FGAdmobFullscreenLoadCallback)callback;

@end

/// `MobileAds.Initialize(callback)`. `onFailed` chỉ khi GMA ném lúc start (vd thiếu `GADApplicationIdentifier`).
@interface FGAdmobMobileAds : NSObject
+ (void)Initialize:(dispatch_block_t)onComplete onFailed:(void (^)(NSString *message))onFailed;
@end

/// ⇔ `GADUPluginUtil.unityGLViewController` = `UIApplication.delegate.window.rootViewController` (VC game). nil → keyWindow.
FOUNDATION_EXPORT UIViewController *_Nullable FGAdmobGameViewController(void);

#endif // FGSDK_HAS_ADMOB

NS_ASSUME_NONNULL_END
