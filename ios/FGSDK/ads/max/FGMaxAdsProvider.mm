//
//  FGMaxAdsProvider.mm — port từng dòng U:Ads/Providers/Max/FGMaxAdsProvider.cs (4.1.0, 1729 dòng), mirror 1:1
//  KA/ads/max/FGMaxAdsProvider.kt (cùng tên hàm/field C#). Mọi hàm gọi trên main thread (FGAds marshal); getter
//  Is*Ready có thể bị gọi ngoài main (cờ đọc là atomic).
//
#import "FGMaxAdsProvider.h"
#import "FGMaxAdUnits.h"
#import "FGMaxError.h"
#import "FGMaxRetry.h"
#import "FGMaxSdk.h"
#import "FGMaxSdkIOS.h"
#import "../../util/FGSDKDefines.h" // FGSDK_HAS_MAX (subspec MAX)
#import "../FGAds.h"
#import "../FGAdEventLogger.h"
#import "../FGAdsOrchestrator.h"
#import "../OpenAppAction.h"
#import "../../FGSDKIOS.h"
#import "../../consent/FGConsentManager.h"
#import "../../event/FGAdsInfo.h"
#import "../../event/FGEvent.h"
#import "../../event/FGEventTypes.h"
#import "../../event/FGPublicEvent.h"
#import "../../identity/FGIdentity.h"
#import "../../init/FGInitStateMachine.h"
#import "../../util/FGBuildFlags.h"
#import "../../util/FGCSharpFormat.h"
#import "../../util/FGConstValue.h"
#import "../../util/FGInternalData.h"
#import "../../util/FGLogHelper.h"
#import "../../util/FGMainThreadDispatcher.h"
#include <atomic>

// `DateTime.MinValue` (0001-01-01) theo giây Unix: event tới trước khi set thì giây đo được khổng lồ (y Unity).
static const NSTimeInterval kDateTimeMinValue = -62135596800.0;

/// `DateTime.UtcNow` (giây).
static NSTimeInterval FGMaxNow(void) { return [[NSDate date] timeIntervalSince1970]; }

/// `FGMainThreadDispatcher.EnqueueCallback` — đang main thì chạy ngay.
static void FGMaxEnqueue(dispatch_block_t block) { [FGMainThreadDispatcher enqueue:block]; }

/// Giá trị C# null trong `Dictionary<string, object>` (Firebase bỏ key null — NSNull được bỏ y vậy).
static id FGMaxObj(id _Nullable v) { return v ?: (id)NSNull.null; }

/// `{bool}` của C#.
static NSString *FGMaxCsBool(BOOL b) { return b ? @"True" : @"False"; }

/// C# `{double:F10}` (InvariantCulture — stringWithFormat: luôn dấu chấm).
static NSString *FGMaxF10(double d) { return [NSString stringWithFormat:@"%.10f", d]; }

/// Tên enum `FGSDK.OpenAppAction` (log).
static NSString *FGMaxOpenAppActionName(OpenAppAction a) {
    switch (a) {
        case OpenAppActionATT: return @"ATT";
        case OpenAppActionAds: return @"Ads";
        case OpenAppActionReview: return @"Review";
        case OpenAppActionAO: return @"AO";
        default: return @"NONE";
    }
}

/// `ToFGAdsInfo(adInfo, location)` — `AdFormat` = nhãn format của MAX. Khác nền tảng: FGAdsInfo không nhận nil → "".
static FGAdsInfo *_Nullable FGMaxToFGAdsInfo(FGMaxAdInfo *_Nullable adInfo, NSString *_Nullable location) {
    if (adInfo == nil) return nil;
    return [[FGAdsInfo alloc] initWithAdID:adInfo.AdUnitIdentifier
                                  AdFormat:adInfo.AdFormat
                               NetworkName:adInfo.NetworkName
                          NetworkPlacement:adInfo.NetworkPlacement
                                 Placement:location
                        CreativeIdentifier:adInfo.CreativeIdentifier
                                   Revenue:adInfo.Revenue
                          RevenuePrecision:adInfo.RevenuePrecision
                             LatencyMillis:adInfo.LatencyMillis
                                   DspName:adInfo.DspName];
}

/**
 * U:…:1417-1429 — `"top"/"bottom"` → vị trí banner MAX; giá trị nhập tay không tin được: không khớp thì về BottomCenter
 * (banner sai chỗ vẫn hơn không hiện) + cảnh báo nếu không rỗng.
 */
static NSString *FGMaxToMaxBannerPosition(NSString *_Nullable position) {
    NSString *p = [[position stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    if ([p isEqualToString:@"top"]) return FGMaxAdViewPosition.TopCenter;
    if ([p isEqualToString:@"bottom"]) return FGMaxAdViewPosition.BottomCenter;
    if (p.length > 0) {
        FG_WARN(@"[MAX] formats.banner.position = '%@' khong hop le (chi 'top'/'bottom') — dung bottom.", position);
    }
    return FGMaxAdViewPosition.BottomCenter;
}

/**
 * `xParams = parameters ?? new Dictionary; xParams["play_mode"] = playMode; xParams["level"] = currentLevel;`
 * Quirk Unity 4.1.0 (giữ 100%, Q24): ghi THẲNG vào dict game truyền. Khác nền tảng: NSDictionary bất biến (vd dict từ
 * bridge/JSON) không ghi được → chép sang dict mới.
 */
static NSMutableDictionary<NSString *, id> *FGMaxWriteShowParams(FGParams _Nullable parameters, NSString *_Nullable playMode,
                                                                 double currentLevel) {
    if ([parameters isKindOfClass:NSMutableDictionary.class]) {
        NSMutableDictionary<NSString *, id> *m = (NSMutableDictionary<NSString *, id> *)parameters;
        @try {
            m[@"play_mode"] = FGMaxObj(playMode);
            m[@"level"] = @(currentLevel);
            return m;
        } @catch (NSException *e) {
            // CFDictionary bất biến vẫn trả lời isKindOfClass NSMutableDictionary → rơi xuống nhánh chép.
        }
    }
    NSMutableDictionary<NSString *, id> *copy = parameters != nil ? [parameters mutableCopy] : [NSMutableDictionary dictionary];
    copy[@"play_mode"] = FGMaxObj(playMode);
    copy[@"level"] = @(currentLevel);
    return copy;
}

/// `param["location"] = location; foreach (kv in xParams) param[kv.Key] = kv.Value;`
static void FGMaxMergeRevenueParams(NSMutableDictionary<NSString *, id> *param, NSString *_Nullable location,
                                    NSDictionary<NSString *, id> *_Nullable xParams) {
    param[@"location"] = FGMaxObj(location);
    if (xParams != nil) [param addEntriesFromDictionary:xParams];
}

/// `reason?.ToLower() ?? "unknown"`.
static NSString *FGMaxReason(NSString *_Nullable reason) { return reason != nil ? reason.lowercaseString : @"unknown"; }

/// Param `ad_request` (U:…:149-168). NSDictionary không giữ thứ tự key — Firebase không phụ thuộc thứ tự.
static NSMutableDictionary<NSString *, id> *FGMaxBuildAdRequest(NSString *_Nullable playMode, double level, NSString *floor,
                                                                NSString *adNetwork, NSString *adFormat,
                                                                NSString *_Nullable location, BOOL success,
                                                                NSString *_Nullable reason, double value,
                                                                NSInteger requestCount, NSString *adUnitId) {
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionaryWithCapacity:13];
    d[@"play_mode"] = FGMaxObj(playMode);
    d[@"level"] = @(level);
    d[@"ad_platform"] = FGConstValue.applovin_max_sdk;
    d[FGConstValue.Floor] = floor;
    d[@"ad_network"] = FGMaxObj(adNetwork);
    d[FGConstValue.AdFormat] = adFormat;
    d[@"location"] = FGMaxObj(location);
    d[@"success"] = success ? @"true" : @"false";
    d[@"reason"] = FGMaxReason(reason);
    d[@"value"] = @(value);
    d[@"request_count"] = @(requestCount);
    d[@"unit_id"] = FGMaxObj(adUnitId);
    d[FGConstValue.AdUnitId] = FGMaxObj(adUnitId);
    return d;
}

/// Param `ad_display` (U:…:170-187).
static NSMutableDictionary<NSString *, id> *FGMaxBuildAdDisplay(NSString *_Nullable playMode, double level, NSString *floor,
                                                                NSString *adNetwork, NSString *adFormat,
                                                                NSString *_Nullable location, BOOL success,
                                                                NSString *_Nullable reason, double value, NSString *adUnitId) {
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionaryWithCapacity:11];
    d[@"play_mode"] = FGMaxObj(playMode);
    d[@"level"] = @(level);
    d[@"ad_platform"] = FGConstValue.applovin_max_sdk;
    d[FGConstValue.Floor] = floor;
    d[@"ad_network"] = FGMaxObj(adNetwork);
    d[FGConstValue.AdFormat] = adFormat;
    d[@"location"] = FGMaxObj(location);
    d[@"success"] = success ? @"true" : @"false";
    d[@"reason"] = FGMaxReason(reason);
    d[@"value"] = @(value);
    d[FGConstValue.AdUnitId] = FGMaxObj(adUnitId);
    return d;
}

/// Param `ad_completed` — KHÔNG có reason (U:…:189-205).
static NSMutableDictionary<NSString *, id> *FGMaxBuildAdCompleted(NSString *_Nullable playMode, double level, NSString *floor,
                                                                  NSString *adNetwork, NSString *adFormat,
                                                                  NSString *_Nullable location, BOOL success, double value,
                                                                  NSString *adUnitId) {
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionaryWithCapacity:10];
    d[@"play_mode"] = FGMaxObj(playMode);
    d[@"level"] = @(level);
    d[@"ad_platform"] = FGConstValue.applovin_max_sdk;
    d[FGConstValue.Floor] = floor;
    d[@"ad_network"] = FGMaxObj(adNetwork);
    d[FGConstValue.AdFormat] = adFormat;
    d[@"location"] = FGMaxObj(location);
    d[@"success"] = success ? @"true" : @"false";
    d[@"value"] = @(value);
    d[FGConstValue.AdUnitId] = FGMaxObj(adUnitId);
    return d;
}

/// Dict `ad_impression` (dùng tiếp làm gốc `ad_revenue_sdk`); `ad_unit_name` chỉ Interstitial.
static NSMutableDictionary<NSString *, id> *FGMaxBuildImpression(NSString *adFormat, NSString *floor, NSString *network,
                                                                 double revenue, NSString *_Nullable adUnitName) {
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionaryWithCapacity:7];
    d[FGConstValue.AdFormat] = adFormat;
    d[@"ad_platform"] = FGConstValue.applovin_max_sdk;
    d[FGConstValue.Floor] = floor;
    d[@"ad_network"] = network;
    d[@"value"] = @(revenue);
    d[@"currency"] = @"USD";
    if (adUnitName != nil) d[@"ad_unit_name"] = adUnitName;
    return d;
}

@implementation FGMaxAdsProvider {
    FGSignal _onInitialized;
    FGSignal1<NSString *> _onInitializationFailed;
    FGSignal _onBannerLoaded;

    // C# `event Action` nhưng được GÁN (`=`) ở Show* → single-slot: lời gọi sau đè callback của lời gọi trước.
    void (^_OnInterstitialComplete)(void);
    void (^_OnRewardComplete)(void);
    // Event public của C#, không ai đăng ký — giữ lời gọi cho đủ dòng.
    void (^_OnRewardFailed)(NSString *);

    NSString *_lastInterPlacement;
    NSString *_lastRewardPlacement;
    NSString *_lastAOPlacement;
    NSString *_lastBNPlacement;
    NSString *_lastMRECPlacement;

    std::atomic<bool> _isInitialized;

    // Country do AppLovin geo-detect, set trong OnSdkInitialized; bất biến sau init.
    NSString *_countryCode;

    std::atomic<bool> _mrecAdLoaded;
    BOOL _mrecCreated; // MAX MRec phải CreateMRec 1 lần trước khi Show; sau đó tự refresh
    __weak FGAdsOrchestrator *_orchestrator;
    FGMaxAdUnits *_adsConfig;
    id<IFGMaxSdk> _sdk;

    NSMutableDictionary<NSString *, id> *_interstitialParams;
    NSMutableDictionary<NSString *, id> *_rewardedParams;
    NSMutableDictionary<NSString *, id> *_AOParams;
    NSMutableDictionary<NSString *, id> *_BNParams;
    NSMutableDictionary<NSString *, id> *_MRECParams;

    BOOL _isInit;
    BOOL _isBannerShowing;
    std::atomic<bool> _isBannerLoaded;
    BOOL _isBannerCreated;
    BOOL _showAOAfterAds;

    NSInteger _interRetryCount;
    NSInteger _rewardRetryCount;
    NSInteger _bannerRetryCount;
    NSInteger _appOpenRetryCount;
    NSInteger _mrecRetryCount;

    // Tầng đang thử nạp (chỉ Interstitial + Rewarded). Điểm vào retry là LoadInterstitial/LoadRewarded — hai hàm đó đặt
    // lại index về 0, nên mọi lần bắt đầu lại (sau khi đóng, sau retry, auto-load đầu) đều từ tầng cao nhất.
    NSInteger _interFloorIndex;
    NSInteger _rewardFloorIndex;

    NSInteger _interRequestCount;
    NSInteger _rewardRequestCount;
    NSInteger _appOpenRequestCount;

    NSString *_lastPlayMode;
    double _lastLevel;

    NSTimeInterval _interLoadStart;
    NSTimeInterval _rewardLoadStart;
    NSTimeInterval _bannerLoadStart;
    NSTimeInterval _appOpenLoadStart;
    NSTimeInterval _mrecLoadStart;

    NSTimeInterval _interShowStart;
    NSTimeInterval _rewardShowStart;
    NSTimeInterval _appOpenShowStart;

    NSString *_interLastLoadReason;
    NSString *_rewardLastLoadReason;
    NSString *_bannerLastLoadReason;
    NSString *_appOpenLastLoadReason;
    NSString *_mrecLastLoadReason;

    BOOL _rewardGranted;

    // Callback trượt thưởng của lời gọi ShowRewarded hiện tại; đi cặp với _OnRewardComplete.
    void (^_onRewardFailedCb)(NSString *reason);
}

- (instancetype)initWithUnits:(FGMaxAdUnits *)units {
    if ((self = [super init])) {
        _adsConfig = units;
#if FGSDK_HAS_MAX
        _sdk = [FGMaxSdkIOS new];
#endif // không kèm AppLovinSDK: _sdk nil — mọi lời gọi SDK là gửi tới nil (NO/0), Initialize báo fail bên dưới

        _lastInterPlacement = @"first";
        _lastRewardPlacement = @"first";
        _lastAOPlacement = @"first";
        _lastBNPlacement = @"first";
        _lastMRECPlacement = @"first";

        _isInitialized = false;
        _mrecAdLoaded = false;
        _isBannerLoaded = false;

        _interLoadStart = kDateTimeMinValue;
        _rewardLoadStart = kDateTimeMinValue;
        _bannerLoadStart = kDateTimeMinValue;
        _appOpenLoadStart = kDateTimeMinValue;
        _mrecLoadStart = kDateTimeMinValue;
        _interShowStart = kDateTimeMinValue;
        _rewardShowStart = kDateTimeMinValue;
        _appOpenShowStart = kDateTimeMinValue;
    }
    return self;
}

- (FGSignal &)OnInitialized { return _onInitialized; }
- (FGSignal1<NSString *> &)OnInitializationFailed { return _onInitializationFailed; }
- (FGSignal &)OnBannerLoaded { return _onBannerLoaded; }

- (NSString *)CountryCode { return _countryCode; }

/// `Fire(ref _onRewardFailedCb, reason)` — xoá TRƯỚC khi gọi: callback của game có thể gọi lại ShowRewarded ngay trong thân nó.
- (void)FireRewardFailed:(NSString *)reason {
    void (^c)(NSString *) = _onRewardFailedCb;
    _onRewardFailedCb = nil;
    if (c) c(reason);
}

- (void)RetryLoadAd:(NSInteger)retryCount loadAction:(dispatch_block_t)loadAction adFormat:(NSString *)adFormat {
    [FGMaxRetry RetryLoadAd:retryCount loadAction:loadAction adFormat:adFormat];
}

/// Tên tầng của một ad unit id (luôn có giá trị: format không chia tầng / id lạ → "all").
- (NSString *)FloorOf:(NSString *)adUnitId { return [_adsConfig FloorOf:adUnitId]; }

- (void)LogAdRequest:(NSString *)adUnitId adFormat:(NSString *)adFormat adNetwork:(NSString *)adNetwork
            location:(NSString *)location success:(BOOL)success reason:(NSString *)reason value:(double)value
        requestCount:(NSInteger)requestCount {
    NSMutableDictionary<NSString *, id> *param =
        FGMaxBuildAdRequest(_lastPlayMode, _lastLevel, [self FloorOf:adUnitId], adNetwork, adFormat, location, success, reason,
                            value, requestCount, adUnitId);
    [FGSDKIOS LogEvent:FGConstValue.AdRequest parameters:param provider:ProviderTypeFirebase];
}

- (void)LogAdDisplay:(NSString *)adUnitId adFormat:(NSString *)adFormat adNetwork:(NSString *)adNetwork
            location:(NSString *)location success:(BOOL)success reason:(NSString *)reason value:(double)value {
    NSMutableDictionary<NSString *, id> *param =
        FGMaxBuildAdDisplay(_lastPlayMode, _lastLevel, [self FloorOf:adUnitId], adNetwork, adFormat, location, success, reason,
                            value, adUnitId);
    [FGSDKIOS LogEvent:FGConstValue.AdDisplay parameters:param provider:ProviderTypeFirebase];
}

- (void)LogAdCompleted:(NSString *)adUnitId adFormat:(NSString *)adFormat adNetwork:(NSString *)adNetwork
              location:(NSString *)location success:(BOOL)success value:(double)value {
    NSMutableDictionary<NSString *, id> *param =
        FGMaxBuildAdCompleted(_lastPlayMode, _lastLevel, [self FloorOf:adUnitId], adNetwork, adFormat, location, success, value,
                              adUnitId);
    [FGSDKIOS LogEvent:FGConstValue.AdCompleted parameters:param provider:ProviderTypeFirebase];
}

// ── Init ───────────────────────────────────────────────────────────────────────

- (void)Initialize:(FGAdsOrchestrator *)orchestrator {
#if !FGSDK_HAS_MAX
    // U:Ads/Providers/Max/FGMaxAdsProvider.cs:232-234 — nhánh #else của APPLOVIN_MAX_ENABLE. FGAdsController đã bỏ provider
    // này khi build không kèm subspec MAX (QD21.5); nhánh này chỉ là chốt an toàn nếu ai đó vẫn dựng nó.
    _onInitializationFailed.invoke(@"MAX SDK not installed.");
    return;
#endif
    if (_isInit) return;
    _isInit = YES;
    [FGLogHelper Log:@"[Ads MAX] Initializing..."];
    // `MaxSdkCallbacks.OnSdkInitializedEvent += OnSdkInitialized` → callback truyền vào InitializeSdk bên dưới.
    // `FGEvent.InitEvent.OnSDKReady += AutoLoadAd`: thân AutoLoadAd toàn `if (false)` (U:…:298-317) — không đăng ký.

    // GDPR/CCPA: consent phải vào MAX TRƯỚC InitializeSdk, thiếu thì vùng EEA MAX không chia revenue cho AppsFlyer.
    if (FGBuildFlags.DISABLE_SDK_DEBUGGER) [self DisableMaxLogging];
    [self ApplyPrivacyConsent];

    // Trước InitializeSdk, nếu không User-Level Ad Revenue không gán được impression vào user nào.
    [_sdk SetUserId:FGIdentity.UserId];

    _orchestrator = orchestrator;

    // Khác nền tảng: Unity bake SDK key vào AppLovinSettings lúc build; native truyền lúc init (validator đã Block khi có
    // "max" mà thiếu maxSdkKey — nhánh này chỉ còn là chốt an toàn).
    NSString *key = _adsConfig.SdkKey;
    if (key.length == 0) {
        [FGLogHelper Error:@"[Ads MAX] maxSdkKey rỗng — không init được MAX."];
        _onInitializationFailed.invoke(@"maxSdkKey null/empty");
        return;
    }
    __weak FGMaxAdsProvider *weakSelf = self;
    @try {
        [_sdk InitializeSdk:key onSdkInitialized:^(FGMaxSdkConfiguration *config) { [weakSelf OnSdkInitialized:config]; }];
    } @catch (NSException *e) {
        FG_ERR(@"[Ads MAX] InitializeSdk lỗi: %@", e.reason ?: @"");
        _onInitializationFailed.invoke(e.reason ?: @"init exception");
    }
}

// Forward consent (đã lấy từ UMP ở FGConsentManager) sang MAX — gọi TRƯỚC InitializeSdk.
- (void)ApplyPrivacyConsent {
    @try {
        BOOL hasConsent = [FGConsentManager HasConsentForAds];
        [_sdk SetHasUserConsent:hasConsent];
        [_sdk SetDoNotSell:NO];
        FG_LOG(@"[Ads MAX] Privacy consent applied before init — hasUserConsent=%@, doNotSell=false", FGMaxCsBool(hasConsent));
    } @catch (NSException *e) {
        FG_ERR(@"[Ads MAX] Failed to apply privacy consent: %@", e.reason ?: @"");
    }
}

// Q19 — chỉ khi DISABLE_SDK_DEBUGGER; gọi TRƯỚC InitializeSdk (cụm log ồn nhất của MAX là lúc init).
- (void)DisableMaxLogging {
    @try {
        [_sdk SetExtraParameter:@"disable_all_logs" value:@"true"];
        [_sdk SetVerboseLogging:NO];
        [_sdk SetCreativeDebuggerEnabled:NO];
    } @catch (NSException *e) {
        // Log ra đây thì tự phá đúng thứ vừa được yêu cầu tắt.
    }
}

- (void)OnSdkInitialized:(FGMaxSdkConfiguration *)config {
    _isInitialized = true;
    _countryCode = [config.CountryCode copy];

    FG_LOG(@"[Ads MAX] SDK Initialized. Country: %@", _countryCode ?: @"");
    if ([FGSDKIOS IsRemoteConfigReady]) {
        _showAOAfterAds = [FGSDKIOS GetRemoteConfigBool:@"showAOAfterAds" defaultValue:NO];
    }

    FGEvent::InitEvent::ApplovinInitComplete.invoke();
    [self RegisterCallbacks];
    _onInitialized.invoke();
    [FGInitStateMachine SetReady:FGInitStateAds];

    [FGInitStateMachine SetReady:FGInitStateAds];
}

- (void)RegisterCallbacks {
    [self RegisterRewardedCallbacks];
    // Quirk Unity 4.1.0 (giữ 100%): đang remove-ads lúc init thì 4 format còn lại KHÔNG bao giờ đăng ký callback trong phiên.
    if (FGInternalData.IsRemoveAds) return;
    [self RegisterInterstitialCallbacks];
    [self RegisterBannerCallbacks];
    [self RegisterAppOpenCallbacks];
    [self RegisterMRecCallbacks];
}

// Mỗi handler C# bọc `FGMainThreadDispatcher.EnqueueCallback` — bọc ở chỗ đăng ký.
- (void)RegisterInterstitialCallbacks {
    if (FGInternalData.IsRemoveAds) return;
    [FGLogHelper Log:@"[Ads MAX] Registering Interstitial callbacks"];
    __weak FGMaxAdsProvider *weakSelf = self;
    FGMaxFullscreenCallbacks *cb = [FGMaxFullscreenCallbacks new];
    cb.OnAdLoadedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnInterstitialLoadedEvent:u adInfo:i]; }); };
    cb.OnAdLoadFailedEvent = ^(NSString *u, FGMaxErrorInfo *e) { FGMaxEnqueue(^{ [weakSelf OnInterstitialLoadFailedEvent:u errorInfo:e]; }); };
    cb.OnAdDisplayedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnInterstitialDisplayedEvent:u adInfo:i]; }); };
    cb.OnAdClickedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnInterstitialClickedEvent:u adInfo:i]; }); };
    cb.OnAdHiddenEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnInterstitialHiddenEvent:u adInfo:i]; }); };
    cb.OnAdDisplayFailedEvent = ^(NSString *u, FGMaxErrorInfo *e, FGMaxAdInfo *i) {
        FGMaxEnqueue(^{ [weakSelf OnInterstitialAdFailedToDisplayEvent:u errorInfo:e adInfo:i]; });
    };
    cb.OnAdRevenuePaidEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnInterstitialAdRevenuePaidEvent:u adInfo:i]; }); };
    _sdk.InterstitialCallbacks = cb;
}

- (void)RegisterRewardedCallbacks {
    [FGLogHelper Log:@"[Ads MAX] Registering Rewarded callbacks"];
    __weak FGMaxAdsProvider *weakSelf = self;
    FGMaxRewardedCallbacks *cb = [FGMaxRewardedCallbacks new];
    cb.OnAdLoadedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnRewardedAdLoadedEvent:u adInfo:i]; }); };
    cb.OnAdLoadFailedEvent = ^(NSString *u, FGMaxErrorInfo *e) { FGMaxEnqueue(^{ [weakSelf OnRewardedAdLoadFailedEvent:u errorInfo:e]; }); };
    cb.OnAdDisplayedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnRewardedAdDisplayedEvent:u adInfo:i]; }); };
    cb.OnAdClickedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnRewardedAdClickedEvent:u adInfo:i]; }); };
    cb.OnAdRevenuePaidEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnRewardedAdRevenuePaidEvent:u adInfo:i]; }); };
    cb.OnAdHiddenEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnRewardedAdHiddenEvent:u adInfo:i]; }); };
    cb.OnAdDisplayFailedEvent = ^(NSString *u, FGMaxErrorInfo *e, FGMaxAdInfo *i) {
        FGMaxEnqueue(^{ [weakSelf OnRewardedAdFailedToDisplayEvent:u errorInfo:e adInfo:i]; });
    };
    cb.OnAdReceivedRewardEvent = ^(NSString *u, FGMaxReward *r, FGMaxAdInfo *i) {
        FGMaxEnqueue(^{ [weakSelf OnRewardedAdReceivedRewardEvent:u reward:r adInfo:i]; });
    };
    _sdk.RewardedCallbacks = cb;
}

- (void)RegisterBannerCallbacks {
    if (FGInternalData.IsRemoveAds) return;
    [FGLogHelper Log:@"[Ads MAX] Registering Banner callbacks"];
    __weak FGMaxAdsProvider *weakSelf = self;
    FGMaxAdViewCallbacks *cb = [FGMaxAdViewCallbacks new];
    cb.OnAdLoadedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnBannerAdLoadedEvent:u adInfo:i]; }); };
    cb.OnAdLoadFailedEvent = ^(NSString *u, FGMaxErrorInfo *e) { FGMaxEnqueue(^{ [weakSelf OnBannerAdLoadFailedEvent:u errorInfo:e]; }); };
    cb.OnAdClickedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnBannerAdClickedEvent:u adInfo:i]; }); };
    cb.OnAdRevenuePaidEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnBannerAdRevenuePaidEvent:u adInfo:i]; }); };
    _sdk.BannerCallbacks = cb;
}

- (void)RegisterAppOpenCallbacks {
    if (FGInternalData.IsRemoveAds) return;
    [FGLogHelper Log:@"[Ads MAX] Registering AppOpen callbacks"];
    __weak FGMaxAdsProvider *weakSelf = self;
    FGMaxFullscreenCallbacks *cb = [FGMaxFullscreenCallbacks new];
    cb.OnAdLoadedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnAppOpenLoadedEvent:u adInfo:i]; }); };
    cb.OnAdLoadFailedEvent = ^(NSString *u, FGMaxErrorInfo *e) { FGMaxEnqueue(^{ [weakSelf OnAppOpenLoadFailedEvent:u errorInfo:e]; }); };
    cb.OnAdDisplayedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnAppOpenDisplayedEvent:u adInfo:i]; }); };
    cb.OnAdClickedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnAppOpenClickedEvent:u adInfo:i]; }); };
    cb.OnAdHiddenEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnAppOpenHiddenEvent:u adInfo:i]; }); };
    cb.OnAdDisplayFailedEvent = ^(NSString *u, FGMaxErrorInfo *e, FGMaxAdInfo *i) {
        FGMaxEnqueue(^{ [weakSelf OnAppOpenAdFailedToDisplayEvent:u errorInfo:e adInfo:i]; });
    };
    cb.OnAdRevenuePaidEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnAppOpenAdRevenuePaidEvent:u adInfo:i]; }); };
    _sdk.AppOpenCallbacks = cb;
}

- (void)RegisterMRecCallbacks {
    if (FGInternalData.IsRemoveAds) return;
    [FGLogHelper Log:@"[Ads MAX] Registering MRec callbacks"];
    __weak FGMaxAdsProvider *weakSelf = self;
    FGMaxAdViewCallbacks *cb = [FGMaxAdViewCallbacks new];
    cb.OnAdLoadedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnMRecAdLoadedEvent:u adInfo:i]; }); };
    cb.OnAdLoadFailedEvent = ^(NSString *u, FGMaxErrorInfo *e) { FGMaxEnqueue(^{ [weakSelf OnMRecAdLoadFailedEvent:u errorInfo:e]; }); };
    cb.OnAdClickedEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnMRecAdClickedEvent:u adInfo:i]; }); };
    cb.OnAdRevenuePaidEvent = ^(NSString *u, FGMaxAdInfo *i) { FGMaxEnqueue(^{ [weakSelf OnMRecAdRevenuePaidEvent:u adInfo:i]; }); };
    _sdk.MRecCallbacks = cb;
}

// ── Interstitial callbacks ────────────────────────────────────────────────────────

- (void)OnInterstitialLoadedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    _interRetryCount = 0;
    _interLastLoadReason = nil;
    double loadSecs = FGMaxNow() - _interLoadStart;
    FG_LOG(@"[Ads MAX][Interstitial] Loaded | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.Interstitial adNetwork:(adInfo.NetworkName ?: @"unknown")
              location:_lastInterPlacement success:YES reason:@"success" value:loadSecs requestCount:_interRequestCount];
    FGEvent::InitEvent::OnInterInitComplete.invoke(YES);

    FGPublicEvent::Interstitial.Loaded.invoke(FGMaxToFGAdsInfo(adInfo, _lastInterPlacement));
}

- (void)OnInterstitialLoadFailedEvent:(NSString *)adUnitId errorInfo:(FGMaxErrorInfo *)errorInfo {
    _interLastLoadReason = [FGMaxError ClassifyAdError:errorInfo];
    double loadSecs = FGMaxNow() - _interLoadStart;
    FG_ERR(@"[Ads MAX][Interstitial] Load Failed | adUnit:%@ | code:%@ | msg:%@", adUnitId, [FGMaxError CodeName:errorInfo],
           errorInfo.Message ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.Interstitial adNetwork:@"unknown" location:_lastInterPlacement success:NO
                reason:_interLastLoadReason value:loadSecs requestCount:_interRequestCount];
    FGEvent::InitEvent::OnInterInitComplete.invoke(NO);
    FGPublicEvent::Interstitial.FailedToLoad.invoke(nil);

    // Fail tầng trên → xuống tầng dưới NGAY (cả waterfall chạy trong một nhịp); rơi hết tầng mới đếm giờ backoff, và
    // nhịp retry đó quay lại từ tầng cao nhất.
    // Quirk Unity 4.1.0 (giữ 100%, Q15): không so adUnitId của event với tầng đang thử.
    if (_interFloorIndex + 1 < _adsConfig.Interstitial.FloorCount) {
        _interFloorIndex++;
        [self LoadInterstitialFloor];
        return;
    }

    __weak FGMaxAdsProvider *weakSelf = self;
    [self RetryLoadAd:_interRetryCount loadAction:^{ [weakSelf LoadInterstitial]; } adFormat:@"Interstitial"];
    _interRetryCount++;
}

- (void)OnInterstitialDisplayedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    double displaySecs = FGMaxNow() - _interShowStart;
    FG_LOG(@"[Ads MAX][Interstitial] Displayed | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    [self LogAdDisplay:adUnitId adFormat:FGConstValue.Interstitial adNetwork:(adInfo.NetworkName ?: @"unknown")
              location:_lastInterPlacement success:YES reason:@"success" value:displaySecs];
    FGPublicEvent::Interstitial.Shown.invoke(FGMaxToFGAdsInfo(adInfo, _lastInterPlacement));
}

- (void)OnInterstitialClickedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    FG_LOG(@"[Ads MAX][Interstitial] Clicked | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    FGPublicEvent::Interstitial.Clicked.invoke(FGMaxToFGAdsInfo(adInfo, _lastInterPlacement));
}

- (void)OnInterstitialHiddenEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    double completedSecs = FGMaxNow() - _interShowStart;
    FG_LOG(@"[Ads MAX][Interstitial] Hidden | adUnit:%@", adUnitId);
    [self LogAdCompleted:adUnitId adFormat:FGConstValue.Interstitial adNetwork:(adInfo.NetworkName ?: @"unknown")
                location:_lastInterPlacement success:YES value:completedSecs];
    FGEvent::Ads::ResetAOAction.invoke();
    FGPublicEvent::Interstitial.Closed.invoke(FGMaxToFGAdsInfo(adInfo, _lastInterPlacement));
    // Quirk Unity 4.1.0 (giữ 100%): gọi RỒI mới xoá — game Show lại ngay trong callback thì callback mới bị xoá.
    void (^cb)(void) = _OnInterstitialComplete;
    if (cb) cb();
    _OnInterstitialComplete = nil;
    _interstitialParams = nil;
    [self LoadInterstitial];
}

- (void)OnInterstitialAdFailedToDisplayEvent:(NSString *)adUnitId errorInfo:(FGMaxErrorInfo *)errorInfo adInfo:(FGMaxAdInfo *)adInfo {
    double displaySecs = FGMaxNow() - _interShowStart;
    FG_ERR(@"[Ads MAX][Interstitial] Display Failed | adUnit:%@ | code:%@ | msg:%@", adUnitId, [FGMaxError CodeName:errorInfo],
           errorInfo.Message ?: @"");
    [self LogAdDisplay:adUnitId adFormat:FGConstValue.Interstitial adNetwork:(adInfo.NetworkName ?: @"unknown")
              location:_lastInterPlacement success:NO reason:[FGMaxError ClassifyDisplayError:errorInfo] value:displaySecs];
    // Nhánh fail PHẢI nhả cờ như nhánh Hidden: Show đã đặt openAppAction = Ads, không có Hidden nào tới nữa → bỏ qua là
    // cờ kẹt Ads cả phiên, mọi AppOpen sau đó bị bỏ.
    FGEvent::Ads::ResetAOAction.invoke();

    FGPublicEvent::Interstitial.FailedToShow.invoke(FGMaxToFGAdsInfo(adInfo, _lastInterPlacement));

    void (^cb)(void) = _OnInterstitialComplete;
    if (cb) cb();
    _OnInterstitialComplete = nil;
    _interstitialParams = nil;
    _lastInterPlacement = nil;

    [self LoadInterstitial];
}

- (void)OnInterstitialAdRevenuePaidEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    NSString *network = adInfo.NetworkName ?: @"unknown";
    // QA: log giá trị thô để phân biệt "event không bắn" với "revenue quá nhỏ".
    FG_LOG(@"[Ads MAX][Interstitial] Revenue Paid | adUnit:%@ | network:%@ | revenue(raw):%@ | revenue(rounded):%@", adUnitId,
           network, FGMaxF10(adInfo.Revenue), [FGCSharpFormat FormatDouble:adInfo.Revenue]);

    [FGSDKIOS RecordFirstInterEcpm:adInfo.Revenue];

    NSMutableDictionary<NSString *, id> *param =
        FGMaxBuildImpression(FGConstValue.Interstitial, [self FloorOf:adUnitId], network, adInfo.Revenue, adUnitId);

    [FGSDKIOS LogEvent:FGConstValue.AdImpression parameters:param provider:ProviderTypeFirebase];

    [FGAdEventLogger afIntersDisplayed];
    [self LogAppsFlyerAdRevenue:adInfo adType:FGConstValue.Interstitial logFormat:FGConstValue.Interstitial adUnitId:adUnitId
                        network:network];

    // Quirk Unity 4.1.0 (giữ 100%): ghi tiếp vào CHÍNH dict đã đưa cho ad_impression.
    FGMaxMergeRevenueParams(param, _lastInterPlacement, _interstitialParams);

    [FGSDKIOS LogEvent:FGConstValue.AdRevenue parameters:param provider:ProviderTypeFirebase];
}

// ── Rewarded callbacks ──────────────────────────────────────────────────────────

- (void)OnRewardedAdLoadedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    _rewardRetryCount = 0;
    _rewardLastLoadReason = nil;
    double loadSecs = FGMaxNow() - _rewardLoadStart;
    FG_LOG(@"[Ads MAX][Rewarded] Loaded | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.Reward adNetwork:(adInfo.NetworkName ?: @"unknown")
              location:_lastRewardPlacement success:YES reason:@"success" value:loadSecs requestCount:_rewardRequestCount];
    FGEvent::InitEvent::OnRewardInitComplete.invoke(YES);
    FGPublicEvent::Rewarded.Loaded.invoke(FGMaxToFGAdsInfo(adInfo, _lastRewardPlacement));
}

- (void)OnRewardedAdLoadFailedEvent:(NSString *)adUnitId errorInfo:(FGMaxErrorInfo *)errorInfo {
    _rewardLastLoadReason = [FGMaxError ClassifyAdError:errorInfo];
    double loadSecs = FGMaxNow() - _rewardLoadStart;
    FG_ERR(@"[Ads MAX][Rewarded] Load Failed | adUnit:%@ | code:%@ | msg:%@", adUnitId, [FGMaxError CodeName:errorInfo],
           errorInfo.Message ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.Reward adNetwork:@"unknown" location:_lastRewardPlacement success:NO
                reason:_rewardLastLoadReason value:loadSecs requestCount:_rewardRequestCount];
    FGEvent::InitEvent::OnRewardInitComplete.invoke(NO);
    FGPublicEvent::Rewarded.FailedToLoad.invoke(nil);
    // Cùng luật với nhánh fail của Interstitial.
    if (_rewardFloorIndex + 1 < _adsConfig.Rewarded.FloorCount) {
        _rewardFloorIndex++;
        [self LoadRewardedFloor];
        return;
    }

    __weak FGMaxAdsProvider *weakSelf = self;
    [self RetryLoadAd:_rewardRetryCount loadAction:^{ [weakSelf LoadRewarded]; } adFormat:@"Rewarded"];
    _rewardRetryCount++;
}

- (void)OnRewardedAdDisplayedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    double displaySecs = FGMaxNow() - _rewardShowStart;
    FG_LOG(@"[Ads MAX][Rewarded] Displayed | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    [self LogAdDisplay:adUnitId adFormat:FGConstValue.Reward adNetwork:(adInfo.NetworkName ?: @"unknown")
              location:_lastRewardPlacement success:YES reason:@"success" value:displaySecs];
    FGPublicEvent::Rewarded.Shown.invoke(FGMaxToFGAdsInfo(adInfo, _lastRewardPlacement));
}

- (void)OnRewardedAdClickedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    FG_LOG(@"[Ads MAX][Rewarded] Clicked | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    FGPublicEvent::Rewarded.Clicked.invoke(FGMaxToFGAdsInfo(adInfo, _lastRewardPlacement));
}

- (void)OnRewardedAdRevenuePaidEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    NSString *network = adInfo.NetworkName ?: @"unknown";
    FG_LOG(@"[Ads MAX][Rewarded] Revenue Paid | adUnit:%@ | network:%@ | revenue(raw):%@ | revenue(rounded):%@", adUnitId, network,
           FGMaxF10(adInfo.Revenue), [FGCSharpFormat FormatDouble:adInfo.Revenue]);

    [FGSDKIOS RecordFirstRewardEcpm:adInfo.Revenue];

    NSMutableDictionary<NSString *, id> *param =
        FGMaxBuildImpression(FGConstValue.Reward, [self FloorOf:adUnitId], network, adInfo.Revenue, nil);
    [FGSDKIOS LogEvent:FGConstValue.AdImpression parameters:param provider:ProviderTypeFirebase];

    [FGAdEventLogger afRewardedDisplayed];
    [self LogAppsFlyerAdRevenue:adInfo adType:FGConstValue.Reward logFormat:FGConstValue.Reward adUnitId:adUnitId network:network];

    FGMaxMergeRevenueParams(param, _lastRewardPlacement, _rewardedParams);

    [FGSDKIOS LogEvent:FGConstValue.AdRevenue parameters:param provider:ProviderTypeFirebase];
}

- (void)OnRewardedAdHiddenEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    double completedSecs = FGMaxNow() - _rewardShowStart;
    FG_LOG(@"[Ads MAX][Rewarded] Hidden | %@", adUnitId);
    [self LogAdCompleted:adUnitId adFormat:FGConstValue.Reward adNetwork:(adInfo.NetworkName ?: @"unknown")
                location:_lastRewardPlacement success:_rewardGranted value:completedSecs];
    FGPublicEvent::Rewarded.Closed.invoke(FGMaxToFGAdsInfo(adInfo, _lastRewardPlacement));
    FGEvent::Ads::ResetAOAction.invoke();
    if (_OnRewardComplete != nil) {
        // Quirk Unity 4.1.0 (giữ 100%, Q22): network trả thưởng SAU Hidden → user_closed bắn trước, thưởng bị nuốt.
        FG_WARN(@"[Ads MAX][Rewarded] User exited without completing reward | adUnit:%@", adUnitId);
        if (_OnRewardFailed) _OnRewardFailed(@"User closed ad before reward");
        _OnRewardComplete = nil;
        [self FireRewardFailed:@"user_closed"];
    }

    // Quirk Unity 4.1.0 (giữ 100%): các dòng dưới chạy SAU callback game — game Show lại ngay trong onFailed thì
    // onFailed/params/placement của lời gọi mới bị xoá ở đây.
    _onRewardFailedCb = nil;
    _rewardGranted = NO;
    _rewardedParams = nil;
    _lastRewardPlacement = nil;
    [self LoadRewarded];
}

- (void)OnRewardedAdFailedToDisplayEvent:(NSString *)adUnitId errorInfo:(FGMaxErrorInfo *)errorInfo adInfo:(FGMaxAdInfo *)adInfo {
    double displaySecs = FGMaxNow() - _rewardShowStart;
    FG_ERR(@"[Ads MAX][Rewarded] Display Failed | adUnit:%@ | code:%@ | msg:%@", adUnitId, [FGMaxError CodeName:errorInfo],
           errorInfo.Message ?: @"");
    [self LogAdDisplay:adUnitId adFormat:FGConstValue.Reward adNetwork:(adInfo.NetworkName ?: @"unknown")
              location:_lastRewardPlacement success:NO reason:[FGMaxError ClassifyDisplayError:errorInfo] value:displaySecs];
    FGEvent::Ads::ResetAOAction.invoke(); // như nhánh fail của Interstitial
    FGPublicEvent::Rewarded.FailedToShow.invoke(FGMaxToFGAdsInfo(adInfo, _lastRewardPlacement));

    if (_OnRewardFailed) _OnRewardFailed([@"Display failed: " stringByAppendingString:(errorInfo.Message ?: @"")]);
    _OnRewardComplete = nil;
    [self FireRewardFailed:@"display_failed"];
    _rewardedParams = nil;
    _lastRewardPlacement = nil;

    [self LoadRewarded];
}

- (void)OnRewardedAdReceivedRewardEvent:(NSString *)adUnitId reward:(FGMaxReward *)reward adInfo:(FGMaxAdInfo *)adInfo {
    _rewardGranted = YES;
    FG_LOG(@"[Ads MAX][Rewarded] Reward Granted | adUnit:%@ | reward:%ld %@", adUnitId, (long)reward.Amount, reward.Label ?: @"");
    FGPublicEvent::Rewarded.Completed.invoke(FGMaxToFGAdsInfo(adInfo, _lastRewardPlacement));
    void (^cb)(void) = _OnRewardComplete;
    if (cb) cb();
    _OnRewardComplete = nil;
}

// ── Banner callbacks ────────────────────────────────────────────────────────────

- (void)OnBannerAdLoadedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    _bannerRetryCount = 0;
    _bannerLastLoadReason = nil;
    double loadSecs = FGMaxNow() - _bannerLoadStart;
    FG_LOG(@"[Ads MAX][Banner] Loaded | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.Banner adNetwork:(adInfo.NetworkName ?: @"unknown") location:_lastBNPlacement
               success:YES reason:@"success" value:loadSecs requestCount:0];
    _isBannerLoaded = true;
    // KHÔNG tự ShowBanner: slot banner dùng chung, chỉ orchestrator quyết provider nào chiếm.
    _onBannerLoaded.invoke();
    FGEvent::InitEvent::OnBannerInitComplete.invoke(YES);
    FGPublicEvent::Banner.Loaded.invoke(FGMaxToFGAdsInfo(adInfo, _lastBNPlacement));
}

- (void)OnBannerAdLoadFailedEvent:(NSString *)adUnitId errorInfo:(FGMaxErrorInfo *)errorInfo {
    _bannerLastLoadReason = [FGMaxError ClassifyAdError:errorInfo];
    double loadSecs = FGMaxNow() - _bannerLoadStart;
    FG_ERR(@"[Ads MAX][Banner] Load Failed | adUnit:%@ | code:%@ | msg:%@", adUnitId, [FGMaxError CodeName:errorInfo],
           errorInfo.Message ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.Banner adNetwork:@"unknown" location:_lastBNPlacement success:NO
                reason:_bannerLastLoadReason value:loadSecs requestCount:0];
    FGEvent::InitEvent::OnBannerInitComplete.invoke(NO);
    FGPublicEvent::Banner.FailedToLoad.invoke(nil);

    _isBannerLoaded = false;
    _isBannerShowing = NO;

    // Quirk Unity 4.1.0 (giữ 100%, Q12): retry đi qua LoadBanner → CreateBanner lại cùng id (view bị ẩn rồi nạp lại).
    __weak FGMaxAdsProvider *weakSelf = self;
    [self RetryLoadAd:_bannerRetryCount loadAction:^{ [weakSelf LoadBanner]; } adFormat:@"Banner"];
    _bannerRetryCount++;
}

- (void)OnBannerAdClickedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    FG_LOG(@"[Ads MAX][Banner] Clicked | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    FGPublicEvent::Banner.Clicked.invoke(FGMaxToFGAdsInfo(adInfo, _lastBNPlacement));
}

- (void)OnBannerAdRevenuePaidEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    NSString *network = adInfo.NetworkName ?: @"unknown";
    FG_LOG(@"[Ads MAX][Banner] Revenue Paid | adUnit:%@ | network:%@ | revenue(raw):%@ | revenue(rounded):%@", adUnitId, network,
           FGMaxF10(adInfo.Revenue), [FGCSharpFormat FormatDouble:adInfo.Revenue]);
    FGPublicEvent::Banner.RevenuePaid.invoke(FGMaxToFGAdsInfo(adInfo, _lastBNPlacement));

    NSMutableDictionary<NSString *, id> *param =
        FGMaxBuildImpression(FGConstValue.Banner, [self FloorOf:adUnitId], network, adInfo.Revenue, nil);

    [FGSDKIOS LogEvent:FGConstValue.AdImpression parameters:param provider:ProviderTypeFirebase];

    [self LogAppsFlyerAdRevenue:adInfo adType:FGConstValue.Banner logFormat:FGConstValue.Banner adUnitId:adUnitId network:network];

    FGMaxMergeRevenueParams(param, _lastBNPlacement, _BNParams);

    [FGSDKIOS LogEvent:FGConstValue.AdRevenue parameters:param provider:ProviderTypeFirebase];
}

// ── App Open callbacks ──────────────────────────────────────────────────────────

- (void)OnAppOpenLoadedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    _appOpenRetryCount = 0;
    _appOpenLastLoadReason = nil;
    double loadSecs = FGMaxNow() - _appOpenLoadStart;
    FG_LOG(@"[Ads MAX][AppOpen] Loaded | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.AppOpen adNetwork:(adInfo.NetworkName ?: @"unknown") location:_lastAOPlacement
               success:YES reason:@"success" value:loadSecs requestCount:_appOpenRequestCount];
    FGEvent::InitEvent::OnAppOpenInitComplete.invoke(YES);
    FGPublicEvent::AppOpen.Loaded.invoke(FGMaxToFGAdsInfo(adInfo, _lastAOPlacement));
}

- (void)OnAppOpenLoadFailedEvent:(NSString *)adUnitId errorInfo:(FGMaxErrorInfo *)errorInfo {
    _appOpenLastLoadReason = [FGMaxError ClassifyAdError:errorInfo];
    double loadSecs = FGMaxNow() - _appOpenLoadStart;
    FG_ERR(@"[Ads MAX][AppOpen] Load Failed | adUnit:%@ | code:%@ | msg:%@", adUnitId, [FGMaxError CodeName:errorInfo],
           errorInfo.Message ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.AppOpen adNetwork:@"unknown" location:_lastAOPlacement success:NO
                reason:_appOpenLastLoadReason value:loadSecs requestCount:_appOpenRequestCount];
    FGEvent::InitEvent::OnAppOpenInitComplete.invoke(NO);
    FGPublicEvent::AppOpen.FailedToLoad.invoke(nil);

    __weak FGMaxAdsProvider *weakSelf = self;
    [self RetryLoadAd:_appOpenRetryCount loadAction:^{ [weakSelf LoadAppOpen]; } adFormat:@"AppOpen"];
    _appOpenRetryCount++;
}

- (void)OnAppOpenDisplayedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    double displaySecs = FGMaxNow() - _appOpenShowStart;
    FG_LOG(@"[Ads MAX][AppOpen] Displayed | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    [self LogAdDisplay:adUnitId adFormat:FGConstValue.AppOpen adNetwork:(adInfo.NetworkName ?: @"unknown") location:_lastAOPlacement
               success:YES reason:@"success" value:displaySecs];
    FGPublicEvent::AppOpen.Shown.invoke(FGMaxToFGAdsInfo(adInfo, _lastAOPlacement));
}

- (void)OnAppOpenClickedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    FG_LOG(@"[Ads MAX][AppOpen] Clicked | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    FGPublicEvent::AppOpen.Clicked.invoke(FGMaxToFGAdsInfo(adInfo, _lastAOPlacement));
}

- (void)OnAppOpenHiddenEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    double completedSecs = FGMaxNow() - _appOpenShowStart;
    FG_LOG(@"[Ads MAX][AppOpen] Hidden | adUnit:%@", adUnitId);
    [self LogAdCompleted:adUnitId adFormat:FGConstValue.AppOpen adNetwork:(adInfo.NetworkName ?: @"unknown")
                location:_lastAOPlacement success:YES value:completedSecs];
    FGPublicEvent::AppOpen.Closed.invoke(FGMaxToFGAdsInfo(adInfo, _lastAOPlacement));
    FGEvent::Ads::ResetAOAction.invoke();
    [self LoadAppOpen];
}

- (void)OnAppOpenAdFailedToDisplayEvent:(NSString *)adUnitId errorInfo:(FGMaxErrorInfo *)errorInfo adInfo:(FGMaxAdInfo *)adInfo {
    double displaySecs = FGMaxNow() - _appOpenShowStart;
    FG_ERR(@"[Ads MAX][AppOpen] Display Failed | adUnit:%@ | code:%@ | msg:%@", adUnitId, [FGMaxError CodeName:errorInfo],
           errorInfo.Message ?: @"");
    [self LogAdDisplay:adUnitId adFormat:FGConstValue.AppOpen adNetwork:(adInfo.NetworkName ?: @"unknown") location:_lastAOPlacement
               success:NO reason:[FGMaxError ClassifyDisplayError:errorInfo] value:displaySecs];
    FGEvent::Ads::ResetAOAction.invoke(); // ShowAppOpen đặt cờ = AO, fail thì phải nhả
    FGPublicEvent::AppOpen.FailedToShow.invoke(FGMaxToFGAdsInfo(adInfo, _lastAOPlacement));

    [self LoadAppOpen];
}

- (void)OnAppOpenAdRevenuePaidEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    NSString *network = adInfo.NetworkName ?: @"unknown";
    FG_LOG(@"[Ads MAX][AppOpen] Revenue Paid | adUnit:%@ | network:%@ | revenue(raw):%@ | revenue(rounded):%@", adUnitId, network,
           FGMaxF10(adInfo.Revenue), [FGCSharpFormat FormatDouble:adInfo.Revenue]);

    NSMutableDictionary<NSString *, id> *param =
        FGMaxBuildImpression(FGConstValue.AppOpen, [self FloorOf:adUnitId], network, adInfo.Revenue, nil);

    [FGSDKIOS LogEvent:FGConstValue.AdImpression parameters:param provider:ProviderTypeFirebase];
    // AppsFlyer `ad_type` của AppOpen là literal "AppOpen" (khác `ad_format` "app_open" của Firebase) — y Unity.
    [self LogAppsFlyerAdRevenue:adInfo adType:@"AppOpen" logFormat:FGConstValue.AppOpen adUnitId:adUnitId network:network];

    FGMaxMergeRevenueParams(param, _lastAOPlacement, _AOParams);

    [FGSDKIOS LogEvent:FGConstValue.AdRevenue parameters:param provider:ProviderTypeFirebase];
}

// ── MRec callbacks ──────────────────────────────────────────────────────────────

- (void)OnMRecAdLoadedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    _mrecRetryCount = 0;
    _mrecLastLoadReason = nil;
    double loadSecs = FGMaxNow() - _mrecLoadStart;
    FG_LOG(@"[Ads MAX][MRec] Loaded | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.Mrec adNetwork:(adInfo.NetworkName ?: @"unknown") location:_lastMRECPlacement
               success:YES reason:@"success" value:loadSecs requestCount:0];
    _mrecAdLoaded = true;
    FGPublicEvent::MRec.Loaded.invoke(FGMaxToFGAdsInfo(adInfo, _lastMRECPlacement));
}

- (void)OnMRecAdLoadFailedEvent:(NSString *)adUnitId errorInfo:(FGMaxErrorInfo *)errorInfo {
    _mrecLastLoadReason = [FGMaxError ClassifyAdError:errorInfo];
    double loadSecs = FGMaxNow() - _mrecLoadStart;
    FG_ERR(@"[Ads MAX][MRec] Load Failed | adUnit:%@ | code:%@ | msg:%@", adUnitId, [FGMaxError CodeName:errorInfo],
           errorInfo.Message ?: @"");
    [self LogAdRequest:adUnitId adFormat:FGConstValue.Mrec adNetwork:@"unknown" location:_lastMRECPlacement success:NO
                reason:_mrecLastLoadReason value:loadSecs requestCount:0];
    FGPublicEvent::MRec.FailedToLoad.invoke(nil);

    _mrecAdLoaded = false;
    // Quirk Unity 4.1.0 (giữ 100%): retry gọi LoadMRec nhưng `_mrecCreated` đã YES → không làm gì (MAX tự refresh).
    __weak FGMaxAdsProvider *weakSelf = self;
    [self RetryLoadAd:_mrecRetryCount loadAction:^{ [weakSelf LoadMRec]; } adFormat:@"MRec"];
    _mrecRetryCount++;
}

- (void)OnMRecAdClickedEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    FG_LOG(@"[Ads MAX][MRec] Clicked | adUnit:%@ | network:%@", adUnitId, adInfo.NetworkName ?: @"");
    FGPublicEvent::MRec.Clicked.invoke(FGMaxToFGAdsInfo(adInfo, _lastMRECPlacement));
}

- (void)OnMRecAdRevenuePaidEvent:(NSString *)adUnitId adInfo:(FGMaxAdInfo *)adInfo {
    NSString *network = adInfo.NetworkName ?: @"unknown";
    FG_LOG(@"[Ads MAX][MRec] Revenue Paid | adUnit:%@ | network:%@ | revenue:%@", adUnitId, network,
           [FGCSharpFormat FormatDouble:adInfo.Revenue]);
    FGPublicEvent::MRec.RevenuePaid.invoke(FGMaxToFGAdsInfo(adInfo, _lastMRECPlacement));

    NSMutableDictionary<NSString *, id> *param =
        FGMaxBuildImpression(FGConstValue.Mrec, [self FloorOf:adUnitId], network, adInfo.Revenue, nil);
    [FGSDKIOS LogEvent:FGConstValue.AdImpression parameters:param provider:ProviderTypeFirebase];

    [self LogAppsFlyerAdRevenue:adInfo adType:FGConstValue.Mrec logFormat:FGConstValue.Mrec adUnitId:adUnitId network:network];
    FGMaxMergeRevenueParams(param, _lastMRECPlacement, _MRECParams);

    [FGSDKIOS LogEvent:FGConstValue.AdRevenue parameters:param provider:ProviderTypeFirebase];
}

/// `AppsFlyer.logAdRevenue(new AFAdRevenueData(NetworkName, ApplovinMax, "USD", Revenue), {ad_type, ad_unit})` + log.
- (void)LogAppsFlyerAdRevenue:(FGMaxAdInfo *)adInfo adType:(NSString *)adType logFormat:(NSString *)logFormat
                     adUnitId:(NSString *)adUnitId network:(NSString *)network {
    [FGAdEventLogger logAdRevenue:(adInfo.NetworkName ?: @"") isAdmob:NO currency:@"USD" revenue:adInfo.Revenue format:adType
                           adUnit:adUnitId];
    FG_TLOG(@"[Appsflyer] logAdRevenue called for %@ | adUnit:%@ | network:%@ | revenue:%@", logFormat, adUnitId, network,
            [FGCSharpFormat FormatDouble:adInfo.Revenue]);
}

// ── Interstitial ────────────────────────────────────────────────────────────────

- (void)LoadInterstitial {
    if (FGInternalData.IsRemoveAds) return;
    if (!_isInitialized || !_adsConfig.Interstitial.Enabled) return;
    if ([self IsInterstitialReady]) return;

    // Điểm vào DUY NHẤT của waterfall (auto-load, nạp lại sau khi đóng, retry) → luôn bắt đầu từ tầng cao nhất.
    _interFloorIndex = 0;
    [self LoadInterstitialFloor];
}

/// Nạp đúng tầng đang đứng; tầng thiếu id bước qua ngay (không gửi request rỗng chờ MAX báo lỗi).
- (void)LoadInterstitialFloor {
    FGMaxAdUnit *unit = _adsConfig.Interstitial;

    while (_interFloorIndex < unit.FloorCount) {
        FGMaxFloor *floor = [unit FloorAt:_interFloorIndex];
        if (floor != nil && floor.Id.length > 0) {
            _interRequestCount++;
            FG_LOG(@"[MAX] Loading Interstitial | floor:%@ (%ld/%ld) | id:%@", floor.Name, (long)(_interFloorIndex + 1),
                   (long)unit.FloorCount, floor.Id);
            FGPublicEvent::Interstitial.Request.invoke(floor.Id);
            _interLoadStart = FGMaxNow();
            [_sdk LoadInterstitial:floor.Id];
            return;
        }

        _interFloorIndex++;
    }

    [FGLogHelper Warning:@"[Ads MAX][Interstitial] Không tầng nào còn id hợp lệ để nạp."];
}

/// Tầng CAO NHẤT đang có hàng (duyệt từ đầu danh sách), hoặc nil.
- (nullable FGMaxFloor *)ReadyInterstitialFloor {
    for (FGMaxFloor *floor in _adsConfig.Interstitial.Floors) {
        if (floor.Id.length > 0 && [_sdk IsInterstitialReady:floor.Id]) return floor;
    }
    return nil;
}

- (void)ShowInterstitial:(NSString *)placement
                playMode:(NSString *)playMode
            currentLevel:(double)currentLevel
              parameters:(FGParams)parameters
    onInterstitialClosed:(void (^)(void))onInterstitialClosed {
    _lastPlayMode = [playMode copy];
    _lastLevel = currentLevel;

    if (FGInternalData.IsRemoveAds) {
        if (onInterstitialClosed) onInterstitialClosed();
        return;
    }

    if (!_isInitialized) {
        if (onInterstitialClosed) onInterstitialClosed();
        return;
    }
    FGMaxFloor *readyFloor = [self ReadyInterstitialFloor];
    if (readyFloor == nil) {
        FG_WARN(@"[Ads MAX][Interstitial] Not ready | placement:%@", placement ?: @"");
        // Quirk Unity 4.1.0 (giữ 100%, Q5): orchestrator kiểm ready trước nên nhánh này gần như không tới.
        if (_interRetryCount >= FGMaxRetry.MaxRetryAttempts) {
            _interRetryCount = 0;
            [self LoadInterstitial];
        }
        if (onInterstitialClosed) onInterstitialClosed();
        return;
    }
    FGAds.openAppAction = OpenAppActionAds;
    _interShowStart = FGMaxNow();
    _OnInterstitialComplete = [onInterstitialClosed copy];
    _lastInterPlacement = [placement copy];
    _interstitialParams = FGMaxWriteShowParams(parameters, playMode, currentLevel);
    FG_LOG(@"[Ads MAX][Interstitial] Show | floor:%@ | id:%@ | placement:%@", readyFloor.Name, readyFloor.Id, placement ?: @"");
    [_sdk ShowInterstitial:readyFloor.Id];
}

- (BOOL)IsInterstitialReady {
    if (FGInternalData.IsRemoveAds) return NO;
    if (!_isInitialized) return NO;

    return [self ReadyInterstitialFloor] != nil;
}

// ── Rewarded (không gác IsRemoveAds) ─────────────────────────────────────────────

- (void)LoadRewarded {
    if (!_isInitialized || !_adsConfig.Rewarded.Enabled) return;
    if ([self IsRewardedReady]) return;

    _rewardFloorIndex = 0;
    [self LoadRewardedFloor];
}

- (void)LoadRewardedFloor {
    FGMaxAdUnit *unit = _adsConfig.Rewarded;

    while (_rewardFloorIndex < unit.FloorCount) {
        FGMaxFloor *floor = [unit FloorAt:_rewardFloorIndex];
        if (floor != nil && floor.Id.length > 0) {
            _rewardRequestCount++;
            FG_LOG(@"[MAX] Loading Rewarded | floor:%@ (%ld/%ld) | id:%@", floor.Name, (long)(_rewardFloorIndex + 1),
                   (long)unit.FloorCount, floor.Id);
            FGPublicEvent::Rewarded.Request.invoke(floor.Id);
            _rewardLoadStart = FGMaxNow();
            [_sdk LoadRewardedAd:floor.Id];
            return;
        }

        _rewardFloorIndex++;
    }

    [FGLogHelper Warning:@"[Ads MAX][Rewarded] Không tầng nào còn id hợp lệ để nạp."];
}

- (nullable FGMaxFloor *)ReadyRewardedFloor {
    for (FGMaxFloor *floor in _adsConfig.Rewarded.Floors) {
        if (floor.Id.length > 0 && [_sdk IsRewardedAdReady:floor.Id]) return floor;
    }
    return nil;
}

- (void)ShowRewarded:(NSString *)placement
            playMode:(NSString *)playMode
        currentLevel:(double)currentLevel
          onRewarded:(void (^)(void))onRewarded
          parameters:(FGParams)parameters
            onFailed:(void (^)(NSString *))onFailed {
    _lastPlayMode = [playMode copy];
    _lastLevel = currentLevel;

    if (!_isInitialized) {
        if (onFailed) onFailed(@"sdk_not_ready");
        return;
    }
    FGMaxFloor *readyFloor = [self ReadyRewardedFloor];
    if (readyFloor == nil) {
        FG_WARN(@"[Ads MAX][Rewarded] Not ready | placement:%@", placement ?: @"");
        if (_rewardRetryCount >= FGMaxRetry.MaxRetryAttempts) {
            _rewardRetryCount = 0;
            [self LoadRewarded];
        }
        if (_OnRewardFailed) _OnRewardFailed(@"Ad not ready");
        if (onFailed) onFailed(@"not_ready");
        return;
    }
    // Chặn AppOpen bật lúc đóng rewarded (nhả ở Hidden / display-fail).
    FGAds.openAppAction = OpenAppActionAds;
    _rewardShowStart = FGMaxNow();
    _OnRewardComplete = [onRewarded copy];
    _onRewardFailedCb = [onFailed copy];
    _lastRewardPlacement = [placement copy];
    _rewardedParams = FGMaxWriteShowParams(parameters, playMode, currentLevel);
    FG_LOG(@"[Ads MAX][Rewarded] Show | floor:%@ | id:%@ | placement:%@", readyFloor.Name, readyFloor.Id, placement ?: @"");
    [_sdk ShowRewardedAd:readyFloor.Id];
}

- (BOOL)IsRewardedReady {
    if (!_isInitialized) return NO;

    return [self ReadyRewardedFloor] != nil;
}

// ── Banner ──────────────────────────────────────────────────────────────────────

- (void)ShowBanner:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel parameters:(FGParams)parameters {
    if (FGInternalData.IsRemoveAds) return;

    // Quirk Unity 4.1.0 (giữ 100%, Q11): ghi TRƯỚC khi kiểm init/đã load → auto-show (playMode nil) làm play_mode mọi
    // event sau = null.
    _lastPlayMode = [playMode copy];
    _lastLevel = currentLevel;

    if (!_isInitialized || _isBannerShowing) return;
    if (!_isBannerLoaded) return;

    _isBannerShowing = YES;
    _lastBNPlacement = [placement copy];
    _BNParams = FGMaxWriteShowParams(parameters, playMode, currentLevel);

    NSString *bannerId = _adsConfig.Banner.Id;
    FG_LOG(@"[MAX] Showing Banner Ad... | id: %@", bannerId);
    FGPublicEvent::Banner.Shown.invoke(nil);
    [_sdk ShowBanner:bannerId];
}

- (BOOL)IsBannerReady {
    if (FGInternalData.IsRemoveAds) return NO;
    return _isInitialized && _isBannerLoaded && _adsConfig.Banner.Id.length > 0;
}

- (void)HideBanner {
    if (!_isInitialized || !_isBannerCreated) return;

    // Ẩn VÔ ĐIỀU KIỆN: orchestrator gọi trên MỌI provider để giữ "tối đa một banner"; cờ chỉ quyết có bắn Hidden.
    if (_isBannerShowing) {
        _isBannerShowing = NO;
        FGPublicEvent::Banner.Hidden.invoke(nil);
    }

    [_sdk HideBanner:_adsConfig.Banner.Id];
}

- (void)LoadBanner {
    if (FGInternalData.IsRemoveAds) return;
    if (!_isInitialized || !_adsConfig.Banner.Enabled) return;

    NSString *bannerId = _adsConfig.Banner.Id;

    FG_LOG(@"[MAX] Creating Banner Ad ID : %@...", bannerId);
    FGPublicEvent::Banner.Request.invoke(_adsConfig.Banner.Id);
    _bannerLoadStart = FGMaxNow();
    [_sdk CreateBanner:bannerId position:FGMaxToMaxBannerPosition(_adsConfig.BannerPosition)];
    BOOL adaptiveBanner = _adsConfig.AdaptiveBanner;
    [_sdk SetBannerExtraParameter:bannerId key:@"adaptive_banner" value:(adaptiveBanner ? @"true" : @"false")];
    FG_LOG(@"[MAX] SetBannerExtraParameter adaptive_banner = %@ | banner:%@", FGMaxCsBool(adaptiveBanner), bannerId);
    _isBannerCreated = YES;
}

// ── App Open ────────────────────────────────────────────────────────────────────

- (void)LoadAppOpen {
    if (FGInternalData.IsRemoveAds) return;
    if (!_isInitialized || !_adsConfig.AppOpen.Enabled) return;
    if ([self IsAppOpenReady]) return;

    _appOpenRequestCount++;
    FG_LOG(@"[MAX] Loading AppOpen Ad ID : %@...", _adsConfig.AppOpen.Id);
    FGPublicEvent::AppOpen.Request.invoke(_adsConfig.AppOpen.Id);
    _appOpenLoadStart = FGMaxNow();
    [_sdk LoadAppOpenAd:_adsConfig.AppOpen.Id];
}

- (void)ShowAppOpen:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel parameters:(FGParams)parameters {
    if (FGInternalData.IsRemoveAds) return;

    _lastPlayMode = [playMode copy];
    _lastLevel = currentLevel;

    if (!_isInitialized) return;

    if (FGAds.openAppAction != OpenAppActionNONE) {
        OpenAppAction prevAction = FGAds.openAppAction;

        if (prevAction == OpenAppActionAds && _showAOAfterAds) {
            // Quirk Unity 4.1.0 (giữ 100%): nhánh "AO sau Ads" không kiểm ready (orchestrator đã kiểm).
            FGAds.openAppAction = OpenAppActionAO;
            _appOpenShowStart = FGMaxNow();
            _lastAOPlacement = [placement copy];
            _AOParams = FGMaxWriteShowParams(parameters, playMode, currentLevel);
            [_sdk ShowAppOpenAd:_adsConfig.AppOpen.Id];

            FG_LOG(@"[Ads MAX][AppOpen] Show AO after Ads, placement=%@", placement ?: @"");
            return;
        }

        FG_LOG(@"[Ads MAX][AppOpen] Ignore AppOpen, current action=%@", FGMaxOpenAppActionName(prevAction));
        return;
    }

    if (![self IsAppOpenReady]) {
        FG_WARN(@"[Ads MAX][AppOpen] Not ready | placement:%@", placement ?: @"");
        if (_appOpenRetryCount >= FGMaxRetry.MaxRetryAttempts) {
            _appOpenRetryCount = 0;
            [self LoadAppOpen];
        }
        return;
    }

    FGAds.openAppAction = OpenAppActionAO;
    _appOpenShowStart = FGMaxNow();
    _lastAOPlacement = [placement copy];
    _AOParams = FGMaxWriteShowParams(parameters, playMode, currentLevel);
    [_sdk ShowAppOpenAd:_adsConfig.AppOpen.Id];
}

- (BOOL)IsAppOpenReady {
    if (FGInternalData.IsRemoveAds) return NO;
    if (!_isInitialized) return NO;

    NSString *adUnitId = _adsConfig.AppOpen.Id;
    return adUnitId.length > 0 && [_sdk IsAppOpenAdReady:adUnitId];
}

// ── MRec ────────────────────────────────────────────────────────────────────────

- (void)LoadMRec {
    if (FGInternalData.IsRemoveAds) return;
    if (!_isInitialized || !_adsConfig.MRec.Enabled) return;

    NSString *adUnitId = _adsConfig.MRec.Id;
    if (adUnitId.length == 0) return;

    // CreateMRec = tạo + bắt đầu load, chỉ một lần. KHÔNG Hide/StopAutoRefresh sau khi tạo (đo máy thật: hai lệnh đó
    // làm MAX đếm impression ngay lúc load) — giống banner.
    if (_mrecCreated) return;

    FG_LOG(@"[MAX] Creating MRec Ad ID : %@...", adUnitId);
    FGPublicEvent::MRec.Request.invoke(adUnitId);
    _mrecLoadStart = FGMaxNow();
    [_sdk CreateMRec:adUnitId position:FGMaxAdViewPosition.Centered];
    _mrecCreated = YES;
}

- (void)ShowMRec:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel parameters:(FGParams)parameters {
    if (![self PrepareShowMRec:placement playMode:playMode currentLevel:currentLevel parameters:parameters]) return;
    [_sdk ShowMRec:_adsConfig.MRec.Id];
}

- (void)ShowMRecAt:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
         screenPos:(CGPoint)screenPos parameters:(FGParams)parameters {
    if (![self PrepareShowMRec:placement playMode:playMode currentLevel:currentLevel parameters:parameters]) return;

    NSString *adUnitId = _adsConfig.MRec.Id;
    CGPoint pos = [_sdk ScreenToMRecPosMax:screenPos];
    [_sdk UpdateMRecPosition:adUnitId x:pos.x y:pos.y];
    [_sdk ShowMRec:adUnitId];
}

- (void)ShowMRecPreset:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
            adPosition:(NSInteger)adPosition parameters:(FGParams)parameters {
    if (![self PrepareShowMRec:placement playMode:playMode currentLevel:currentLevel parameters:parameters]) return;

    NSString *adUnitId = _adsConfig.MRec.Id;
    // `(MaxSdkBase.AdViewPosition)adPosition` — 3 = Centered, 4 = CenterLeft (port cũ coi 4 = giữa, đã sửa theo Unity).
    [_sdk UpdateMRecPosition:adUnitId position:[FGMaxAdViewPosition FromInt:adPosition]];
    [_sdk ShowMRec:adUnitId];
}

// Guard + params tracking chung cho mọi nhánh Show. NO nếu chưa sẵn sàng.
- (BOOL)PrepareShowMRec:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
             parameters:(FGParams)parameters {
    if (FGInternalData.IsRemoveAds) return NO;

    _lastPlayMode = [playMode copy];
    _lastLevel = currentLevel;

    if (!_isInitialized) return NO;
    if (![self IsMRecReady]) {
        [self LoadMRec];
        return NO;
    }

    _lastMRECPlacement = [placement copy];
    _MRECParams = FGMaxWriteShowParams(parameters, playMode, currentLevel);

    // Không StartMRecAutoRefresh: LoadMRec không Stop nên không có gì để bật lại (MAX tự lo, như banner).
    FGPublicEvent::MRec.Shown.invoke(nil);
    return YES;
}

- (void)UpdateMRecPosition:(CGPoint)screenPos {
    if (!_isInitialized || ![self IsMRecReady]) return;
    CGPoint pos = [_sdk ScreenToMRecPosMax:screenPos];
    [_sdk UpdateMRecPosition:_adsConfig.MRec.Id x:pos.x y:pos.y];
}

- (void)UpdateMRecPositionPreset:(NSInteger)adPosition {
    if (!_isInitialized || ![self IsMRecReady]) return;
    [_sdk UpdateMRecPosition:_adsConfig.MRec.Id position:[FGMaxAdViewPosition FromInt:adPosition]];
}

- (void)DestroyMRec {
    if (!_mrecCreated) return;
    [FGLogHelper Log:@"[MAX] Destroying MRec Ad..."];
    [_sdk DestroyMRec:_adsConfig.MRec.Id];
    _mrecCreated = NO;
    _mrecAdLoaded = false;
}

- (void)HideMRec {
    if (!_isInitialized) return;

    [FGLogHelper Log:@"[MAX] Hiding MRec Ad..."];
    FGPublicEvent::MRec.Hidden.invoke(nil);
    // Chỉ Hide, không đụng auto-refresh ở tầng FG (plugin tự dừng refresh khi ẩn).
    [_sdk HideMRec:_adsConfig.MRec.Id];
}

- (BOOL)IsMRecReady {
    if (FGInternalData.IsRemoveAds) return NO;
    if (!_isInitialized) return NO;
    return _adsConfig.MRec.Id.length > 0 && _mrecAdLoaded;
}

// ── IFGAdsProvider v2: MAX chạy waterfall bên trong unit của mình → bỏ qua adUnitId, chuyển về bản không id ──
// (U:…:1669-1728). MRec dùng chung (Update/Destroy/Hide) không nhận id ngay từ hợp đồng.

- (void)LoadInterstitial:(NSString *)adUnitId { [self LoadInterstitial]; }

- (void)ShowInterstitial:(NSString *)adUnitId
               placement:(NSString *)placement
                playMode:(NSString *)playMode
            currentLevel:(double)currentLevel
              parameters:(FGParams)parameters
    onInterstitialClosed:(void (^)(void))onInterstitialClosed {
    [self ShowInterstitial:placement playMode:playMode currentLevel:currentLevel parameters:parameters
      onInterstitialClosed:onInterstitialClosed];
}

- (BOOL)IsInterstitialReady:(NSString *)adUnitId { return [self IsInterstitialReady]; }

- (void)LoadRewarded:(NSString *)adUnitId { [self LoadRewarded]; }

- (void)ShowRewarded:(NSString *)adUnitId
           placement:(NSString *)placement
            playMode:(NSString *)playMode
        currentLevel:(double)currentLevel
          onRewarded:(void (^)(void))onRewarded
          parameters:(FGParams)parameters
            onFailed:(void (^)(NSString *))onFailed {
    [self ShowRewarded:placement playMode:playMode currentLevel:currentLevel onRewarded:onRewarded parameters:parameters
              onFailed:onFailed];
}

- (BOOL)IsRewardedReady:(NSString *)adUnitId { return [self IsRewardedReady]; }

- (void)LoadBanner:(NSString *)adUnitId { [self LoadBanner]; }

- (void)ShowBanner:(NSString *)adUnitId
         placement:(NSString *)placement
          playMode:(NSString *)playMode
      currentLevel:(double)currentLevel
        parameters:(FGParams)parameters {
    [self ShowBanner:placement playMode:playMode currentLevel:currentLevel parameters:parameters];
}

- (void)HideBanner:(NSString *)adUnitId { [self HideBanner]; }

- (BOOL)IsBannerReady:(NSString *)adUnitId { return [self IsBannerReady]; }

- (void)LoadAppOpen:(NSString *)adUnitId { [self LoadAppOpen]; }

- (void)ShowAppOpen:(NSString *)adUnitId
          placement:(NSString *)placement
           playMode:(NSString *)playMode
       currentLevel:(double)currentLevel
         parameters:(FGParams)parameters {
    [self ShowAppOpen:placement playMode:playMode currentLevel:currentLevel parameters:parameters];
}

- (BOOL)IsAppOpenReady:(NSString *)adUnitId { return [self IsAppOpenReady]; }

- (void)LoadMRec:(NSString *)adUnitId { [self LoadMRec]; }

- (void)ShowMRec:(NSString *)adUnitId
       placement:(NSString *)placement
        playMode:(NSString *)playMode
    currentLevel:(double)currentLevel
      parameters:(FGParams)parameters {
    [self ShowMRec:placement playMode:playMode currentLevel:currentLevel parameters:parameters];
}

- (void)ShowMRecAt:(NSString *)adUnitId
         placement:(NSString *)placement
          playMode:(NSString *)playMode
      currentLevel:(double)currentLevel
         screenPos:(CGPoint)screenPos
        parameters:(FGParams)parameters {
    [self ShowMRecAt:placement playMode:playMode currentLevel:currentLevel screenPos:screenPos parameters:parameters];
}

- (void)ShowMRecPreset:(NSString *)adUnitId
             placement:(NSString *)placement
              playMode:(NSString *)playMode
          currentLevel:(double)currentLevel
            adPosition:(NSInteger)adPosition
            parameters:(FGParams)parameters {
    [self ShowMRecPreset:placement playMode:playMode currentLevel:currentLevel adPosition:adPosition parameters:parameters];
}

- (BOOL)IsMRecReady:(NSString *)adUnitId { return [self IsMRecReady]; }

@end
