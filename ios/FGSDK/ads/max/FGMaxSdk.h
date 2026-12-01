//
//  FGMaxSdk.h — mirror KA/ads/max/FGMaxSdk.kt: lớp mỏng thay `MaxSdk` + `MaxSdkCallbacks` (C# plugin MAX Unity 8.6.0) mà
//  U:Ads/Providers/Max/FGMaxAdsProvider.cs gọi. Provider port từng dòng gọi qua @protocol IFGMaxSdk; bản thật là
//  FGMaxSdkIOS (dựng lại đúng việc plugin iOS `MAUnityAdManager.m` / `MAUnityPlugin.mm` làm với AppLovinSDK 13.6.0).
//
//  Mọi hàm gọi trên main thread. Callback bắn về main thread, LUÔN qua hàng đợi (plugin đẩy callback sang hàng đợi nền
//  rồi mới về Unity — không bao giờ chạy lồng trong lời gọi load/show).
//
#pragma once
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// `MaxSdkBase.SdkConfiguration` — phần provider đọc.
@interface FGMaxSdkConfiguration : NSObject
@property (nonatomic, copy, readonly, nullable) NSString *CountryCode;
- (instancetype)initWithCountryCode:(nullable NSString *)countryCode NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

/// `MaxSdkBase.AdInfo` (plugin iOS `adInfoForAd:`): `AdFormat` = nhãn format của MAX (`MAAdFormat.label`).
@interface FGMaxAdInfo : NSObject
@property (nonatomic, copy, readonly, nullable) NSString *AdUnitIdentifier;
@property (nonatomic, copy, readonly, nullable) NSString *AdFormat;
@property (nonatomic, copy, readonly, nullable) NSString *NetworkName;
@property (nonatomic, copy, readonly, nullable) NSString *NetworkPlacement;
@property (nonatomic, copy, readonly, nullable) NSString *Placement;
@property (nonatomic, copy, readonly, nullable) NSString *CreativeIdentifier;
@property (nonatomic, readonly) double Revenue;
@property (nonatomic, copy, readonly, nullable) NSString *RevenuePrecision;
@property (nonatomic, readonly) long long LatencyMillis;
@property (nonatomic, copy, readonly, nullable) NSString *DspName;
- (instancetype)initWithAdUnitIdentifier:(nullable NSString *)adUnitIdentifier
                                AdFormat:(nullable NSString *)adFormat
                             NetworkName:(nullable NSString *)networkName
                        NetworkPlacement:(nullable NSString *)networkPlacement
                               Placement:(nullable NSString *)placement
                      CreativeIdentifier:(nullable NSString *)creativeIdentifier
                                 Revenue:(double)revenue
                        RevenuePrecision:(nullable NSString *)revenuePrecision
                           LatencyMillis:(long long)latencyMillis
                                 DspName:(nullable NSString *)dspName NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

/// `MaxSdkBase.ErrorInfo` — phần provider đọc.
@interface FGMaxErrorInfo : NSObject
@property (nonatomic, readonly) NSInteger Code;
@property (nonatomic, copy, readonly, nullable) NSString *Message;
- (instancetype)initWithCode:(NSInteger)code Message:(nullable NSString *)message NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

/// `MaxSdkBase.Reward`.
@interface FGMaxReward : NSObject
@property (nonatomic, copy, readonly, nullable) NSString *Label;
@property (nonatomic, readonly) NSInteger Amount;
- (instancetype)initWithLabel:(nullable NSString *)label Amount:(NSInteger)amount NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

typedef void (^FGMaxAdInfoEvent)(NSString *adUnitId, FGMaxAdInfo *adInfo);
typedef void (^FGMaxErrorEvent)(NSString *adUnitId, FGMaxErrorInfo *errorInfo);
typedef void (^FGMaxDisplayFailedEvent)(NSString *adUnitId, FGMaxErrorInfo *errorInfo, FGMaxAdInfo *adInfo);
typedef void (^FGMaxRewardEvent)(NSString *adUnitId, FGMaxReward *reward, FGMaxAdInfo *adInfo);

/// `MaxSdkCallbacks.Interstitial` / `.AppOpen` — block rỗng = chưa đăng ký (event tới thì rơi, y Unity).
@interface FGMaxFullscreenCallbacks : NSObject
@property (nonatomic, copy, nullable) FGMaxAdInfoEvent OnAdLoadedEvent;
@property (nonatomic, copy, nullable) FGMaxErrorEvent OnAdLoadFailedEvent;
@property (nonatomic, copy, nullable) FGMaxAdInfoEvent OnAdDisplayedEvent;
@property (nonatomic, copy, nullable) FGMaxAdInfoEvent OnAdClickedEvent;
@property (nonatomic, copy, nullable) FGMaxAdInfoEvent OnAdHiddenEvent;
@property (nonatomic, copy, nullable) FGMaxDisplayFailedEvent OnAdDisplayFailedEvent;
@property (nonatomic, copy, nullable) FGMaxAdInfoEvent OnAdRevenuePaidEvent;
@end

/// `MaxSdkCallbacks.Rewarded`.
@interface FGMaxRewardedCallbacks : FGMaxFullscreenCallbacks
@property (nonatomic, copy, nullable) FGMaxRewardEvent OnAdReceivedRewardEvent;
@end

/// `MaxSdkCallbacks.Banner` / `.MRec` — FG chỉ nghe 4 event này.
@interface FGMaxAdViewCallbacks : NSObject
@property (nonatomic, copy, nullable) FGMaxAdInfoEvent OnAdLoadedEvent;
@property (nonatomic, copy, nullable) FGMaxErrorEvent OnAdLoadFailedEvent;
@property (nonatomic, copy, nullable) FGMaxAdInfoEvent OnAdClickedEvent;
@property (nonatomic, copy, nullable) FGMaxAdInfoEvent OnAdRevenuePaidEvent;
@end

/// `MaxSdkBase.AdViewPosition` + `ToSnakeCaseString()` (chuỗi plugin native nhận).
@interface FGMaxAdViewPosition : NSObject
@property (class, nonatomic, readonly) NSString *TopLeft;      // "top_left"
@property (class, nonatomic, readonly) NSString *TopCenter;    // "top_center"
@property (class, nonatomic, readonly) NSString *TopRight;     // "top_right"
@property (class, nonatomic, readonly) NSString *Centered;     // "centered"
@property (class, nonatomic, readonly) NSString *CenterLeft;   // "center_left"
@property (class, nonatomic, readonly) NSString *CenterRight;  // "center_right"
@property (class, nonatomic, readonly) NSString *BottomLeft;   // "bottom_left"
@property (class, nonatomic, readonly) NSString *BottomCenter; // "bottom_center"
@property (class, nonatomic, readonly) NSString *BottomRight;  // "bottom_right"
/**
 * `((MaxSdkBase.AdViewPosition) adPosition).ToSnakeCaseString()` — thứ tự enum C#: 0 TopLeft, 1 TopCenter, 2 TopRight,
 * 3 Centered, 4 CenterLeft, 5 CenterRight, 6 BottomLeft, 7 BottomCenter, 8 BottomRight. Số ngoài khoảng rơi vào nhánh
 * `else` của ToSnakeCaseString → "bottom_right" (U:Assets/MaxSdk/Scripts/MaxSdkBase.cs:109-120,796-834).
 */
+ (NSString *)FromInt:(NSInteger)adPosition;
- (instancetype)init NS_UNAVAILABLE;
@end

@protocol IFGMaxSdk <NSObject>

/// `MaxSdk.InitializeSdk()` + `MaxSdkCallbacks.OnSdkInitializedEvent`. `sdkKey` Unity lấy từ AppLovinSettings.
- (void)InitializeSdk:(NSString *)sdkKey onSdkInitialized:(void (^)(FGMaxSdkConfiguration *config))onSdkInitialized;

- (void)SetUserId:(NSString *)userId;
- (void)SetHasUserConsent:(BOOL)hasUserConsent;
- (void)SetDoNotSell:(BOOL)doNotSell;
- (void)SetExtraParameter:(NSString *)key value:(nullable NSString *)value;
- (void)SetVerboseLogging:(BOOL)enabled;
- (void)SetCreativeDebuggerEnabled:(BOOL)enabled;

// `MaxSdkCallbacks.<Format>.On*Event += …` — nil = chưa đăng ký.
@property (nonatomic, strong, nullable) FGMaxFullscreenCallbacks *InterstitialCallbacks;
@property (nonatomic, strong, nullable) FGMaxRewardedCallbacks *RewardedCallbacks;
@property (nonatomic, strong, nullable) FGMaxFullscreenCallbacks *AppOpenCallbacks;
@property (nonatomic, strong, nullable) FGMaxAdViewCallbacks *BannerCallbacks;
@property (nonatomic, strong, nullable) FGMaxAdViewCallbacks *MRecCallbacks;

- (void)LoadInterstitial:(NSString *)adUnitId;
- (BOOL)IsInterstitialReady:(NSString *)adUnitId;
- (void)ShowInterstitial:(NSString *)adUnitId;

- (void)LoadRewardedAd:(NSString *)adUnitId;
- (BOOL)IsRewardedAdReady:(NSString *)adUnitId;
- (void)ShowRewardedAd:(NSString *)adUnitId;

- (void)LoadAppOpenAd:(NSString *)adUnitId;
- (BOOL)IsAppOpenAdReady:(NSString *)adUnitId;
- (void)ShowAppOpenAd:(NSString *)adUnitId;

/// `MaxSdk.CreateBanner(id, BannerPosition)` (API cũ ⇒ `AdViewConfiguration(position)`, IsAdaptive = true).
- (void)CreateBanner:(NSString *)adUnitId position:(NSString *)position;
- (void)SetBannerExtraParameter:(NSString *)adUnitId key:(NSString *)key value:(nullable NSString *)value;
- (void)ShowBanner:(NSString *)adUnitId;
- (void)HideBanner:(NSString *)adUnitId;

- (void)CreateMRec:(NSString *)adUnitId position:(NSString *)position;
/// Toạ độ point, gốc trên-trái (x theo mép trái view gốc, y theo mép trên vùng an toàn) — đúng `MaxSdk.UpdateMRecPosition(id, x, y)`.
- (void)UpdateMRecPosition:(NSString *)adUnitId x:(CGFloat)x y:(CGFloat)y;
- (void)UpdateMRecPosition:(NSString *)adUnitId position:(NSString *)position;
- (void)ShowMRec:(NSString *)adUnitId;
- (void)HideMRec:(NSString *)adUnitId;
- (void)DestroyMRec:(NSString *)adUnitId;

/// `FGUtils.ScreenToMRecPosMax` (U:Public/Utils/FGUtils.cs:73-83) — cần thông số màn hình của nền tảng.
- (CGPoint)ScreenToMRecPosMax:(CGPoint)screenPos;

@end

NS_ASSUME_NONNULL_END
