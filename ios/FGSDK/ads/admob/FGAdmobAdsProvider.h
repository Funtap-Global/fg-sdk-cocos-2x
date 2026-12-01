//
//  FGAdmobAdsProvider.h — U:Ads/Providers/Admob/FGAdmobAdsProvider.cs (4.1.0), mirror KA/ads/admob/FGAdmobAdsProvider.kt
//  (18.F1–F3): AdMob provider, **N ad full màn mỗi format, keyed theo ad unit id** (`FullscreenSlot`) — mỗi slot tự giữ
//  retry / request_count / lý do lỗi / placement / params / callback, để hai vị trí (group) cùng format load song song
//  không đè nhau và một unit no-fill không kéo backoff của unit khác. Banner và MRec vẫn một view mỗi loại.
//  Provider không tự nạp sẵn và không tự hiện banner (bắn `OnBannerLoaded`, orchestrator quyết).
//
//  API C# của GMA Unity plugin → `FGAdmobFullscreenAd` / `FGAdmobBannerView` / `FGAdmobMobileAds` (GMA iOS ~> 13.0);
//  tracking verbatim ở `FGAdmobTracking`. Mọi hàm được gọi trên main thread (FGAds marshal); callback GMA đưa về main
//  (`FGMainThreadDispatcher enqueue:` ⇔ `EnqueueCallback`).
//
//  ⚠️ GMA iOS đọc `GADApplicationIdentifier` trong Info.plist do app host / tooling cấp.
//
#pragma once
#import <Foundation/Foundation.h>
#import "../IFGAdsProvider.h"

NS_ASSUME_NONNULL_BEGIN

@class FGAdmobProviderOptions;

@interface FGAdmobAdsProvider : NSObject <IFGAdsProvider>

/// `new FGAdmobAdsProvider(options)` — nil → options mặc định (`options ?? new FGAdmobProviderOptions()`).
- (instancetype)initWithOptions:(nullable FGAdmobProviderOptions *)options NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
