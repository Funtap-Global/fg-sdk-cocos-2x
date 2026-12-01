//
//  FGAdmobAdsProvider.mm — port từng dòng U:Ads/Providers/Admob/FGAdmobAdsProvider.cs 4.1.0 (viết tắt `U:`), mirror
//  KA/ads/admob/FGAdmobAdsProvider.kt. Xem header.
//
#import "FGAdmobAdsProvider.h"
#import "FGAdmobProviderOptions.h"
#import "FGAdmobError.h"
#import "FGAdmobTracking.h"
#import "FGAdmobFullscreenAd.h"
#import "FGAdmobBannerView.h"
#import "../FGAdsOrchestrator.h"
#import "../OpenAppAction.h"
#import "../../FGSDKIOS.h"
#import "../../event/FGEvent.h"
#import "../../event/FGPublicEvent.h"
#import "../../event/FGAdsInfo.h"
#import "../../init/FGInitStateMachine.h"
#import "../../util/FGConstValue.h"
#import "../../util/FGCSharpFormat.h"
#import "../../util/FGInternalData.h"
#import "../../util/FGLogHelper.h"
#import "../../util/FGMainThreadDispatcher.h"
#import "../../util/FGSDKDefines.h" // FGSDK_HAS_ADMOB (subspec AdMob)
#import "../../util/FGUtils.h"
#import <QuartzCore/QuartzCore.h> // CACurrentMediaTime (monotonic) ⇔ hiệu DateTime.UtcNow
#include <atomic>
#include <cmath>

#if FGSDK_HAS_ADMOB

// ─── Helpers ─────────────────────────────────────────────────────────────────

/// Chuỗi nội suy C#: null → "".
static NSString *FGAdmobS(id _Nullable v) {
    if (v == nil || v == (id)NSNull.null) return @"";
    return [v isKindOfClass:NSString.class] ? (NSString *)v : [v description];
}

/// `{error?.GetCode()}` — error null → "".
static NSString *FGAdmobCode(FGAdmobAdError *_Nullable error) {
    return error != nil ? [NSString stringWithFormat:@"%ld", (long)error.Code] : @"";
}

/// `(DateTime.UtcNow - start).TotalSeconds`.
static double FGAdmobSecs(double start) { return CACurrentMediaTime() - start; }

/// U:143-145 `Mathf.Min(base * (float)Math.Pow(2, n), max)` — giây (float).
static float FGAdmobRetryDelaySeconds(NSInteger baseSeconds, NSInteger maxSeconds, NSInteger retryCount) {
    return std::fmin((float)baseSeconds * (float)std::pow(2.0, (double)retryCount), (float)maxSeconds);
}

static int64_t FGAdmobDelayMillis(float delaySeconds) { return (int64_t)(delaySeconds * 1000.0f); }

/// C# `Func<string,bool>` mặc định `_ => true`.
static BOOL FGAdmobPred(FGAdmobAutoReloadPredicate _Nullable pred, NSString *adUnitId) {
    return pred == nil ? YES : pred(adUnitId);
}

/// Tên enum C# `OpenAppAction.ToString()`.
static NSString *FGAdmobActionName(OpenAppAction a) {
    switch (a) {
        case OpenAppActionATT:    return @"ATT";
        case OpenAppActionAds:    return @"Ads";
        case OpenAppActionReview: return @"Review";
        case OpenAppActionAO:     return @"AO";
        default:                  return @"NONE";
    }
}

/**
 * `slot.Params = parameters ?? new Dictionary(); Params["play_mode"] = playMode; Params["level"] = currentLevel`.
 * LỆCH nhỏ: C# ghi thẳng vào dict của game; NSDictionary bất biến nên chép sang dict mới (nội dung gửi đi y hệt).
 */
static NSMutableDictionary<NSString *, id> *FGAdmobTrackingParams(FGParams _Nullable parameters, NSString *_Nullable playMode,
                                                                 double currentLevel) {
    NSMutableDictionary<NSString *, id> *p =
        parameters != nil ? [parameters mutableCopy] : [NSMutableDictionary dictionary];
    p[@"play_mode"] = playMode ?: (id)NSNull.null;
    p[@"level"] = @(currentLevel);
    return p;
}

/// U:1220-1223 — `new FGAdsInfo(id, format, "google_admob", null, location, null, revenue, null, 0, null)`.
static FGAdsInfo *FGAdmobToFGAdsInfo(NSString *_Nullable adUnitId, NSString *adFormat, NSString *_Nullable location,
                                     double revenue) {
    return [[FGAdsInfo alloc] initWithAdID:adUnitId
                                  AdFormat:adFormat
                               NetworkName:FGAdmobTracking.Network
                          NetworkPlacement:nil
                                 Placement:location
                        CreativeIdentifier:nil
                                   Revenue:revenue
                          RevenuePrecision:nil
                             LatencyMillis:0
                                   DspName:nil];
}

// ─── Slot (U:54-81) ──────────────────────────────────────────────────────────

/** Toàn bộ trạng thái của MỘT ad unit full màn (trước 4.0.0 là biến của cả class — chỗ hai vị trí đè nhau). */
@interface FGAdmobFullscreenSlot : NSObject
@property (nonatomic, copy) NSString *AdUnitId;
@property (nonatomic, copy) NSString *Format;
@property (nonatomic, assign) NSInteger RetryCount;
@property (nonatomic, assign) NSInteger RequestCount;
@property (nonatomic, copy, nullable) NSString *LastLoadReason;
@property (nonatomic, assign) BOOL IsLoading;
@property (nonatomic, assign) double LoadStart;
@property (nonatomic, assign) double ShowStart;
@property (nonatomic, copy, nullable) NSString *LastPlacement;
@property (nonatomic, strong, nullable) NSMutableDictionary<NSString *, id> *Params;
@property (nonatomic, copy, nullable) void (^OnClosed)(void);
@property (nonatomic, copy, nullable) void (^OnRewarded)(void);
/// Đi cặp với OnRewarded: đúng một trong hai chạy, một lần.
@property (nonatomic, copy, nullable) void (^OnRewardFailed)(NSString *reason);
/// C# giữ 3 field Inter/Rewarded/AppOpen; mỗi bảng chỉ dùng đúng một nên gộp (như Kotlin).
@property (nonatomic, strong, nullable) FGAdmobFullscreenAd *Ad;
@end

@implementation FGAdmobFullscreenSlot
- (instancetype)init {
    if ((self = [super init])) {
        _LastPlacement = @"first";
    }
    return self;
}
@end

// ─── Provider ────────────────────────────────────────────────────────────────

@interface FGAdmobAdsProvider ()
- (void)OnSdkInitialized;
- (void)RegisterInterstitialEvents:(FGAdmobFullscreenSlot *)slot;
- (void)RegisterRewardedEvents:(FGAdmobFullscreenSlot *)slot;
- (void)RegisterAppOpenEvents:(FGAdmobFullscreenSlot *)slot;
- (void)ShowAppOpenNow:(NSString *)adUnitId placement:(NSString *)placement playMode:(nullable NSString *)playMode
          currentLevel:(double)currentLevel parameters:(nullable FGParams)parameters;
- (BOOL)PrepareShowMRec:(NSString *)adUnitId placement:(NSString *)placement playMode:(nullable NSString *)playMode
           currentLevel:(double)currentLevel parameters:(nullable FGParams)parameters;
- (void)OnBannerAdLoaded;
- (void)OnBannerAdLoadFailed:(nullable FGAdmobAdError *)error;
- (void)OnBannerAdClicked;
- (void)OnBannerAdRevenuePaid:(FGAdmobAdValue *)adValue;
- (void)OnMRecAdLoaded;
- (void)OnMRecAdLoadFailed:(nullable FGAdmobAdError *)error;
- (void)OnMRecAdClicked;
- (void)OnMRecAdRevenuePaid:(FGAdmobAdValue *)adValue;
@end

@implementation FGAdmobAdsProvider {
    FGSignal _onInitialized;
    FGSignal1<NSString *> _onInitializationFailed;
    FGSignal _onBannerLoaded;

    FGAdmobProviderOptions *_options;

    std::atomic<bool> _isInitialized;
    BOOL _isInit;
    __weak FGAdsOrchestrator *_orchestrator; // giữ như C# (không dùng lại sau Initialize)

    BOOL _showAOAfterAds;

    // Quirk Unity 4.1.0 (giữ 100%, Q9): dùng chung cả provider — ad_request nền mang play_mode/level của lần show gần
    // nhất (kể cả format khác); trước lần show đầu: play_mode null, level 0.
    NSString *_lastPlayMode;
    double _lastLevel;

    NSMutableDictionary<NSString *, FGAdmobFullscreenSlot *> *_inters;
    NSMutableDictionary<NSString *, FGAdmobFullscreenSlot *> *_rewards;
    NSMutableDictionary<NSString *, FGAdmobFullscreenSlot *> *_appOpens;

    // Banner / MRec — một view mỗi loại, kèm id đang gắn với view đó.
    NSString *_bannerUnitId;
    NSString *_mrecUnitId;
    BOOL _isBannerShowing;
    std::atomic<bool> _isBannerLoaded;
    std::atomic<bool> _mrecAdLoaded;
    NSInteger _bannerRetryCount;
    NSInteger _mrecRetryCount;
    double _bannerLoadStart;
    double _mrecLoadStart;
    NSString *_bannerLastLoadReason;
    NSString *_mrecLastLoadReason;
    NSString *_lastBannerPlacement;
    NSString *_lastMRecPlacement;
    NSMutableDictionary<NSString *, id> *_bannerParams;
    NSMutableDictionary<NSString *, id> *_mrecParams;

    FGAdmobBannerView *_bannerView;
    FGAdmobBannerView *_mrecView;
}

- (instancetype)initWithOptions:(FGAdmobProviderOptions *)options {
    if ((self = [super init])) {
        _options = options ?: [FGAdmobProviderOptions new];
        _isInitialized = false;
        _isBannerLoaded = false;
        _mrecAdLoaded = false;
        _lastPlayMode = nil;
        _lastLevel = 0.0;
        _inters = [NSMutableDictionary dictionary];
        _rewards = [NSMutableDictionary dictionary];
        _appOpens = [NSMutableDictionary dictionary];
        _lastBannerPlacement = @"first";
        _lastMRecPlacement = @"first";
    }
    return self;
}

- (FGSignal &)OnInitialized { return _onInitialized; }
- (FGSignal1<NSString *> &)OnInitializationFailed { return _onInitializationFailed; }
- (FGSignal &)OnBannerLoaded { return _onBannerLoaded; }

// ─── Slot helpers (U:116-127) ──────────────────────────────────────────────

- (nullable FGAdmobFullscreenSlot *)GetSlot:(NSMutableDictionary<NSString *, FGAdmobFullscreenSlot *> *)table
                                   adUnitId:(NSString *)adUnitId
                                     format:(NSString *)format {
    if (adUnitId.length == 0) return nil;
    FGAdmobFullscreenSlot *slot = table[adUnitId];
    if (slot == nil) {
        slot = [FGAdmobFullscreenSlot new];
        slot.AdUnitId = adUnitId;
        slot.Format = format;
        table[adUnitId] = slot;
    }
    return slot;
}

// ─── Retry (U:134-173) ─────────────────────────────────────────────────────

/** Backoff luỹ thừa, kẹp trần ở `RetryMaxSeconds`. Đếm theo SLOT chứ không theo format. */
- (void)RetryLoad:(FGAdmobFullscreenSlot *)slot loadAction:(dispatch_block_t)loadAction {
    if (slot.RetryCount >= _options.RetryMaxAttempts) {
        FG_WARN(@"[Ads Admob][%@] Hết %ld lần retry cho unit %@ — dừng.", slot.Format, (long)_options.RetryMaxAttempts,
                slot.AdUnitId);
        return;
    }

    float delay = FGAdmobRetryDelaySeconds(_options.RetryBaseSeconds, _options.RetryMaxSeconds, slot.RetryCount);

    slot.RetryCount++;
    FG_LOG(@"[Ads Admob][%@] Retry #%ld cho %@ sau %@s...", slot.Format, (long)slot.RetryCount, slot.AdUnitId,
           [FGCSharpFormat FormatG:delay precision:7]);
    [FGMainThreadDispatcher postDelayed:FGAdmobDelayMillis(delay) action:loadAction];
}

- (void)RetryView:(NSInteger *)retryCount loadAction:(dispatch_block_t)loadAction format:(NSString *)format {
    if (*retryCount >= _options.RetryMaxAttempts) {
        FG_WARN(@"[Ads Admob][%@] Hết %ld lần retry — dừng.", format, (long)_options.RetryMaxAttempts);
        return;
    }

    float delay = FGAdmobRetryDelaySeconds(_options.RetryBaseSeconds, _options.RetryMaxSeconds, *retryCount);

    (*retryCount)++;
    FG_LOG(@"[Ads Admob][%@] Retry sau %@s...", format, [FGCSharpFormat FormatG:delay precision:7]);
    [FGMainThreadDispatcher postDelayed:FGAdmobDelayMillis(delay) action:loadAction];
}

// ─── Tracking (U:188-288) ──────────────────────────────────────────────────

- (void)LogAdRequest:(nullable NSString *)adUnitId adFormat:(NSString *)adFormat location:(nullable NSString *)location
             success:(BOOL)success reason:(nullable NSString *)reason value:(double)value
        requestCount:(NSInteger)requestCount {
    [FGAdmobTracking LogFirebase:FGConstValue.AdRequest
                          params:[FGAdmobTracking AdRequestParams:_lastPlayMode level:_lastLevel adUnitId:adUnitId
                                                         adFormat:adFormat location:location success:success
                                                           reason:reason value:value requestCount:requestCount]];
}

- (void)LogAdDisplay:(nullable NSString *)adUnitId adFormat:(NSString *)adFormat location:(nullable NSString *)location
             success:(BOOL)success reason:(nullable NSString *)reason value:(double)value {
    [FGAdmobTracking LogFirebase:FGConstValue.AdDisplay
                          params:[FGAdmobTracking AdDisplayParams:_lastPlayMode level:_lastLevel adUnitId:adUnitId
                                                         adFormat:adFormat location:location success:success
                                                           reason:reason value:value]];
}

- (void)LogAdCompleted:(nullable NSString *)adUnitId adFormat:(NSString *)adFormat location:(nullable NSString *)location
               success:(BOOL)success value:(double)value {
    [FGAdmobTracking LogFirebase:FGConstValue.AdCompleted
                          params:[FGAdmobTracking AdCompletedParams:_lastPlayMode level:_lastLevel adUnitId:adUnitId
                                                           adFormat:adFormat location:location success:success
                                                              value:value]];
}

/** U:246-288 — thứ tự y Unity: ad_impression → AF sendEvent → AF logAdRevenue → ad_revenue_sdk. */
- (void)LogRevenue:(nullable NSString *)adUnitId adFormat:(NSString *)adFormat adValue:(FGAdmobAdValue *)adValue
       extraParams:(nullable NSDictionary<NSString *, id> *)extraParams location:(nullable NSString *)location
       afEventName:(nullable NSString *)afEventName afAdType:(NSString *)afAdType {
    double revenue = [FGAdmobTracking Revenue:adValue.ValueMicros];

    FG_LOG(@"[Ads Admob][%@] Revenue Paid | adUnit:%@ | revenue:%.10f", adFormat, FGAdmobS(adUnitId), revenue);

    NSMutableDictionary<NSString *, id> *param =
        [FGAdmobTracking ImpressionParams:adUnitId adFormat:adFormat revenue:revenue currency:adValue.CurrencyCode];

    [FGAdmobTracking LogFirebase:FGConstValue.AdImpression params:param];

#if APPSFLYER_SDK_ENABLE
    if (afEventName.length > 0) [FGAdmobTracking SendAppsFlyer:afEventName];

    [FGAdmobTracking LogAdRevenue:adUnitId afAdType:afAdType currency:adValue.CurrencyCode revenue:revenue];
    FG_TLOG(@"[Appsflyer] logAdRevenue called for %@ | adUnit:%@ | revenue:%@", adFormat, FGAdmobS(adUnitId),
            [FGCSharpFormat FormatDouble:revenue]);
#endif

    // Quirk Unity 4.1.0 (giữ 100%): ghi tiếp vào CHÍNH dict đã gửi ad_impression (U:282-285). iOS FGTrackingEvent chép
    // params lúc nhận nên ad_impression đang buffer không bị "nhiễm" như Unity/Android (xem notes iAG4 §5).
    param[@"location"] = location ?: (id)NSNull.null;
    if (extraParams != nil) [param addEntriesFromDictionary:extraParams];

    [FGAdmobTracking LogFirebase:FGConstValue.AdRevenue params:param];
}

// ─── Initialize (U:293-327) ────────────────────────────────────────────────

- (void)Initialize:(FGAdsOrchestrator *)orchestrator {
    if (_isInit) return;
    _isInit = YES;

    [FGLogHelper Log:@"[Ads Admob] Initializing..."];
    _orchestrator = orchestrator;

    __weak FGAdmobAdsProvider *weakSelf = self;
    // MobileAds.Initialize callback → dispatch về main.
    [FGAdmobMobileAds Initialize:^{
        [FGMainThreadDispatcher enqueue:^{ [weakSelf OnSdkInitialized]; }];
    } onFailed:^(NSString *msg) {
        // Khác nền tảng: Unity chỉ fail khi không cài AdMob ("AdMob SDK not installed."); iOS GMA ném khi thiếu app id.
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            if (s == nil) return;
            FG_ERR(@"[Ads Admob] Initialize failed: %@", msg);
            s->_onInitializationFailed.invoke(msg);
        }];
    }];
}

- (void)OnSdkInitialized {
    _isInitialized = true;
    [FGLogHelper Log:@"[Ads Admob] SDK Initialized."];

    // Quirk Unity 4.1.0 (giữ 100%, Q7): chỉ đọc một lần lúc init — RC chưa fetch xong thì false cả phiên.
    if ([FGSDKIOS IsRemoteConfigReady]) {
        _showAOAfterAds = [FGSDKIOS GetRemoteConfigBool:@"showAOAfterAds" defaultValue:NO];
    }

    // Backfill không set cờ Ads (provider chính chưa xong mà SDK đã báo ready) nhưng vẫn bắn OnInitialized.
    // Quirk Unity 4.1.0 (giữ 100%, Q17): AdMob đứng đầu vẫn bắn ApplovinInitComplete.
    if (!_options.IsBackfill) {
        FGEvent::InitEvent::ApplovinInitComplete.invoke();
        [FGInitStateMachine SetReady:FGInitStateAds];
    }

    _onInitialized.invoke();
}

// ─── Interstitial (U:332-501) ──────────────────────────────────────────────

- (void)LoadInterstitial:(NSString *)adUnitId {
    if (FGInternalData.IsRemoveAds) return;
    if (!_isInitialized || adUnitId.length == 0) return;
    if ([self IsInterstitialReady:adUnitId]) return;

    FGAdmobFullscreenSlot *slot = [self GetSlot:_inters adUnitId:adUnitId format:FGConstValue.Interstitial];
    if (slot == nil || slot.IsLoading) return;

    slot.IsLoading = YES;
    slot.LoadStart = CACurrentMediaTime();
    slot.RequestCount++;

    FG_LOG(@"[AdMob] Loading Interstitial | unit:%@...", adUnitId);
    FGPublicEvent::Interstitial.Request.invoke(adUnitId);

    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGAdmobFullscreenAd LoadInterstitial:adUnitId callback:^(FGAdmobFullscreenAd *ad, FGAdmobAdError *error) {
        double loadSecs = FGAdmobSecs(slot.LoadStart);
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            if (s == nil) return;
            slot.IsLoading = NO;

            if (error != nil || ad == nil) {
                slot.LastLoadReason = [FGAdmobError mapToReason:(error != nil ? error.Code : -1)];
                FG_ERR(@"[Ads Admob][Interstitial] Load Failed | unit:%@ | code:%@ | msg:%@", adUnitId,
                       FGAdmobCode(error), FGAdmobS(error.Message));
                [s LogAdRequest:adUnitId adFormat:FGConstValue.Interstitial location:slot.LastPlacement success:NO
                         reason:slot.LastLoadReason value:loadSecs requestCount:slot.RequestCount];
                FGEvent::InitEvent::OnInterInitComplete.invoke(NO);
                FGPublicEvent::Interstitial.FailedToLoad.invoke(nil);
                [s RetryLoad:slot loadAction:^{ [weakSelf LoadInterstitial:adUnitId]; }];
                return;
            }

            [slot.Ad Destroy];
            slot.Ad = ad;
            slot.RetryCount = 0;
            slot.LastLoadReason = nil;
            [s RegisterInterstitialEvents:slot];

            FG_LOG(@"[Ads Admob][Interstitial] Loaded | unit:%@", adUnitId);
            [s LogAdRequest:adUnitId adFormat:FGConstValue.Interstitial location:slot.LastPlacement success:YES
                     reason:@"success" value:loadSecs requestCount:slot.RequestCount];
            FGEvent::InitEvent::OnInterInitComplete.invoke(YES);
            FGPublicEvent::Interstitial.Loaded.invoke(
                FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Interstitial, slot.LastPlacement, 0));
        }];
    }];
}

- (void)RegisterInterstitialEvents:(FGAdmobFullscreenSlot *)slot {
    FGAdmobFullscreenAd *ad = slot.Ad;
    if (ad == nil) return;
    NSString *adUnitId = slot.AdUnitId;
    // Event của ad nằm trong slot.Ad → bắt weak slot/provider để không vòng tham chiếu.
    __weak FGAdmobAdsProvider *weakSelf = self;
    __weak FGAdmobFullscreenSlot *weakSlot = slot;

    ad.OnAdPaid = ^(FGAdmobAdValue *adValue) {
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            [FGSDKIOS RecordFirstInterEcpm:[FGAdmobTracking Revenue:adValue.ValueMicros]];
            [s LogRevenue:adUnitId adFormat:FGConstValue.Interstitial adValue:adValue extraParams:sl.Params
                 location:sl.LastPlacement afEventName:@"af_inters_displayed" afAdType:FGConstValue.Interstitial];
        }];
    };

    ad.OnAdImpressionRecorded = ^{
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            double displaySecs = FGAdmobSecs(sl.ShowStart);
            FG_LOG(@"[Ads Admob][Interstitial] Displayed | unit:%@", adUnitId);
            [s LogAdDisplay:adUnitId adFormat:FGConstValue.Interstitial location:sl.LastPlacement success:YES
                     reason:@"success" value:displaySecs];
            FGPublicEvent::Interstitial.Shown.invoke(
                FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Interstitial, sl.LastPlacement, 0));
        }];
    };

    // QD5a: click chỉ đi FGPublicEvent (không `ad_click` Firebase).
    ad.OnAdClicked = ^{
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (weakSelf == nil || sl == nil) return;
            FG_LOG(@"[Ads Admob][Interstitial] Clicked | unit:%@", adUnitId);
            FGPublicEvent::Interstitial.Clicked.invoke(
                FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Interstitial, sl.LastPlacement, 0));
        }];
    };

    ad.OnAdFullScreenContentClosed = ^{
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            double completedSecs = FGAdmobSecs(sl.ShowStart);
            FG_LOG(@"[Ads Admob][Interstitial] Hidden | unit:%@", adUnitId);
            [s LogAdCompleted:adUnitId adFormat:FGConstValue.Interstitial location:sl.LastPlacement success:YES
                        value:completedSecs];
            FGEvent::Ads::ResetAOAction.invoke();
            FGPublicEvent::Interstitial.Closed.invoke(
                FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Interstitial, sl.LastPlacement, 0));

            void (^cb)(void) = sl.OnClosed;
            sl.OnClosed = nil;
            sl.Params = nil;
            if (cb) cb();

            if (FGAdmobPred(s->_options.AutoReloadInterstitial, adUnitId)) [s LoadInterstitial:adUnitId];
        }];
    };

    ad.OnAdFullScreenContentFailed = ^(FGAdmobAdError *adError) {
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            double displaySecs = FGAdmobSecs(sl.ShowStart);
            FG_ERR(@"[Ads Admob][Interstitial] Display Failed | unit:%@ | %@", adUnitId, FGAdmobS(adError.Message));
            [s LogAdDisplay:adUnitId adFormat:FGConstValue.Interstitial location:sl.LastPlacement success:NO
                     reason:[FGAdmobError mapToReason:(adError != nil ? adError.Code : -1)] value:displaySecs];

            // Nhánh fail PHẢI nhả cờ như nhánh Closed: ShowInterstitial đã đặt openAppAction = Ads; không có Closed nào
            // tới nữa, bỏ qua thì cờ kẹt Ads tới hết phiên và mọi AppOpen sau đó bị bỏ.
            FGEvent::Ads::ResetAOAction.invoke();

            FGPublicEvent::Interstitial.FailedToShow.invoke(
                FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Interstitial, sl.LastPlacement, 0));

            void (^cb)(void) = sl.OnClosed;
            sl.OnClosed = nil;
            sl.Params = nil;
            if (cb) cb();

            if (FGAdmobPred(s->_options.AutoReloadInterstitial, adUnitId)) [s LoadInterstitial:adUnitId];
        }];
    };
}

- (void)ShowInterstitial:(NSString *)adUnitId
               placement:(NSString *)placement
                playMode:(NSString *)playMode
            currentLevel:(double)currentLevel
              parameters:(FGParams)parameters
    onInterstitialClosed:(void (^)(void))onInterstitialClosed {
    _lastPlayMode = playMode;
    _lastLevel = currentLevel;

    if (FGInternalData.IsRemoveAds || !_isInitialized) {
        if (onInterstitialClosed) onInterstitialClosed();
        return;
    }

    // Quirk Unity 4.1.0 (giữ 100%, Q10): chưa ready thì KHÔNG kích load — chỉ bắn ad_display giả.
    if (![self IsInterstitialReady:adUnitId]) {
        NSString *reason = _inters[adUnitId ?: @""].LastLoadReason;
        [self LogAdDisplay:adUnitId adFormat:FGConstValue.Interstitial location:placement success:NO
                    reason:(reason ?: @"not_ready") value:0.0];
        if (onInterstitialClosed) onInterstitialClosed();
        return;
    }

    FGAdmobFullscreenSlot *slot = _inters[adUnitId];
    FGSDKIOS.openAppAction = OpenAppActionAds;
    slot.ShowStart = CACurrentMediaTime();
    slot.OnClosed = onInterstitialClosed;
    slot.LastPlacement = placement;
    slot.Params = FGAdmobTrackingParams(parameters, playMode, currentLevel);
    [slot.Ad Show];
}

- (BOOL)IsInterstitialReady:(NSString *)adUnitId {
    if (FGInternalData.IsRemoveAds || !_isInitialized) return NO;
    if (adUnitId.length == 0) return NO;
    FGAdmobFullscreenSlot *slot = _inters[adUnitId];
    return slot != nil && slot.Ad != nil && [slot.Ad CanShowAd];
}

// ─── Rewarded (U:505-689) — Load/IsReady không guard RemoveAds (y Unity) ───

- (void)LoadRewarded:(NSString *)adUnitId {
    if (!_isInitialized || adUnitId.length == 0) return;
    if ([self IsRewardedReady:adUnitId]) return;

    FGAdmobFullscreenSlot *slot = [self GetSlot:_rewards adUnitId:adUnitId format:FGConstValue.Reward];
    if (slot == nil || slot.IsLoading) return;

    slot.IsLoading = YES;
    slot.LoadStart = CACurrentMediaTime();
    slot.RequestCount++;

    FG_LOG(@"[AdMob] Loading Rewarded | unit:%@...", adUnitId);
    FGPublicEvent::Rewarded.Request.invoke(adUnitId);

    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGAdmobFullscreenAd LoadRewarded:adUnitId callback:^(FGAdmobFullscreenAd *ad, FGAdmobAdError *error) {
        double loadSecs = FGAdmobSecs(slot.LoadStart);
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            if (s == nil) return;
            slot.IsLoading = NO;

            if (error != nil || ad == nil) {
                slot.LastLoadReason = [FGAdmobError mapToReason:(error != nil ? error.Code : -1)];
                FG_ERR(@"[Ads Admob][Rewarded] Load Failed | unit:%@ | code:%@ | msg:%@", adUnitId,
                       FGAdmobCode(error), FGAdmobS(error.Message));
                [s LogAdRequest:adUnitId adFormat:FGConstValue.Reward location:slot.LastPlacement success:NO
                         reason:slot.LastLoadReason value:loadSecs requestCount:slot.RequestCount];
                FGEvent::InitEvent::OnRewardInitComplete.invoke(NO);
                FGPublicEvent::Rewarded.FailedToLoad.invoke(nil);
                [s RetryLoad:slot loadAction:^{ [weakSelf LoadRewarded:adUnitId]; }];
                return;
            }

            [slot.Ad Destroy];
            slot.Ad = ad;
            slot.RetryCount = 0;
            slot.LastLoadReason = nil;
            [s RegisterRewardedEvents:slot];

            FG_LOG(@"[Ads Admob][Rewarded] Loaded | unit:%@", adUnitId);
            [s LogAdRequest:adUnitId adFormat:FGConstValue.Reward location:slot.LastPlacement success:YES
                     reason:@"success" value:loadSecs requestCount:slot.RequestCount];
            FGEvent::InitEvent::OnRewardInitComplete.invoke(YES);
            FGPublicEvent::Rewarded.Loaded.invoke(FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Reward, slot.LastPlacement, 0));
        }];
    }];
}

- (void)RegisterRewardedEvents:(FGAdmobFullscreenSlot *)slot {
    FGAdmobFullscreenAd *ad = slot.Ad;
    if (ad == nil) return;
    NSString *adUnitId = slot.AdUnitId;
    __weak FGAdmobAdsProvider *weakSelf = self;
    __weak FGAdmobFullscreenSlot *weakSlot = slot;

    ad.OnAdPaid = ^(FGAdmobAdValue *adValue) {
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            [FGSDKIOS RecordFirstRewardEcpm:[FGAdmobTracking Revenue:adValue.ValueMicros]];
            [s LogRevenue:adUnitId adFormat:FGConstValue.Reward adValue:adValue extraParams:sl.Params
                 location:sl.LastPlacement afEventName:@"af_rewarded_displayed" afAdType:FGConstValue.Reward];
        }];
    };

    ad.OnAdImpressionRecorded = ^{
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            double displaySecs = FGAdmobSecs(sl.ShowStart);
            FG_LOG(@"[Ads Admob][Rewarded] Displayed | unit:%@", adUnitId);
            [s LogAdDisplay:adUnitId adFormat:FGConstValue.Reward location:sl.LastPlacement success:YES
                     reason:@"success" value:displaySecs];
            FGPublicEvent::Rewarded.Shown.invoke(FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Reward, sl.LastPlacement, 0));
        }];
    };

    ad.OnAdClicked = ^{
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (weakSelf == nil || sl == nil) return;
            FG_LOG(@"[Ads Admob][Rewarded] Clicked | unit:%@", adUnitId);
            FGPublicEvent::Rewarded.Clicked.invoke(FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Reward, sl.LastPlacement, 0));
        }];
    };

    ad.OnAdFullScreenContentClosed = ^{
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            double completedSecs = FGAdmobSecs(sl.ShowStart);

            // OnRewarded chưa nil = callback thưởng chưa từng chạy → user thoát sớm.
            // Quirk Unity 4.1.0 (giữ 100%, Q8): game truyền onRewarded = nil thì luôn tính là đã nhận thưởng.
            BOOL rewardGranted = sl.OnRewarded == nil;

            FG_LOG(@"[Ads Admob][Rewarded] Hidden | unit:%@", adUnitId);
            [s LogAdCompleted:adUnitId adFormat:FGConstValue.Reward location:sl.LastPlacement success:rewardGranted
                        value:completedSecs];
            FGEvent::Ads::ResetAOAction.invoke();
            FGPublicEvent::Rewarded.Closed.invoke(FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Reward, sl.LastPlacement, 0));

            if (!rewardGranted) {
                [FGLogHelper Warning:@"[Ads Admob][Rewarded] User exited without completing reward"];
                sl.OnRewarded = nil;
                void (^cb)(NSString *) = sl.OnRewardFailed;
                sl.OnRewardFailed = nil;
                if (cb) cb(@"user_closed");
            }

            sl.OnRewardFailed = nil;
            sl.Params = nil;
            if (FGAdmobPred(s->_options.AutoReloadRewarded, adUnitId)) [s LoadRewarded:adUnitId];
        }];
    };

    ad.OnAdFullScreenContentFailed = ^(FGAdmobAdError *adError) {
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            double displaySecs = FGAdmobSecs(sl.ShowStart);
            FG_ERR(@"[Ads Admob][Rewarded] Display Failed | unit:%@ | %@", adUnitId, FGAdmobS(adError.Message));
            [s LogAdDisplay:adUnitId adFormat:FGConstValue.Reward location:sl.LastPlacement success:NO
                     reason:[FGAdmobError mapToReason:(adError != nil ? adError.Code : -1)] value:displaySecs];
            FGEvent::Ads::ResetAOAction.invoke(); // xem chú thích ở nhánh fail của Interstitial
            FGPublicEvent::Rewarded.FailedToShow.invoke(
                FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Reward, sl.LastPlacement, 0));

            sl.OnRewarded = nil;
            void (^failCb)(NSString *) = sl.OnRewardFailed;
            sl.OnRewardFailed = nil;
            if (failCb) failCb(@"display_failed");

            sl.Params = nil;
            if (FGAdmobPred(s->_options.AutoReloadRewarded, adUnitId)) [s LoadRewarded:adUnitId];
        }];
    };
}

- (void)ShowRewarded:(NSString *)adUnitId
           placement:(NSString *)placement
            playMode:(NSString *)playMode
        currentLevel:(double)currentLevel
          onRewarded:(void (^)(void))onRewarded
          parameters:(FGParams)parameters
            onFailed:(void (^)(NSString *))onFailed {
    _lastPlayMode = playMode;
    _lastLevel = currentLevel;

    if (!_isInitialized) {
        if (onFailed) onFailed(@"sdk_not_ready");
        return;
    }

    if (![self IsRewardedReady:adUnitId]) {
        FG_WARN(@"[Ads Admob][Rewarded] Not ready | unit:%@ placement:%@ — loading", FGAdmobS(adUnitId), FGAdmobS(placement));
        [self LoadRewarded:adUnitId];
        NSString *reason = _rewards[adUnitId ?: @""].LastLoadReason;
        [self LogAdDisplay:adUnitId adFormat:FGConstValue.Reward location:placement success:NO
                    reason:(reason ?: @"not_ready") value:0.0];
        if (onFailed) onFailed(@"not_ready");
        return;
    }

    FGAdmobFullscreenSlot *slot = _rewards[adUnitId];
    FGSDKIOS.openAppAction = OpenAppActionAds;
    slot.ShowStart = CACurrentMediaTime();
    slot.OnRewarded = onRewarded;
    slot.OnRewardFailed = onFailed;
    slot.LastPlacement = placement;
    slot.Params = FGAdmobTrackingParams(parameters, playMode, currentLevel);

    __weak FGAdmobFullscreenSlot *weakSlot = slot;
    [slot.Ad ShowWithReward:^(FGAdmobReward *reward) {
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (sl == nil) return;
            FG_LOG(@"[Ads Admob][Rewarded] Reward Granted | %@ %@", [FGCSharpFormat FormatDouble:reward.Amount],
                   FGAdmobS(reward.Type));
            FGPublicEvent::Rewarded.Completed.invoke(
                FGAdmobToFGAdsInfo(adUnitId, FGConstValue.Reward, sl.LastPlacement, 0));

            void (^cb)(void) = sl.OnRewarded;
            sl.OnRewarded = nil;
            if (cb) cb();
        }];
    }];
}

- (BOOL)IsRewardedReady:(NSString *)adUnitId {
    if (!_isInitialized || adUnitId.length == 0) return NO;
    FGAdmobFullscreenSlot *slot = _rewards[adUnitId];
    return slot != nil && slot.Ad != nil && [slot.Ad CanShowAd];
}

// ─── App Open (U:693-868) ──────────────────────────────────────────────────

- (void)LoadAppOpen:(NSString *)adUnitId {
    if (FGInternalData.IsRemoveAds) return;
    if (!_isInitialized || adUnitId.length == 0) return;
    if ([self IsAppOpenReady:adUnitId]) return;

    FGAdmobFullscreenSlot *slot = [self GetSlot:_appOpens adUnitId:adUnitId format:FGConstValue.AppOpen];
    if (slot == nil || slot.IsLoading) return;

    slot.IsLoading = YES;
    slot.LoadStart = CACurrentMediaTime();
    slot.RequestCount++;

    FG_LOG(@"[AdMob] Loading AppOpen | unit:%@...", adUnitId);
    FGPublicEvent::AppOpen.Request.invoke(adUnitId);

    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGAdmobFullscreenAd LoadAppOpen:adUnitId callback:^(FGAdmobFullscreenAd *ad, FGAdmobAdError *error) {
        double loadSecs = FGAdmobSecs(slot.LoadStart);
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            if (s == nil) return;
            slot.IsLoading = NO;

            if (error != nil || ad == nil) {
                slot.LastLoadReason = [FGAdmobError mapToReason:(error != nil ? error.Code : -1)];
                FG_ERR(@"[Ads Admob][AppOpen] Load Failed | unit:%@ | code:%@ | msg:%@", adUnitId, FGAdmobCode(error),
                       FGAdmobS(error.Message));
                [s LogAdRequest:adUnitId adFormat:FGConstValue.AppOpen location:slot.LastPlacement success:NO
                         reason:slot.LastLoadReason value:loadSecs requestCount:slot.RequestCount];
                FGEvent::InitEvent::OnAppOpenInitComplete.invoke(NO);
                FGPublicEvent::AppOpen.FailedToLoad.invoke(nil);
                [s RetryLoad:slot loadAction:^{ [weakSelf LoadAppOpen:adUnitId]; }];
                return;
            }

            [slot.Ad Destroy];
            slot.Ad = ad;
            slot.RetryCount = 0;
            slot.LastLoadReason = nil;
            [s RegisterAppOpenEvents:slot];

            FG_LOG(@"[Ads Admob][AppOpen] Loaded | unit:%@", adUnitId);
            [s LogAdRequest:adUnitId adFormat:FGConstValue.AppOpen location:slot.LastPlacement success:YES
                     reason:@"success" value:loadSecs requestCount:slot.RequestCount];
            FGEvent::InitEvent::OnAppOpenInitComplete.invoke(YES);
            FGPublicEvent::AppOpen.Loaded.invoke(FGAdmobToFGAdsInfo(adUnitId, FGConstValue.AppOpen, slot.LastPlacement, 0));
        }];
    }];
}

- (void)RegisterAppOpenEvents:(FGAdmobFullscreenSlot *)slot {
    FGAdmobFullscreenAd *ad = slot.Ad;
    if (ad == nil) return;
    NSString *adUnitId = slot.AdUnitId;
    __weak FGAdmobAdsProvider *weakSelf = self;
    __weak FGAdmobFullscreenSlot *weakSlot = slot;

    // Quirk Unity 4.1.0 (giữ 100%, Q2): AF `ad_type` = chuỗi "AppOpen" (format khác dùng hằng); không có AF sendEvent.
    ad.OnAdPaid = ^(FGAdmobAdValue *adValue) {
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            [s LogRevenue:adUnitId adFormat:FGConstValue.AppOpen adValue:adValue extraParams:sl.Params
                 location:sl.LastPlacement afEventName:nil afAdType:@"AppOpen"];
        }];
    };

    ad.OnAdImpressionRecorded = ^{
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            double displaySecs = FGAdmobSecs(sl.ShowStart);
            FG_LOG(@"[Ads Admob][AppOpen] Displayed | unit:%@", adUnitId);
            [s LogAdDisplay:adUnitId adFormat:FGConstValue.AppOpen location:sl.LastPlacement success:YES
                     reason:@"success" value:displaySecs];
            FGPublicEvent::AppOpen.Shown.invoke(FGAdmobToFGAdsInfo(adUnitId, FGConstValue.AppOpen, sl.LastPlacement, 0));
        }];
    };

    ad.OnAdClicked = ^{
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (weakSelf == nil || sl == nil) return;
            FG_LOG(@"[Ads Admob][AppOpen] Clicked | unit:%@", adUnitId);
            FGPublicEvent::AppOpen.Clicked.invoke(FGAdmobToFGAdsInfo(adUnitId, FGConstValue.AppOpen, sl.LastPlacement, 0));
        }];
    };

    ad.OnAdFullScreenContentClosed = ^{
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            double completedSecs = FGAdmobSecs(sl.ShowStart);
            FG_LOG(@"[Ads Admob][AppOpen] Hidden | unit:%@", adUnitId);
            [s LogAdCompleted:adUnitId adFormat:FGConstValue.AppOpen location:sl.LastPlacement success:YES
                        value:completedSecs];
            FGPublicEvent::AppOpen.Closed.invoke(FGAdmobToFGAdsInfo(adUnitId, FGConstValue.AppOpen, sl.LastPlacement, 0));
            FGEvent::Ads::ResetAOAction.invoke();

            if (FGAdmobPred(s->_options.AutoReloadAppOpen, adUnitId)) [s LoadAppOpen:adUnitId];
        }];
    };

    ad.OnAdFullScreenContentFailed = ^(FGAdmobAdError *adError) {
        [FGMainThreadDispatcher enqueue:^{
            FGAdmobAdsProvider *s = weakSelf;
            FGAdmobFullscreenSlot *sl = weakSlot;
            if (s == nil || sl == nil) return;
            double displaySecs = FGAdmobSecs(sl.ShowStart);
            FG_ERR(@"[Ads Admob][AppOpen] Display Failed | unit:%@ | %@", adUnitId, FGAdmobS(adError.Message));
            [s LogAdDisplay:adUnitId adFormat:FGConstValue.AppOpen location:sl.LastPlacement success:NO
                     reason:[FGAdmobError mapToReason:(adError != nil ? adError.Code : -1)] value:displaySecs];
            FGEvent::Ads::ResetAOAction.invoke(); // ShowAppOpenNow đặt cờ, fail thì phải nhả
            FGPublicEvent::AppOpen.FailedToShow.invoke(
                FGAdmobToFGAdsInfo(adUnitId, FGConstValue.AppOpen, sl.LastPlacement, 0));

            if (FGAdmobPred(s->_options.AutoReloadAppOpen, adUnitId)) [s LoadAppOpen:adUnitId];
        }];
    };
}

- (void)ShowAppOpen:(NSString *)adUnitId
          placement:(NSString *)placement
           playMode:(NSString *)playMode
       currentLevel:(double)currentLevel
         parameters:(FGParams)parameters {
    if (FGInternalData.IsRemoveAds) return;

    _lastPlayMode = playMode;
    _lastLevel = currentLevel;

    if (!_isInitialized) return;

    // Re-entrancy guard PHẢI đứng TRƯỚC check IsAppOpenReady (U:811-815): đóng AppOpen xong app nhận thêm một lần active,
    // game gọi ShowAppOpen lần 2 lúc ad vừa bị tiêu thụ (đang reload); để check not-ready chạy trước thì nó log
    // ad_request + ad_display GIẢ → double event Firebase.
    if (FGSDKIOS.openAppAction != OpenAppActionNONE) {
        OpenAppAction prevAction = FGSDKIOS.openAppAction;

        if (prevAction == OpenAppActionAds && _showAOAfterAds && [self IsAppOpenReady:adUnitId]) {
            [self ShowAppOpenNow:adUnitId placement:placement playMode:playMode currentLevel:currentLevel
                      parameters:parameters];
            FG_LOG(@"[Ads Admob][AppOpen] Show AO after Ads, placement=%@", FGAdmobS(placement));
            return;
        }

        FG_LOG(@"[Ads Admob][AppOpen] Ignore AppOpen, current action=%@", FGAdmobActionName(prevAction));
        return;
    }

    if (![self IsAppOpenReady:adUnitId]) {
        FG_WARN(@"[Ads Admob][AppOpen] Not ready | unit:%@ placement:%@ — loading", FGAdmobS(adUnitId), FGAdmobS(placement));
        [self LoadAppOpen:adUnitId];
        NSString *reason = _appOpens[adUnitId ?: @""].LastLoadReason;
        [self LogAdDisplay:adUnitId adFormat:FGConstValue.AppOpen location:placement success:NO
                    reason:(reason ?: @"not_ready") value:0.0];
        return;
    }

    [self ShowAppOpenNow:adUnitId placement:placement playMode:playMode currentLevel:currentLevel parameters:parameters];
}

- (void)ShowAppOpenNow:(NSString *)adUnitId placement:(NSString *)placement playMode:(NSString *)playMode
          currentLevel:(double)currentLevel parameters:(FGParams)parameters {
    FGAdmobFullscreenSlot *slot = _appOpens[adUnitId];
    // Quirk Unity 4.1.0 (giữ 100%, Q6): đặt `Ads` chứ không `AO` — trong 4s sau khi AO đóng, nếu showAOAfterAds và có AO
    // khác ready thì có thể AO chồng AO.
    FGSDKIOS.openAppAction = OpenAppActionAds;
    slot.ShowStart = CACurrentMediaTime();
    slot.LastPlacement = placement;
    slot.Params = FGAdmobTrackingParams(parameters, playMode, currentLevel);
    [slot.Ad Show];
}

- (BOOL)IsAppOpenReady:(NSString *)adUnitId {
    if (FGInternalData.IsRemoveAds || !_isInitialized) return NO;
    if (adUnitId.length == 0) return NO;
    FGAdmobFullscreenSlot *slot = _appOpens[adUnitId];
    return slot != nil && slot.Ad != nil && [slot.Ad CanShowAd];
}

// ─── Banner (U:872-1027) ───────────────────────────────────────────────────

- (void)LoadBanner:(NSString *)adUnitId {
    if (FGInternalData.IsRemoveAds) return;
    if (!_isInitialized || adUnitId.length == 0) return;

    FG_LOG(@"[AdMob] Creating Banner | unit:%@...", adUnitId);
    FGPublicEvent::Banner.Request.invoke(adUnitId);
    _bannerLoadStart = CACurrentMediaTime();
    _bannerUnitId = adUnitId;

    [_bannerView Destroy];

    // Adaptive: chiều cao theo màn hình thay vì cố định 320x50; phải chốt size TRƯỚC khi dựng view.
    FGAdmobAdSize size = _options.AdaptiveBanner ? FGAdmobAdSizeAnchoredAdaptiveFullWidth : FGAdmobAdSizeBanner;

    FGAdmobBannerView *view = [[FGAdmobBannerView alloc]
        initWithAdUnitId:adUnitId size:size adPosition:FGAdmobToAdPosition(_options.BannerPosition, FGAdmobAdPositionBottom)];
    _bannerView = view;
    __weak FGAdmobAdsProvider *weakSelf = self;
    view.OnBannerAdLoaded = ^{ [weakSelf OnBannerAdLoaded]; };
    view.OnBannerAdLoadFailed = ^(FGAdmobAdError *error) { [weakSelf OnBannerAdLoadFailed:error]; };
    view.OnAdClicked = ^{ [weakSelf OnBannerAdClicked]; };
    view.OnAdPaid = ^(FGAdmobAdValue *adValue) { [weakSelf OnBannerAdRevenuePaid:adValue]; };
    // BannerView AdMob TỰ HIỆN khi load xong (khác MAX) — Hide() ngay lúc dựng để nó không nhảy lên đè banner MAX.
    [view Hide];

    [view LoadAd];
}

- (void)OnBannerAdLoaded {
    double loadSecs = FGAdmobSecs(_bannerLoadStart);
    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGMainThreadDispatcher enqueue:^{
        FGAdmobAdsProvider *s = weakSelf;
        if (s == nil) return;
        s->_bannerRetryCount = 0;
        s->_bannerLastLoadReason = nil;
        s->_isBannerLoaded = true;

        [FGLogHelper Log:@"[Ads Admob][Banner] Loaded"];
        [s LogAdRequest:s->_bannerUnitId adFormat:FGConstValue.Banner location:s->_lastBannerPlacement success:YES
                 reason:@"success" value:loadSecs requestCount:0];
        // KHÔNG tự Show — orchestrator quyết ai chiếm slot banner.
        s->_onBannerLoaded.invoke();
        FGEvent::InitEvent::OnBannerInitComplete.invoke(YES);
        FGPublicEvent::Banner.Loaded.invoke(
            FGAdmobToFGAdsInfo(s->_bannerUnitId, FGConstValue.Banner, s->_lastBannerPlacement, 0));
    }];
}

- (void)OnBannerAdLoadFailed:(FGAdmobAdError *)error {
    double loadSecs = FGAdmobSecs(_bannerLoadStart);
    _bannerLastLoadReason = [FGAdmobError mapToReason:(error != nil ? error.Code : -1)];
    NSString *unitId = _bannerUnitId;

    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGMainThreadDispatcher enqueue:^{
        FGAdmobAdsProvider *s = weakSelf;
        if (s == nil) return;
        FG_ERR(@"[Ads Admob][Banner] Load Failed | code:%@ | msg:%@", FGAdmobCode(error), FGAdmobS(error.Message));
        [s LogAdRequest:unitId adFormat:FGConstValue.Banner location:s->_lastBannerPlacement success:NO
                 reason:s->_bannerLastLoadReason value:loadSecs requestCount:0];
        FGEvent::InitEvent::OnBannerInitComplete.invoke(NO);
        FGPublicEvent::Banner.FailedToLoad.invoke(nil);
        s->_isBannerLoaded = false;
        s->_isBannerShowing = NO;
        // Quirk Unity 4.1.0 (giữ 100%, Q5): refresh lỗi → retry dựng view MỚI (view đang hiện bị huỷ); load lại xong
        // orchestrator thấy owner == AdMob nên không show lại — banner mất tới lần ShowBanner kế.
        [s RetryView:&s->_bannerRetryCount loadAction:^{ [weakSelf LoadBanner:unitId ?: @""]; } format:@"Banner"];
    }];
}

- (void)OnBannerAdClicked {
    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGMainThreadDispatcher enqueue:^{
        FGAdmobAdsProvider *s = weakSelf;
        if (s == nil) return;
        [FGLogHelper Log:@"[Ads Admob][Banner] Clicked"];
        FGPublicEvent::Banner.Clicked.invoke(
            FGAdmobToFGAdsInfo(s->_bannerUnitId, FGConstValue.Banner, s->_lastBannerPlacement, 0));
    }];
}

- (void)OnBannerAdRevenuePaid:(FGAdmobAdValue *)adValue {
    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGMainThreadDispatcher enqueue:^{
        FGAdmobAdsProvider *s = weakSelf;
        if (s == nil) return;
        FGPublicEvent::Banner.RevenuePaid.invoke(FGAdmobToFGAdsInfo(s->_bannerUnitId, FGConstValue.Banner,
                                                                    s->_lastBannerPlacement,
                                                                    [FGAdmobTracking Revenue:adValue.ValueMicros]));
        [s LogRevenue:s->_bannerUnitId adFormat:FGConstValue.Banner adValue:adValue extraParams:s->_bannerParams
             location:s->_lastBannerPlacement afEventName:nil afAdType:FGConstValue.Banner];
    }];
}

- (void)ShowBanner:(NSString *)adUnitId
         placement:(NSString *)placement
          playMode:(NSString *)playMode
      currentLevel:(double)currentLevel
        parameters:(FGParams)parameters {
    if (FGInternalData.IsRemoveAds) return;

    _lastPlayMode = playMode;
    _lastLevel = currentLevel;

    if (!_isInitialized || _isBannerShowing || !_isBannerLoaded) return;

    _isBannerShowing = YES;
    _lastBannerPlacement = placement;
    _bannerParams = FGAdmobTrackingParams(parameters, playMode, currentLevel);

    [FGLogHelper Log:@"[AdMob] Showing Banner Ad..."];
    FGPublicEvent::Banner.Shown.invoke(nil);
    [_bannerView Show];
}

// Quirk Unity 4.1.0 (giữ 100%): bỏ qua adUnitId (U:1003-1008).
- (BOOL)IsBannerReady:(NSString *)adUnitId {
    if (FGInternalData.IsRemoveAds) return NO;
    return _isInitialized && _isBannerLoaded && _bannerView != nil;
}

- (void)HideBanner:(NSString *)adUnitId {
    if (!_isInitialized) return;

    // Ẩn vô điều kiện (như bản MAX) — Hidden chỉ bắn khi đang hiện.
    if (_isBannerShowing) {
        _isBannerShowing = NO;
        FGPublicEvent::Banner.Hidden.invoke(nil);
    }

    [_bannerView Hide];
}

// ─── MRec (U:1031-1218) ────────────────────────────────────────────────────

- (void)LoadMRec:(NSString *)adUnitId {
    if (FGInternalData.IsRemoveAds) return;
    if (!_isInitialized || adUnitId.length == 0) return;
    if ([self IsMRecReady:adUnitId]) return;

    FG_LOG(@"[AdMob] Loading MRec | unit:%@...", adUnitId);
    FGPublicEvent::MRec.Request.invoke(adUnitId);
    _mrecLoadStart = CACurrentMediaTime();
    _mrecUnitId = adUnitId;

    [_mrecView Destroy];
    FGAdmobBannerView *view = [[FGAdmobBannerView alloc]
        initWithAdUnitId:adUnitId
                    size:FGAdmobAdSizeMediumRectangle
              adPosition:FGAdmobToAdPosition(_options.MRecPosition, FGAdmobAdPositionCenter)];
    _mrecView = view;
    __weak FGAdmobAdsProvider *weakSelf = self;
    view.OnBannerAdLoaded = ^{ [weakSelf OnMRecAdLoaded]; };
    view.OnBannerAdLoadFailed = ^(FGAdmobAdError *error) { [weakSelf OnMRecAdLoadFailed:error]; };
    view.OnAdClicked = ^{ [weakSelf OnMRecAdClicked]; };
    view.OnAdPaid = ^(FGAdmobAdValue *adValue) { [weakSelf OnMRecAdRevenuePaid:adValue]; };
    [view LoadAd];

    // BannerView mặc định tự hiện khi load → ẩn ngay để KHÔNG tự show / đếm impression trước khi game gọi ShowMRec.
    [view Hide];
}

- (void)OnMRecAdLoaded {
    double loadSecs = FGAdmobSecs(_mrecLoadStart);
    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGMainThreadDispatcher enqueue:^{
        FGAdmobAdsProvider *s = weakSelf;
        if (s == nil) return;
        s->_mrecRetryCount = 0;
        s->_mrecLastLoadReason = nil;
        s->_mrecAdLoaded = true;
        [FGLogHelper Log:@"[Ads Admob][MRec] Loaded"];
        [s LogAdRequest:s->_mrecUnitId adFormat:FGConstValue.Mrec location:s->_lastMRecPlacement success:YES
                 reason:@"success" value:loadSecs requestCount:0];
        FGPublicEvent::MRec.Loaded.invoke(FGAdmobToFGAdsInfo(s->_mrecUnitId, FGConstValue.Mrec, s->_lastMRecPlacement, 0));
    }];
}

- (void)OnMRecAdLoadFailed:(FGAdmobAdError *)error {
    double loadSecs = FGAdmobSecs(_mrecLoadStart);
    _mrecLastLoadReason = [FGAdmobError mapToReason:(error != nil ? error.Code : -1)];
    NSString *unitId = _mrecUnitId;

    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGMainThreadDispatcher enqueue:^{
        FGAdmobAdsProvider *s = weakSelf;
        if (s == nil) return;
        FG_ERR(@"[Ads Admob][MRec] Load Failed | code:%@ | msg:%@", FGAdmobCode(error), FGAdmobS(error.Message));
        [s LogAdRequest:unitId adFormat:FGConstValue.Mrec location:s->_lastMRecPlacement success:NO
                 reason:s->_mrecLastLoadReason value:loadSecs requestCount:0];
        FGPublicEvent::MRec.FailedToLoad.invoke(nil);
        s->_mrecAdLoaded = false;
        [s RetryView:&s->_mrecRetryCount loadAction:^{ [weakSelf LoadMRec:unitId ?: @""]; } format:@"MRec"];
    }];
}

- (void)OnMRecAdClicked {
    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGMainThreadDispatcher enqueue:^{
        FGAdmobAdsProvider *s = weakSelf;
        if (s == nil) return;
        [FGLogHelper Log:@"[Ads Admob][MRec] Clicked"];
        FGPublicEvent::MRec.Clicked.invoke(FGAdmobToFGAdsInfo(s->_mrecUnitId, FGConstValue.Mrec, s->_lastMRecPlacement, 0));
    }];
}

- (void)OnMRecAdRevenuePaid:(FGAdmobAdValue *)adValue {
    __weak FGAdmobAdsProvider *weakSelf = self;
    [FGMainThreadDispatcher enqueue:^{
        FGAdmobAdsProvider *s = weakSelf;
        if (s == nil) return;
        FGPublicEvent::MRec.RevenuePaid.invoke(FGAdmobToFGAdsInfo(s->_mrecUnitId, FGConstValue.Mrec, s->_lastMRecPlacement,
                                                                  [FGAdmobTracking Revenue:adValue.ValueMicros]));
        [s LogRevenue:s->_mrecUnitId adFormat:FGConstValue.Mrec adValue:adValue extraParams:s->_mrecParams
             location:s->_lastMRecPlacement afEventName:nil afAdType:FGConstValue.Mrec];
    }];
}

/** Guard + set tracking params chung cho mọi nhánh Show. Trả NO nếu chưa sẵn sàng. */
- (BOOL)PrepareShowMRec:(NSString *)adUnitId placement:(NSString *)placement playMode:(NSString *)playMode
           currentLevel:(double)currentLevel parameters:(FGParams)parameters {
    if (FGInternalData.IsRemoveAds) return NO;

    _lastPlayMode = playMode;
    _lastLevel = currentLevel;

    if (!_isInitialized) return NO;
    if (![self IsMRecReady:adUnitId]) {
        [self LoadMRec:adUnitId];
        return NO;
    }

    _lastMRecPlacement = placement;
    _mrecParams = FGAdmobTrackingParams(parameters, playMode, currentLevel);

    FGPublicEvent::MRec.Shown.invoke(nil);
    return YES;
}

/** Giữ vị trí lần trước (lần đầu: `MRecPosition` = "center"). */
- (void)ShowMRec:(NSString *)adUnitId
       placement:(NSString *)placement
        playMode:(NSString *)playMode
    currentLevel:(double)currentLevel
      parameters:(FGParams)parameters {
    if (![self PrepareShowMRec:adUnitId placement:placement playMode:playMode currentLevel:currentLevel
                    parameters:parameters]) return;
    [_mrecView Show];
}

- (void)ShowMRecAt:(NSString *)adUnitId
         placement:(NSString *)placement
          playMode:(NSString *)playMode
      currentLevel:(double)currentLevel
         screenPos:(CGPoint)screenPos
        parameters:(FGParams)parameters {
    if (![self PrepareShowMRec:adUnitId placement:placement playMode:playMode currentLevel:currentLevel
                    parameters:parameters]) return;

    CGPoint pos = [FGUtils ScreenToMRecPosAdmob:screenPos];
    [_mrecView SetPositionX:(int)pos.x y:(int)pos.y];
    [_mrecView Show];
}

/** Quirk Unity 4.1.0 (giữ 100%, Q4): int ép thẳng sang `AdPosition` của GMA (Top=0 … Center=6), KHÔNG theo bảng MAX. */
- (void)ShowMRecPreset:(NSString *)adUnitId
             placement:(NSString *)placement
              playMode:(NSString *)playMode
          currentLevel:(double)currentLevel
            adPosition:(NSInteger)adPosition
            parameters:(FGParams)parameters {
    if (![self PrepareShowMRec:adUnitId placement:placement playMode:playMode currentLevel:currentLevel
                    parameters:parameters]) return;

    [_mrecView SetPosition:adPosition];
    [_mrecView Show];
}

- (void)UpdateMRecPosition:(CGPoint)screenPos {
    if (_mrecView == nil || !_mrecAdLoaded) return;
    CGPoint pos = [FGUtils ScreenToMRecPosAdmob:screenPos];
    [_mrecView SetPositionX:(int)pos.x y:(int)pos.y];
}

- (void)UpdateMRecPositionPreset:(NSInteger)adPosition {
    if (_mrecView == nil || !_mrecAdLoaded) return;
    [_mrecView SetPosition:adPosition];
}

- (void)DestroyMRec {
    if (_mrecView == nil) return;
    [FGLogHelper Log:@"[AdMob] Destroying MRec Ad..."];
    [_mrecView Destroy];
    _mrecView = nil;
    _mrecAdLoaded = false;
}

- (void)HideMRec {
    if (!_isInitialized) return;
    [FGLogHelper Log:@"[AdMob] Hiding MRec Ad..."];
    FGPublicEvent::MRec.Hidden.invoke(nil);
    [_mrecView Hide];
}

- (BOOL)IsMRecReady:(NSString *)adUnitId {
    if (FGInternalData.IsRemoveAds || !_isInitialized) return NO;
    if (adUnitId.length == 0) return NO;

    // View đang gắn với id khác thì ad hiện có không phục vụ được id đang hỏi.
    return _mrecAdLoaded && [_mrecUnitId isEqualToString:adUnitId];
}

@end

#else // !FGSDK_HAS_ADMOB

// U: nhánh `#else` của ADMOB_SDK_ENABLE — báo init fail để orchestrator không chờ; ShowInterstitial vẫn gọi callback;
// mọi lệnh khác không làm gì (ShowRewarded KHÔNG gọi onFailed — y Unity). Build không kèm subspec AdMob thì
// FGAdsController đã bỏ provider này từ trước (QD21.5) — nhánh này chỉ là chốt an toàn nếu ai đó vẫn dựng nó.

@implementation FGAdmobAdsProvider {
    FGSignal _onInitialized;
    FGSignal1<NSString *> _onInitializationFailed;
    FGSignal _onBannerLoaded;
    FGAdmobProviderOptions *_options;
}

- (instancetype)initWithOptions:(FGAdmobProviderOptions *)options {
    if ((self = [super init])) { _options = options ?: [FGAdmobProviderOptions new]; }
    return self;
}

- (FGSignal &)OnInitialized { return _onInitialized; }
- (FGSignal1<NSString *> &)OnInitializationFailed { return _onInitializationFailed; }
- (FGSignal &)OnBannerLoaded { return _onBannerLoaded; }

- (void)Initialize:(FGAdsOrchestrator *)orchestrator {
    _onInitializationFailed.invoke(@"AdMob SDK not installed.");
}

- (void)LoadInterstitial:(NSString *)adUnitId {}
- (void)ShowInterstitial:(NSString *)adUnitId placement:(NSString *)placement playMode:(NSString *)playMode
            currentLevel:(double)currentLevel parameters:(FGParams)parameters
    onInterstitialClosed:(void (^)(void))onInterstitialClosed {
    if (onInterstitialClosed) onInterstitialClosed();
}
- (BOOL)IsInterstitialReady:(NSString *)adUnitId { return NO; }

- (void)LoadRewarded:(NSString *)adUnitId {}
- (void)ShowRewarded:(NSString *)adUnitId placement:(NSString *)placement playMode:(NSString *)playMode
        currentLevel:(double)currentLevel onRewarded:(void (^)(void))onRewarded parameters:(FGParams)parameters
            onFailed:(void (^)(NSString *))onFailed {}
- (BOOL)IsRewardedReady:(NSString *)adUnitId { return NO; }

- (void)LoadBanner:(NSString *)adUnitId {}
- (void)ShowBanner:(NSString *)adUnitId placement:(NSString *)placement playMode:(NSString *)playMode
      currentLevel:(double)currentLevel parameters:(FGParams)parameters {}
- (BOOL)IsBannerReady:(NSString *)adUnitId { return NO; }
- (void)HideBanner:(NSString *)adUnitId {}

- (void)LoadAppOpen:(NSString *)adUnitId {}
- (void)ShowAppOpen:(NSString *)adUnitId placement:(NSString *)placement playMode:(NSString *)playMode
       currentLevel:(double)currentLevel parameters:(FGParams)parameters {}
- (BOOL)IsAppOpenReady:(NSString *)adUnitId { return NO; }

- (void)LoadMRec:(NSString *)adUnitId {}
- (void)ShowMRec:(NSString *)adUnitId placement:(NSString *)placement playMode:(NSString *)playMode
    currentLevel:(double)currentLevel parameters:(FGParams)parameters {}
- (void)ShowMRecAt:(NSString *)adUnitId placement:(NSString *)placement playMode:(NSString *)playMode
      currentLevel:(double)currentLevel screenPos:(CGPoint)screenPos parameters:(FGParams)parameters {}
- (void)ShowMRecPreset:(NSString *)adUnitId placement:(NSString *)placement playMode:(NSString *)playMode
          currentLevel:(double)currentLevel adPosition:(NSInteger)adPosition parameters:(FGParams)parameters {}
- (void)UpdateMRecPosition:(CGPoint)screenPos {}
- (void)UpdateMRecPositionPreset:(NSInteger)adPosition {}
- (void)DestroyMRec {}
- (void)HideMRec {}
- (BOOL)IsMRecReady:(NSString *)adUnitId { return NO; }

@end

#endif // FGSDK_HAS_ADMOB
