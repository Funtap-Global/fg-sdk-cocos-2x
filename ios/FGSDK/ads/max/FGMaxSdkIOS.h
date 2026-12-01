//
//  FGMaxSdkIOS.h — IFGMaxSdk trên AppLovinSDK iOS 13.6.0 (⇔ KA/ads/max/FGMaxSdkAndroid.kt). Dựng lại đúng phần
//  `MaxSdkiOS.cs` + plugin iOS `MAUnityAdManager.m` / `MAUnityPlugin.mm` (plugin MAX Unity 8.6.0 trong fg-sdk
//  `Assets/MaxSdk/AppLovin/Plugins/iOS/`) làm cho FGMaxAdsProvider:
//   - fullscreen: một instance cho mỗi ad unit id (`retrieveInterstitial/RewardedAd/AppOpenAd`); `Show*` của C# kiểm ready
//     trước, chưa ready thì chỉ log cảnh báo.
//   - ad view (banner/MRec): `createAdView` dựng view ẩn trong view của root VC rồi `loadAd`; tạo lại cùng id = dùng lại
//     view, ẩn đi và nạp lại; show = hidden NO + startAutoRefresh; hide = hidden YES + stopAutoRefresh; load xong lúc
//     đang ẩn → stopAutoRefresh. Vị trí/kích thước = `positionAdViewForAdUnitIdentifier` (Auto Layout theo safe area,
//     banner top/bottom full ngang, chiều cao adaptive trừ khi `adaptive_banner=false`).
//   - callback: một delegate cho mọi format (như plugin), định tuyến theo `ad.format` / theo map id; luôn đẩy qua hàng
//     đợi main.
//
#pragma once
#import <Foundation/Foundation.h>
#import "FGMaxSdk.h"
#import "../../util/FGSDKDefines.h"

NS_ASSUME_NONNULL_BEGIN

// Chỉ khai khi build kèm AppLovinSDK — dùng lớp này ngoài #if FGSDK_HAS_MAX là lỗi compile ở tổ hợp không MAX.
#if FGSDK_HAS_MAX
@interface FGMaxSdkIOS : NSObject <IFGMaxSdk>
@end
#endif

NS_ASSUME_NONNULL_END
