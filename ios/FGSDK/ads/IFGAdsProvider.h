//
//  IFGAdsProvider.h — U:Ads/Providers/Base/IFGAdsProvider.cs (4.1.0), mirror KA/ads/IFGAdsProvider.kt: hợp đồng một
//  mạng quảng cáo. Từ 4.0.0 mọi Load/Show/IsReady nhận `adUnitId` do FGAdsOrchestrator phân giải (format, group) → id;
//  provider không tự đọc config để chọn unit.
//   - `event Action` → FGSignal (trả C++ reference — hợp lệ trong ObjC++, mọi consumer là .mm).
//   - `playMode` nullable: banner auto-show của orchestrator truyền nil (quirk Q11).
//   - `HideBanner:` nullable: orchestrator ẩn cả provider không resolve được unit banner.
//   - C# overload `UpdateMRecPosition(Vector2|int)` → 2 selector; Vector2 → CGPoint.
//  Mọi hàm được gọi trên main thread (FGAds marshal). Provider bắn signal trên main thread.
//
#pragma once
#import <UIKit/UIKit.h>
#import "../event/FGSignal.h"
#import "../util/FGSDKDefines.h"

NS_ASSUME_NONNULL_BEGIN

@class FGAdsOrchestrator;

@protocol IFGAdsProvider <NSObject>

- (FGSignal &)OnInitialized;
- (FGSignal1<NSString *> &)OnInitializationFailed;
/// Banner của provider vừa load xong. Provider KHÔNG được tự hiện banner — chỉ orchestrator quyết ai chiếm slot.
- (FGSignal &)OnBannerLoaded;

- (void)Initialize:(FGAdsOrchestrator *)orchestrator;

// ─── Interstitial ───
- (void)LoadInterstitial:(NSString *)adUnitId;
- (void)ShowInterstitial:(NSString *)adUnitId
               placement:(NSString *)placement
                playMode:(nullable NSString *)playMode
            currentLevel:(double)currentLevel
              parameters:(nullable FGParams)parameters
    onInterstitialClosed:(void (^_Nullable)(void))onInterstitialClosed;
- (BOOL)IsInterstitialReady:(NSString *)adUnitId;

// ─── Rewarded ───
- (void)LoadRewarded:(NSString *)adUnitId;
/// Đúng MỘT trong `onRewarded` / `onFailed` chạy, một lần.
/// Reason: `sdk_not_ready` · `not_ready` · `user_closed` · `display_failed`.
- (void)ShowRewarded:(NSString *)adUnitId
           placement:(NSString *)placement
            playMode:(nullable NSString *)playMode
        currentLevel:(double)currentLevel
          onRewarded:(void (^_Nullable)(void))onRewarded
          parameters:(nullable FGParams)parameters
            onFailed:(void (^_Nullable)(NSString *reason))onFailed;
- (BOOL)IsRewardedReady:(NSString *)adUnitId;

// ─── Banner ───
- (void)LoadBanner:(NSString *)adUnitId;
- (void)ShowBanner:(NSString *)adUnitId
         placement:(NSString *)placement
          playMode:(nullable NSString *)playMode
      currentLevel:(double)currentLevel
        parameters:(nullable FGParams)parameters;
/// Có banner đã load và sẵn sàng hiện không.
- (BOOL)IsBannerReady:(NSString *)adUnitId;
- (void)HideBanner:(nullable NSString *)adUnitId;

// ─── App Open ───
- (void)LoadAppOpen:(NSString *)adUnitId;
- (void)ShowAppOpen:(NSString *)adUnitId
          placement:(NSString *)placement
           playMode:(nullable NSString *)playMode
       currentLevel:(double)currentLevel
         parameters:(nullable FGParams)parameters;
- (BOOL)IsAppOpenReady:(NSString *)adUnitId;

// ─── MRec ───
- (void)LoadMRec:(NSString *)adUnitId;
- (void)ShowMRec:(NSString *)adUnitId
       placement:(NSString *)placement
        playMode:(nullable NSString *)playMode
    currentLevel:(double)currentLevel
      parameters:(nullable FGParams)parameters;
- (void)ShowMRecAt:(NSString *)adUnitId
         placement:(NSString *)placement
          playMode:(nullable NSString *)playMode
      currentLevel:(double)currentLevel
         screenPos:(CGPoint)screenPos
        parameters:(nullable FGParams)parameters;
- (void)ShowMRecPreset:(NSString *)adUnitId
             placement:(NSString *)placement
              playMode:(nullable NSString *)playMode
          currentLevel:(double)currentLevel
            adPosition:(NSInteger)adPosition
            parameters:(nullable FGParams)parameters;
- (void)UpdateMRecPosition:(CGPoint)screenPos;
- (void)UpdateMRecPositionPreset:(NSInteger)adPosition;
- (void)DestroyMRec;
- (void)HideMRec;
- (BOOL)IsMRecReady:(NSString *)adUnitId;

@end

/**
 * Nguồn country geo-detect (Unity: orchestrator giữ riêng `FGMaxAdsProvider` vì chỉ nó có `CountryCode`,
 * U:Ads/Core/FGAdsOrchestrator.cs:40,79,84). Tách protocol để orchestrator không phụ thuộc lớp MAX cụ thể (như Kotlin).
 * Chỉ MAX tuân thủ.
 */
@protocol IFGCountryCodeSource <NSObject>
/// nil khi MAX chưa init xong.
@property (nonatomic, copy, readonly, nullable) NSString *CountryCode;
@end

NS_ASSUME_NONNULL_END
