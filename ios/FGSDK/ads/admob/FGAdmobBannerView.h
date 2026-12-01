//
//  FGAdmobBannerView.h — ⇔ C# `GoogleMobileAds.Api.BannerView` (banner + MRec) chạy trên plugin iOS của GMA Unity 11.0.0
//  (`GADUBanner` + `GADUPluginUtil` trong `Assets/Plugins/iOS/unity-plugin-library.a`, tag 4.1.0). Mirror
//  KA/ads/admob/FGAdmobBannerView.kt (bản Android mirror plugin Java `com.google.unity.ads.Banner`).
//  Hành vi plugin iOS:
//   - view chỉ được gắn vào view của VC game (`unityGLViewController.view`) lúc `bannerViewDidReceiveAd:` (gỡ khỏi cha cũ rồi
//     gắn lại mỗi lần load/refresh) và được đặt lại vị trí ngay lúc đó;
//   - `Hide()`/`Show()` = `hidden` YES/NO (không có pause như Android) — trạng thái giữ qua các lần refresh;
//   - preset: `center` của view bám SAFE AREA của view cha (`safeAreaLayoutGuide.layoutFrame`); Custom `(x, y)` = point tính
//     từ GỐC SAFE AREA (không phải mép màn hình);
//   - adaptive full width = chiều rộng safe area của key window (`GADUDeviceSafeWidth`).
//  Header không import GMA.
//
#pragma once
#import <UIKit/UIKit.h>
#import "../../util/FGSDKDefines.h"
#import "FGAdmobFullscreenAd.h" // FGAdmobAdError / FGAdmobAdValue

NS_ASSUME_NONNULL_BEGIN

/// `GoogleMobileAds.Api.AdPosition` (giá trị từ GoogleMobileAds.Core.dll tag 4.1.0) = `GADAdPosition` của plugin iOS.
typedef NS_ENUM(NSInteger, FGAdmobAdPosition) {
    FGAdmobAdPositionCustom = -1,
    FGAdmobAdPositionTop = 0,
    FGAdmobAdPositionBottom = 1,
    FGAdmobAdPositionTopLeft = 2,
    FGAdmobAdPositionTopRight = 3,
    FGAdmobAdPositionBottomLeft = 4,
    FGAdmobAdPositionBottomRight = 5,
    FGAdmobAdPositionCenter = 6,
};

/// Các `AdSize` provider dùng (U:887-889, 1044).
typedef NS_ENUM(NSInteger, FGAdmobAdSize) {
    FGAdmobAdSizeBanner,                     // AdSize.Banner (320x50)
    FGAdmobAdSizeAnchoredAdaptiveFullWidth,  // GetCurrentOrientationAnchoredAdaptiveBannerAdSizeWithWidth(AdSize.FullWidth)
    FGAdmobAdSizeMediumRectangle,            // AdSize.MediumRectangle (300x250)
};

/// U:Ads/Providers/Admob/FGAdmobAdsProvider.cs:905-919 `ToAdPosition(name, fallback)`.
FOUNDATION_EXPORT NSInteger FGAdmobToAdPosition(NSString *_Nullable name, NSInteger fallback);

#if FGSDK_HAS_ADMOB

@interface FGAdmobBannerView : NSObject

@property (nonatomic, copy, nullable) void (^OnBannerAdLoaded)(void);
@property (nonatomic, copy, nullable) void (^OnBannerAdLoadFailed)(FGAdmobAdError *_Nullable error);
@property (nonatomic, copy, nullable) void (^OnAdClicked)(void);
@property (nonatomic, copy, nullable) void (^OnAdPaid)(FGAdmobAdValue *adValue);

/// `new BannerView(adUnitId, size, position)`. Phải gọi trên main (GMA tính adaptive size trên main).
- (instancetype)initWithAdUnitId:(NSString *)adUnitId size:(FGAdmobAdSize)size adPosition:(NSInteger)adPosition
    NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// `LoadAd(new AdRequest())`.
- (void)LoadAd;
- (void)Show;
- (void)Hide;
/// Gỡ khỏi màn hình + cắt delegate; event không bắn nữa.
- (void)Destroy;
/// `SetPosition(AdPosition)` — mã FGAdmobAdPosition (int ép thẳng như C#).
- (void)SetPosition:(NSInteger)adPosition;
/// `SetPosition(int x, int y)` — point từ gốc safe area của view game.
- (void)SetPositionX:(NSInteger)x y:(NSInteger)y;

@end

#endif // FGSDK_HAS_ADMOB

NS_ASSUME_NONNULL_END
