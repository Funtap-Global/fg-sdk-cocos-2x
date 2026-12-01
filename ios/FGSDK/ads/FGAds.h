//
//  FGAds.h — U:Ads/Main/FGAds.cs (4.1.0), mirror KA/ads/FGAds.kt: facade nối FGEvent::Ads::* → orchestrator
//  (C# singleton → class methods). `orchestrator == nil` là hợp lệ (config chỉ có native — ở iOS không xảy ra vì
//  validator chặn native ở providers.ios): bus vẫn được nối để API native chạy được.
//
//  Khác nền tảng: Unity chạy mọi thứ trên main thread; game Cocos gọi từ GL thread → lệnh (Load/Show/Hide/…) đưa về
//  main bằng `FGMainThreadDispatcher enqueue:` (đang ở main thì chạy ngay) để state orchestrator (banner slot…) chỉ bị
//  chạm từ một thread. Getter (Is*Ready) trả đồng bộ. Callback game (onComplete/onRewarded/onFailed) chạy trên main.
//
#pragma once
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "OpenAppAction.h"
#import "../util/FGSDKDefines.h"

NS_ASSUME_NONNULL_BEGIN

@class FGAdsOrchestrator;

@interface FGAds : NSObject

/// U:FGSDK.cs:25 `FGSDK.openAppAction` — nguồn chân lý ở đây; FGSDKIOS.openAppAction & provider đọc/ghi qua đây.
@property (class, nonatomic) OpenAppAction openAppAction;

/**
 * Extension port (không có ở Unity) cho bridge QD3b: config chỉ-native thì bus ĐÃ nối nhưng không có waterfall →
 * ShowInterstitial/ShowAppOpen không gọi callback. Bridge kiểm cờ này cùng "bus rỗng".
 */
@property (class, nonatomic, readonly) BOOL HasOrchestrator;

/// FGAdsController gọi sau khi dựng (và Initialize) orchestrator; nil = native-only.
+ (void)Initialize:(nullable FGAdsOrchestrator *)orchestrator;
+ (void)DestroyEvent;

/// U:FGAds.cs:104-114 — idempotent: đã remove → return; set cờ + HideBanner (+ gỡ native đang hiện — iOS không có).
+ (void)RemoveAds;

+ (void)ShowInterstitial:(NSString *)placement
                playMode:(nullable NSString *)playMode
            currentLevel:(double)currentLevel
                   group:(nullable NSString *)group
              parameters:(nullable FGParams)parameters
  OnInterstitialComplete:(void (^_Nullable)(void))OnInterstitialComplete;

/// Orchestrator nil → `onFailed("sdk_not_ready")` (U:FGAds.cs:124-136).
+ (void)ShowRewarded:(NSString *)placement
            playMode:(nullable NSString *)playMode
        currentLevel:(double)currentLevel
          onRewarded:(void (^_Nullable)(void))onRewarded
          parameters:(nullable FGParams)parameters
            onFailed:(void (^_Nullable)(NSString *reason))onFailed;

+ (BOOL)IsRewardedReady;
+ (BOOL)IsInterstitialReady:(nullable NSString *)group;
+ (BOOL)IsAppOpenReady:(nullable NSString *)group;

// ─── Load ───
+ (void)LoadInterstitial:(nullable NSString *)group;
+ (void)LoadAppOpen:(nullable NSString *)group;
+ (void)LoadRewarded;
+ (void)LoadBanner;

+ (void)ShowBanner:(NSString *)placement
          playMode:(nullable NSString *)playMode
      currentLevel:(double)currentLevel
        parameters:(nullable FGParams)parameters;
+ (void)HideBanner;
+ (void)ShowAppOpen:(NSString *)placement
           playMode:(nullable NSString *)playMode
       currentLevel:(double)currentLevel
              group:(nullable NSString *)group
         parameters:(nullable FGParams)parameters;

// ─── MREC ───
+ (void)LoadMRec;
+ (void)ShowMRec:(NSString *)placement
        playMode:(nullable NSString *)playMode
    currentLevel:(double)currentLevel
      parameters:(nullable FGParams)parameters;
+ (void)ShowMRecAt:(NSString *)placement
          playMode:(nullable NSString *)playMode
      currentLevel:(double)currentLevel
         screenPos:(CGPoint)screenPos
        parameters:(nullable FGParams)parameters;
+ (void)ShowMRecPreset:(NSString *)placement
              playMode:(nullable NSString *)playMode
          currentLevel:(double)currentLevel
            adPosition:(NSInteger)adPosition
            parameters:(nullable FGParams)parameters;
+ (void)UpdateMRecPosition:(CGPoint)screenPos;
+ (void)UpdateMRecPositionPreset:(NSInteger)adPosition;
+ (void)HideMRec;
+ (void)DestroyMRec;
+ (BOOL)IsMRecReady;

// ─── Native advance (U:FGAds.cs:241-266 → FGNativeAdsRouter) ───
// iOS = nhánh KHÔNG-Android của Unity: FGNativeJni.IsSupported = false và validator Block "native" trong providers.ios
// ⇒ router không bao giờ init, không có slot nào. Thân hàm bên dưới tái hiện đúng kết quả đó (xem FGAds.mm).
+ (BOOL)IsNativeAdsAvailable;                     // NO
+ (void)LoadNativeAd:(nullable NSString *)group;   // no-op
+ (BOOL)IsNativeAdReady:(nullable NSString *)group; // NO
/// onClosed LUÔN chạy (ngay, đồng bộ).
+ (void)ShowNativeInter:(nullable NSString *)group
               playMode:(nullable NSString *)playMode
                  level:(double)level
              placement:(nullable NSString *)placement
               onClosed:(void (^_Nullable)(void))onClosed;
+ (void)ShowNativeInline:(nullable NSString *)group
                playMode:(nullable NSString *)playMode
                   level:(double)level
               placement:(nullable NSString *)placement;          // no-op (+ log như Unity)
+ (void)HideNativeAd:(nullable NSString *)group;                  // no-op
+ (void)SetNativeExpanded:(nullable NSString *)group expanded:(BOOL)expanded; // no-op
+ (BOOL)IsNativeExpanded:(nullable NSString *)group;              // NO

@end

NS_ASSUME_NONNULL_END
