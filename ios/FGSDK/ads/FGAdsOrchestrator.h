//
//  FGAdsOrchestrator.h — U:Ads/Core/FGAdsOrchestrator.cs (4.1.0), mirror KA/ads/FGAdsOrchestrator.kt: điều phối N provider
//  theo DANH SÁCH CÓ THỨ TỰ `providers` của config, và là chỗ duy nhất phân giải (format, group) → ad unit. Thay
//  FGCustomAdsProvider (MAX primary + AdMob backfill cứng). Port nguyên văn, kể cả quirk (đánh dấu
//  `Quirk Unity 4.1.0 (giữ 100%)` trong .mm). Chạy trên main thread (FGAds marshal).
//
#pragma once
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "IFGAdsProvider.h"
#import "FGAdsState.h"
#import "../config/FGAdsConfig.h" // FGAdProvider, FGAdsRuntimeConfig
#import "../util/FGSDKDefines.h"
#include <utility>
#include <vector>

#if !defined(__OBJC__)
#error "FGAdsOrchestrator.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

/// Kotlin `List<Pair<FGAdProvider, IFGAdsProvider?>>` — phần tử impl nil bị bỏ qua (như C#).
typedef std::vector<std::pair<FGAdProvider, id<IFGAdsProvider>>> FGAdsProviderList;

@interface FGAdsOrchestrator : NSObject

/// U:…:29 — không provider nào init xong trong ngần này giây (realtime) → ép SetReady(Ads).
@property (class, nonatomic, readonly) NSInteger InitTimeoutSeconds; // 10

/// Kotlin `@Volatile var State private set` → atomic readonly (getter Is*Ready đọc từ thread game).
@property (atomic, readonly) FGAdsState State;

- (instancetype)initWithConfig:(nullable FGAdsRuntimeConfig *)config
                     providers:(const FGAdsProviderList &)providers NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)Initialize;

// ─── Interstitial ───
/// Nạp cho MỌI provider có unit — AdMob phải có hàng sẵn thì luật ưu tiên group lúc show mới có tác dụng.
- (void)LoadInterstitial:(nullable NSString *)group;
/// `group` chọn ad unit, `placement` chỉ đi vào tracking. Không ai ready → vẫn gọi callback (game chờ ad đóng).
- (void)ShowInterstitial:(NSString *)placement
                playMode:(nullable NSString *)playMode
            currentLevel:(double)currentLevel
                   group:(nullable NSString *)group
              parameters:(nullable FGParams)parameters
  onInterstitialComplete:(void (^_Nullable)(void))onInterstitialComplete;
/// "Có provider nào show được không" — cố tình KHÔNG theo luật ưu tiên group.
- (BOOL)IsInterstitialReady:(nullable NSString *)group;

// ─── Rewarded ───
- (void)LoadReward:(nullable NSString *)placement;
- (void)ShowRewarded:(NSString *)placement
            playMode:(nullable NSString *)playMode
        currentLevel:(double)currentLevel
          onRewarded:(void (^_Nullable)(void))onRewarded
          parameters:(nullable FGParams)parameters
            onFailed:(void (^_Nullable)(NSString *reason))onFailed;
- (BOOL)IsRewardedReady:(nullable NSString *)group;

// ─── Banner ───
- (void)LoadBanner:(nullable NSString *)placement;
- (void)ShowBanner:(NSString *)placement
          playMode:(nullable NSString *)playMode
      currentLevel:(double)currentLevel
        parameters:(nullable FGParams)parameters;
- (void)HideBanner;

// ─── App Open ───
- (void)LoadAppOpen:(nullable NSString *)group;
- (void)ShowAppOpen:(NSString *)placement
           playMode:(nullable NSString *)playMode
       currentLevel:(double)currentLevel
              group:(nullable NSString *)group
         parameters:(nullable FGParams)parameters;
- (BOOL)IsAppOpenReady:(nullable NSString *)group;

// ─── MRec ───
- (void)LoadMRec:(nullable NSString *)placement;
- (void)ShowMRec:(NSString *)placement
        playMode:(nullable NSString *)playMode
    currentLevel:(double)currentLevel
      parameters:(nullable FGParams)parameters;
- (void)ShowMRecAt:(NSString *)placement
          playMode:(nullable NSString *)playMode
      currentLevel:(double)currentLevel
         screenPos:(CGPoint)screenPos
        parameters:(nullable FGParams)parameters;
- (void)ShowMRecPreset:(NSString *)placement
              playMode:(nullable NSString *)playMode
          currentLevel:(double)currentLevel
            adPosition:(NSInteger)adPosition
            parameters:(nullable FGParams)parameters;
- (void)UpdateMRecPosition:(CGPoint)screenPos;
- (void)UpdateMRecPositionPreset:(NSInteger)adPosition;
- (void)HideMRec;
- (void)DestroyMRec;
- (BOOL)IsMRecReady;

@end

NS_ASSUME_NONNULL_END
