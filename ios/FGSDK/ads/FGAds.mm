//
//  FGAds.mm — U:Ads/Main/FGAds.cs (4.1.0), mirror KA/ads/FGAds.kt.
//
#import "FGAds.h"
#import "FGAdsOrchestrator.h"
#import "../event/FGEvent.h"
#import "../util/FGInternalData.h"
#import "../util/FGLogHelper.h"
#import "../util/FGMainThreadDispatcher.h"

#include <functional>
#include <utility>

typedef void (^FGAdsVoidBlock)(void);
typedef void (^FGAdsReasonBlock)(NSString *reason);

// Kotlin @Volatile — ghi trên main (FGAdsController), đọc từ getter Is*Ready ở thread game: con trỏ ARC strong đơn,
// không khoá (như bản Android).
static FGAdsOrchestrator *_orchestrator = nil;
static OpenAppAction _openAppAction = OpenAppActionNONE;

/** std::function rỗng ⇒ nil block (≈ Kotlin callback null). */
static FGAdsVoidBlock FGAdsBlock(std::function<void()> fn) {
    if (!fn) return nil;
    return [^{ fn(); } copy];
}

static FGAdsReasonBlock FGAdsReason(std::function<void(NSString *)> fn) {
    if (!fn) return nil;
    return [^(NSString *reason) { fn(reason); } copy];
}

/** Kotlin `main { }` — lệnh từ thread game về main (đang ở main thì chạy ngay). */
static void FGAdsMain(dispatch_block_t action) { [FGMainThreadDispatcher enqueue:action]; }

static void FGAdsAddEvent(void) {
    FGEvent::Ads::RemoveAds = [] { [FGAds RemoveAds]; };
    FGEvent::Ads::LoadInterstitial = [](NSString *g) { [FGAds LoadInterstitial:g]; };
    FGEvent::Ads::LoadRewarded = [] { [FGAds LoadRewarded]; };
    FGEvent::Ads::LoadAppOpen = [](NSString *g) { [FGAds LoadAppOpen:g]; };
    FGEvent::Ads::LoadBanner = [] { [FGAds LoadBanner]; };
    FGEvent::Ads::ShowInterstitial = [](NSString *p, NSString *m, double l, NSString *g, FGParams params,
                                        std::function<void()> cb) {
        [FGAds ShowInterstitial:p playMode:m currentLevel:l group:g parameters:params
         OnInterstitialComplete:FGAdsBlock(std::move(cb))];
    };
    FGEvent::Ads::ShowRewarded = [](NSString *p, NSString *m, double l, std::function<void()> onRewarded,
                                    FGParams params, std::function<void(NSString *)> onFailed) {
        [FGAds ShowRewarded:p playMode:m currentLevel:l onRewarded:FGAdsBlock(std::move(onRewarded))
                 parameters:params onFailed:FGAdsReason(std::move(onFailed))];
    };
    FGEvent::Ads::IsRewardedReady = []() -> BOOL { return [FGAds IsRewardedReady]; };
    FGEvent::Ads::IsInterstitialReady = [](NSString *g) -> BOOL { return [FGAds IsInterstitialReady:g]; };
    FGEvent::Ads::IsAppOpenReady = [](NSString *g) -> BOOL { return [FGAds IsAppOpenReady:g]; };
    FGEvent::Ads::ShowBanner = [](NSString *p, NSString *m, double l, FGParams params) {
        [FGAds ShowBanner:p playMode:m currentLevel:l parameters:params];
    };
    FGEvent::Ads::HideBanner = [] { [FGAds HideBanner]; };
    FGEvent::Ads::ShowAppOpen = [](NSString *p, NSString *m, double l, NSString *g, FGParams params) {
        [FGAds ShowAppOpen:p playMode:m currentLevel:l group:g parameters:params];
    };

    FGEvent::Ads::LoadMRec = [] { [FGAds LoadMRec]; };
    FGEvent::Ads::ShowMRec = [](NSString *p, NSString *m, double l, FGParams params) {
        [FGAds ShowMRec:p playMode:m currentLevel:l parameters:params];
    };
    FGEvent::Ads::ShowMRecAt = [](NSString *p, NSString *m, double l, CGPoint pos, FGParams params) {
        [FGAds ShowMRecAt:p playMode:m currentLevel:l screenPos:pos parameters:params];
    };
    FGEvent::Ads::ShowMRecPreset = [](NSString *p, NSString *m, double l, NSInteger ap, FGParams params) {
        [FGAds ShowMRecPreset:p playMode:m currentLevel:l adPosition:ap parameters:params];
    };
    FGEvent::Ads::UpdateMRecPosition = [](CGPoint pos) { [FGAds UpdateMRecPosition:pos]; };
    FGEvent::Ads::UpdateMRecPositionPreset = [](NSInteger ap) { [FGAds UpdateMRecPositionPreset:ap]; };
    FGEvent::Ads::HideMRec = [] { [FGAds HideMRec]; };
    FGEvent::Ads::DestroyMRec = [] { [FGAds DestroyMRec]; };
    FGEvent::Ads::IsMRecReady = []() -> BOOL { return [FGAds IsMRecReady]; };

    // U:FGAds.cs:54-61 — Unity nối 8 delegate native ở MỌI nền tảng; iOS thân hàm là nhánh không-Android (xem dưới).
    FGEvent::Ads::IsNativeAdsAvailable = []() -> BOOL { return [FGAds IsNativeAdsAvailable]; };
    FGEvent::Ads::LoadNativeAd = [](NSString *g) { [FGAds LoadNativeAd:g]; };
    FGEvent::Ads::IsNativeAdReady = [](NSString *g) -> BOOL { return [FGAds IsNativeAdReady:g]; };
    FGEvent::Ads::ShowNativeInter = [](NSString *g, NSString *m, double l, NSString *p, std::function<void()> onClosed) {
        [FGAds ShowNativeInter:g playMode:m level:l placement:p onClosed:FGAdsBlock(std::move(onClosed))];
    };
    FGEvent::Ads::ShowNativeInline = [](NSString *g, NSString *m, double l, NSString *p) {
        [FGAds ShowNativeInline:g playMode:m level:l placement:p];
    };
    FGEvent::Ads::HideNativeAd = [](NSString *g) { [FGAds HideNativeAd:g]; };
    FGEvent::Ads::SetNativeExpanded = [](NSString *g, BOOL e) { [FGAds SetNativeExpanded:g expanded:e]; };
    FGEvent::Ads::IsNativeExpanded = [](NSString *g) -> BOOL { return [FGAds IsNativeExpanded:g]; };
}

static void FGAdsRemoveEvent(void) {
    FGEvent::Ads::RemoveAds = nullptr;
    FGEvent::Ads::LoadInterstitial = nullptr;
    FGEvent::Ads::LoadRewarded = nullptr;
    FGEvent::Ads::LoadAppOpen = nullptr;
    FGEvent::Ads::LoadBanner = nullptr;
    FGEvent::Ads::ShowInterstitial = nullptr;
    FGEvent::Ads::ShowRewarded = nullptr;
    FGEvent::Ads::IsRewardedReady = nullptr;
    FGEvent::Ads::IsInterstitialReady = nullptr;
    FGEvent::Ads::IsAppOpenReady = nullptr;
    FGEvent::Ads::ShowBanner = nullptr;
    FGEvent::Ads::HideBanner = nullptr;
    FGEvent::Ads::ShowAppOpen = nullptr;

    FGEvent::Ads::LoadMRec = nullptr;
    FGEvent::Ads::ShowMRec = nullptr;
    FGEvent::Ads::ShowMRecAt = nullptr;
    FGEvent::Ads::ShowMRecPreset = nullptr;
    FGEvent::Ads::UpdateMRecPosition = nullptr;
    FGEvent::Ads::UpdateMRecPositionPreset = nullptr;
    FGEvent::Ads::HideMRec = nullptr;
    FGEvent::Ads::DestroyMRec = nullptr;
    FGEvent::Ads::IsMRecReady = nullptr;

    FGEvent::Ads::IsNativeAdsAvailable = nullptr;
    FGEvent::Ads::LoadNativeAd = nullptr;
    FGEvent::Ads::IsNativeAdReady = nullptr;
    FGEvent::Ads::ShowNativeInter = nullptr;
    FGEvent::Ads::ShowNativeInline = nullptr;
    FGEvent::Ads::HideNativeAd = nullptr;
    FGEvent::Ads::SetNativeExpanded = nullptr;
    FGEvent::Ads::IsNativeExpanded = nullptr;
    // U:FGAds.cs:99-101 FGNativeAdsRouter.Shutdown() — iOS router chưa bao giờ init (`if (!_initialized) return`).
}

@implementation FGAds

+ (OpenAppAction)openAppAction { return _openAppAction; }
+ (void)setOpenAppAction:(OpenAppAction)openAppAction { _openAppAction = openAppAction; }

+ (BOOL)HasOrchestrator { return _orchestrator != nil; }

+ (void)Initialize:(FGAdsOrchestrator *)orchestrator {
    _orchestrator = orchestrator;
    FGAdsAddEvent();
    FG_LOG(@"[Ads] FGAds initialized — bus wired (orchestrator=%@).", orchestrator != nil ? @"yes" : @"none");
}

+ (void)DestroyEvent { FGAdsRemoveEvent(); }

+ (void)RemoveAds {
    if (FGInternalData.IsRemoveAds) return;
    FGInternalData.IsRemoveAds = YES;
    [self HideBanner];
    // U:FGAds.cs:113 FGNativeAdsRouter.HideAll() — iOS không có slot native nào để gỡ.
}

+ (void)ShowInterstitial:(NSString *)placement
                playMode:(NSString *)playMode
            currentLevel:(double)currentLevel
                   group:(NSString *)group
              parameters:(FGParams)parameters
  OnInterstitialComplete:(void (^)(void))OnInterstitialComplete {
    FGAdsMain(^{
        [_orchestrator ShowInterstitial:placement playMode:playMode currentLevel:currentLevel group:group
                             parameters:parameters onInterstitialComplete:OnInterstitialComplete];
    });
}

+ (void)ShowRewarded:(NSString *)placement
            playMode:(NSString *)playMode
        currentLevel:(double)currentLevel
          onRewarded:(void (^)(void))onRewarded
          parameters:(FGParams)parameters
            onFailed:(void (^)(NSString *))onFailed {
    FGAdsMain(^{
        // Orchestrator nil (chỉ native) — không im lặng: game đang chờ đúng một trong hai callback.
        FGAdsOrchestrator *o = _orchestrator;
        if (o == nil) {
            if (onFailed) onFailed(@"sdk_not_ready");
            return;
        }
        [o ShowRewarded:placement playMode:playMode currentLevel:currentLevel onRewarded:onRewarded
             parameters:parameters onFailed:onFailed];
    });
}

+ (BOOL)IsRewardedReady { return _orchestrator != nil ? [_orchestrator IsRewardedReady:nil] : NO; }

+ (BOOL)IsInterstitialReady:(NSString *)group {
    return _orchestrator != nil ? [_orchestrator IsInterstitialReady:group] : NO;
}

+ (BOOL)IsAppOpenReady:(NSString *)group {
    return _orchestrator != nil ? [_orchestrator IsAppOpenReady:group] : NO;
}

// ─── Load ───

+ (void)LoadInterstitial:(NSString *)group { FGAdsMain(^{ [_orchestrator LoadInterstitial:group]; }); }
+ (void)LoadAppOpen:(NSString *)group { FGAdsMain(^{ [_orchestrator LoadAppOpen:group]; }); }
+ (void)LoadRewarded { FGAdsMain(^{ [_orchestrator LoadReward:nil]; }); }
+ (void)LoadBanner { FGAdsMain(^{ [_orchestrator LoadBanner:nil]; }); }

+ (void)ShowBanner:(NSString *)placement
          playMode:(NSString *)playMode
      currentLevel:(double)currentLevel
        parameters:(FGParams)parameters {
    FGAdsMain(^{ [_orchestrator ShowBanner:placement playMode:playMode currentLevel:currentLevel parameters:parameters]; });
}

+ (void)HideBanner { FGAdsMain(^{ [_orchestrator HideBanner]; }); }

+ (void)ShowAppOpen:(NSString *)placement
           playMode:(NSString *)playMode
       currentLevel:(double)currentLevel
              group:(NSString *)group
         parameters:(FGParams)parameters {
    FGAdsMain(^{
        [_orchestrator ShowAppOpen:placement playMode:playMode currentLevel:currentLevel group:group parameters:parameters];
    });
}

// ─── MREC ───

+ (void)LoadMRec { FGAdsMain(^{ [_orchestrator LoadMRec:nil]; }); }

+ (void)ShowMRec:(NSString *)placement
        playMode:(NSString *)playMode
    currentLevel:(double)currentLevel
      parameters:(FGParams)parameters {
    FGAdsMain(^{ [_orchestrator ShowMRec:placement playMode:playMode currentLevel:currentLevel parameters:parameters]; });
}

+ (void)ShowMRecAt:(NSString *)placement
          playMode:(NSString *)playMode
      currentLevel:(double)currentLevel
         screenPos:(CGPoint)screenPos
        parameters:(FGParams)parameters {
    FGAdsMain(^{
        [_orchestrator ShowMRecAt:placement playMode:playMode currentLevel:currentLevel screenPos:screenPos
                       parameters:parameters];
    });
}

+ (void)ShowMRecPreset:(NSString *)placement
              playMode:(NSString *)playMode
          currentLevel:(double)currentLevel
            adPosition:(NSInteger)adPosition
            parameters:(FGParams)parameters {
    FGAdsMain(^{
        [_orchestrator ShowMRecPreset:placement playMode:playMode currentLevel:currentLevel adPosition:adPosition
                           parameters:parameters];
    });
}

+ (void)UpdateMRecPosition:(CGPoint)screenPos { FGAdsMain(^{ [_orchestrator UpdateMRecPosition:screenPos]; }); }
+ (void)UpdateMRecPositionPreset:(NSInteger)adPosition {
    FGAdsMain(^{ [_orchestrator UpdateMRecPositionPreset:adPosition]; });
}
+ (void)HideMRec { FGAdsMain(^{ [_orchestrator HideMRec]; }); }
+ (void)DestroyMRec { FGAdsMain(^{ [_orchestrator DestroyMRec]; }); }
+ (BOOL)IsMRecReady { return _orchestrator != nil ? [_orchestrator IsMRecReady] : NO; }

// ─── Native advance — nhánh KHÔNG-Android của U:Ads/Native/FGNativeAdsRouter.cs ───
// Router iOS: Initialize → (native không có trong providers.ios vì validator Block, U:Config/FGConfigValidator.cs:160)
// → return trước IndexEntries ⇒ `_initialized = false`, `_slots` rỗng ⇒ TryGet luôn false. Kết quả từng hàm:

/// U:…FGNativeAdsRouter.cs:157 `IsAvailable => _initialized`.
+ (BOOL)IsNativeAdsAvailable { return NO; }

/// U:…:511-522 — IsRemoveAds → return; TryGet false → return. Không log.
+ (void)LoadNativeAd:(NSString *)group {}

/// U:…:537-545 — TryGet false.
+ (BOOL)IsNativeAdReady:(NSString *)group { return NO; }

/// U:…:554-571 — onClosed LUÔN chạy; không RemoveAds thì có Warning verbatim trước.
+ (void)ShowNativeInter:(NSString *)group
               playMode:(NSString *)playMode
                  level:(double)level
              placement:(NSString *)placement
               onClosed:(void (^)(void))onClosed {
    if (FGInternalData.IsRemoveAds) {
        if (onClosed) onClosed();
        return;
    }
    FG_WARN(@"[Native] '%@' không phải native full màn — bỏ qua.", group ?: @"");
    if (onClosed) onClosed();
}

/// U:…:625-633 — RemoveAds → return; còn lại Warning verbatim.
+ (void)ShowNativeInline:(NSString *)group
                playMode:(NSString *)playMode
                   level:(double)level
               placement:(NSString *)placement {
    if (FGInternalData.IsRemoveAds) return;
    FG_WARN(@"[Native] '%@' không phải native inline — bỏ qua.", group ?: @"");
}

/// U:…:697-703 — TryGet false → return.
+ (void)HideNativeAd:(NSString *)group {}

/// U:…:735-747 — TryGet false → return (không log).
+ (void)SetNativeExpanded:(NSString *)group expanded:(BOOL)expanded {}

/// U:…:754 — TryGet false.
+ (BOOL)IsNativeExpanded:(NSString *)group { return NO; }

@end
