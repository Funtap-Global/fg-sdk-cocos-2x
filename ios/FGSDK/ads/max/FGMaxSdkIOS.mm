//
//  FGMaxSdkIOS.mm — IFGMaxSdk trên AppLovinSDK 13.6.0, dựng lại `MaxSdkiOS.cs` + `MAUnityAdManager.m` + `MAUnityPlugin.mm`
//  (plugin MAX Unity 8.6.0, fg-sdk tag 4.1.0). Chỉ phần FGMaxAdsProvider dùng; tên hàm nội bộ theo plugin.
//
//  Lệch nền tảng (app không phải Unity): không đặt `pluginVersion = "Max-Unity-…"` / `applovin_unity_metadata`; không
//  `UnityPause` khi fullscreen hiện; không treo hàng callback lúc app resign active (plugin treo tới khi active lại);
//  không có `safeAreaBackground` (chỉ có tác dụng khi publisher đặt màu nền banner — FG không đặt); không nghe xoay màn
//  (plugin chỉ định vị lại banner dọc center_left/right — FG không dựng); không gắn `adReviewDelegate` /
//  `expirationDelegate` (FG không nghe event nào của chúng).
//
#import "FGMaxSdkIOS.h"
#import "../../util/FGSDKDefines.h" // FGSDK_HAS_MAX (subspec MAX)

// Cả file là lớp bọc AppLovinSDK — app build không kèm subspec MAX thì không compile gì (FGMaxAdsProvider không dựng lớp này).
#if FGSDK_HAS_MAX

#import "../../util/FGMainThreadDispatcher.h"
#import "../../util/FGUtils.h"
#import "../../util/FGViewControllerTracker.h"
#import <AppLovinSDK/AppLovinSDK.h>
#import <UIKit/UIKit.h>
#include <atomic>

static NSString *const kMaxSdkLoggerTag = @"AppLovin MAX";  // MaxSdkLogger.SdkTag
static NSString *const kPluginSdkTag = @"AppLovinSdk";      // MAUnityAdManager SDK_TAG
static NSString *const kPluginTag = @"MAUnityAdManager";
static NSString *const kDefaultAdViewPosition = @"top_left"; // DEFAULT_AD_VIEW_POSITION

/// `max_unity_dispatch_on_main_thread`: đang main → chạy ngay; khác → dispatch_async main.
static void FGMaxOnMain(dispatch_block_t block) { [FGMainThreadDispatcher enqueue:block]; }

/// DEVICE_SPECIFIC_ADVIEW_AD_FORMAT.
static MAAdFormat *FGMaxDeviceSpecificAdViewAdFormat(void) {
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? MAAdFormat.leader : MAAdFormat.banner;
}

/// `adInfoForAd:` + `new AdInfo(dict)` của C#.
static FGMaxAdInfo *FGMaxInfoFor(MAAd *ad) {
    return [[FGMaxAdInfo alloc] initWithAdUnitIdentifier:ad.adUnitIdentifier
                                                AdFormat:ad.format.label
                                             NetworkName:ad.networkName
                                        NetworkPlacement:ad.networkPlacement
                                               Placement:(ad.placement ?: @"")
                                      CreativeIdentifier:(ad.creativeIdentifier ?: @"")
                                                 Revenue:ad.revenue
                                        RevenuePrecision:ad.revenuePrecision
                                           // requestLatencyMillisFromRequestLatency: giây → ms, ép kiểu (cắt, không làm tròn)
                                           LatencyMillis:(long long)(ad.requestLatency * 1000)
                                                 DspName:(ad.DSPName ?: @"")];
}

static FGMaxErrorInfo *FGMaxErrFor(MAError *error) {
    return [[FGMaxErrorInfo alloc] initWithCode:(NSInteger)error.code Message:error.message];
}

@interface FGMaxSdkIOS () <MAAdViewAdDelegate, MARewardedAdDelegate, MAAdRevenueDelegate>
- (void)pluginLog:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
@end

@implementation FGMaxSdkIOS {
    // `MaxSdk.DisableAllLogs` (C#) + `_disableAllLogs` (plugin) — bật qua SetExtraParameter("disable_all_logs", "true").
    std::atomic<bool> _disableAllLogs;

    // Fullscreen: getter Is*Ready có thể bị gọi ngoài main (bridge) → khoá.
    NSObject *_fullscreenLock;
    NSMutableDictionary<NSString *, MAInterstitialAd *> *_interstitials;
    NSMutableDictionary<NSString *, MAAppOpenAd *> *_appOpenAds;
    NSMutableDictionary<NSString *, MARewardedAd *> *_rewardedAds;

    // Ad view: chỉ chạm trên main thread.
    NSMutableDictionary<NSString *, MAAdView *> *_adViews;
    NSMutableDictionary<NSString *, MAAdFormat *> *_adViewAdFormats;
    NSMutableDictionary<NSString *, NSString *> *_adViewPositions;
    NSMutableDictionary<NSString *, NSValue *> *_adViewOffsets;
    NSMutableDictionary<NSString *, NSArray<NSLayoutConstraint *> *> *_adViewConstraints;
    NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, NSString *> *> *_adViewExtraParametersToSetAfterCreate;
    NSMutableArray<NSString *> *_adUnitIdentifiersToShowAfterCreate;
    NSMutableSet<NSString *> *_disabledAdaptiveBannerAdUnitIdentifiers;
}

@synthesize InterstitialCallbacks = _InterstitialCallbacks;
@synthesize RewardedCallbacks = _RewardedCallbacks;
@synthesize AppOpenCallbacks = _AppOpenCallbacks;
@synthesize BannerCallbacks = _BannerCallbacks;
@synthesize MRecCallbacks = _MRecCallbacks;

- (instancetype)init {
    if ((self = [super init])) {
        _disableAllLogs = false;
        _fullscreenLock = [NSObject new];
        _interstitials = [NSMutableDictionary dictionaryWithCapacity:2];
        _appOpenAds = [NSMutableDictionary dictionaryWithCapacity:2];
        _rewardedAds = [NSMutableDictionary dictionaryWithCapacity:2];
        _adViews = [NSMutableDictionary dictionaryWithCapacity:2];
        _adViewAdFormats = [NSMutableDictionary dictionaryWithCapacity:2];
        _adViewPositions = [NSMutableDictionary dictionaryWithCapacity:2];
        _adViewOffsets = [NSMutableDictionary dictionaryWithCapacity:2];
        _adViewConstraints = [NSMutableDictionary dictionaryWithCapacity:2];
        _adViewExtraParametersToSetAfterCreate = [NSMutableDictionary dictionaryWithCapacity:1];
        _adUnitIdentifiersToShowAfterCreate = [NSMutableArray arrayWithCapacity:2];
        _disabledAdaptiveBannerAdUnitIdentifiers = [NSMutableSet setWithCapacity:2];
    }
    return self;
}

// ── Log (MaxSdkLogger + `-[MAUnityAdManager log:]`) ─────────────────────────────

- (void)userWarning:(NSString *)message {
    if (!_disableAllLogs) NSLog(@"Warning [%@] %@", kMaxSdkLoggerTag, message);
}

- (void)userError:(NSString *)message {
    if (!_disableAllLogs) NSLog(@"Error [%@] %@", kMaxSdkLoggerTag, message);
}

- (void)pluginLog:(NSString *)format, ... {
    if (_disableAllLogs) return;
    va_list valist;
    va_start(valist, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:valist];
    va_end(valist);
    NSLog(@"[%@] [%@] %@", kPluginSdkTag, kPluginTag, message);
}

/// `MaxSdkBase.ValidateAdUnitIdentifier`.
- (void)validate:(NSString *)adUnitId purpose:(NSString *)debugPurpose {
    if (adUnitId.length == 0) [self userError:[@"No MAX Ads Ad Unit ID specified for: " stringByAppendingString:debugPurpose]];
}

/// `unityViewController` ⇔ root VC của key window (app Cocos/Flutter không có UnityGetGLViewController).
- (nullable UIViewController *)rootViewController {
    return [FGViewControllerTracker keyWindow].rootViewController;
}

// Callback luôn qua hàng đợi main (plugin đẩy sang hàng đợi nền rồi mới tới C#).
- (void)fire:(dispatch_block_t)action { [FGMainThreadDispatcher post:action]; }

// ── SDK ─────────────────────────────────────────────────────────────────────

- (void)InitializeSdk:(NSString *)sdkKey onSdkInitialized:(void (^)(FGMaxSdkConfiguration *))onSdkInitialized {
    void (^cb)(FGMaxSdkConfiguration *) = [onSdkInitialized copy];
    ALSdkInitializationConfiguration *cfg =
        [ALSdkInitializationConfiguration configurationWithSdkKey:sdkKey
                                                     builderBlock:^(ALSdkInitializationConfigurationBuilder *builder) {
            builder.mediationProvider = ALMediationProviderMAX;
        }];
    [[ALSdk shared] initializeWithConfiguration:cfg completionHandler:^(ALSdkConfiguration *configuration) {
        NSString *country = configuration.countryCode;
        [FGMainThreadDispatcher post:^{
            if (cb) cb([[FGMaxSdkConfiguration alloc] initWithCountryCode:country]);
        }];
    }];
}

- (void)SetUserId:(NSString *)userId { [ALSdk shared].settings.userIdentifier = userId; }

- (void)SetHasUserConsent:(BOOL)hasUserConsent { [ALPrivacySettings setHasUserConsent:hasUserConsent]; }

- (void)SetDoNotSell:(BOOL)doNotSell { [ALPrivacySettings setDoNotSell:doNotSell]; }

- (void)SetExtraParameter:(NSString *)key value:(NSString *)value {
    if (key.length == 0) {
        [self pluginLog:@"Failed to set extra parameter for nil or empty key: %@", key];
        return;
    }
    // C# HandleExtraParameter + plugin `_MaxSetExtraParameter`: cờ tắt log ở cả hai tầng rồi mới đẩy xuống SDK.
    if ([key isEqualToString:@"disable_all_logs"]) {
        _disableAllLogs = (value != nil && [value caseInsensitiveCompare:@"true"] == NSOrderedSame);
    }
    [[ALSdk shared].settings setExtraParameterForKey:key value:value];
}

- (void)SetVerboseLogging:(BOOL)enabled { [ALSdk shared].settings.verboseLoggingEnabled = enabled; }

- (void)SetCreativeDebuggerEnabled:(BOOL)enabled { [ALSdk shared].settings.creativeDebuggerEnabled = enabled; }

// ── Fullscreen ──────────────────────────────────────────────────────────────────

- (MAInterstitialAd *)retrieveInterstitial:(NSString *)adUnitId {
    @synchronized (_fullscreenLock) {
        MAInterstitialAd *result = _interstitials[adUnitId];
        if (result == nil) {
            result = [[MAInterstitialAd alloc] initWithAdUnitIdentifier:adUnitId];
            result.delegate = self;
            result.revenueDelegate = self;
            _interstitials[adUnitId] = result;
        }
        return result;
    }
}

- (MAAppOpenAd *)retrieveAppOpenAd:(NSString *)adUnitId {
    @synchronized (_fullscreenLock) {
        MAAppOpenAd *result = _appOpenAds[adUnitId];
        if (result == nil) {
            result = [[MAAppOpenAd alloc] initWithAdUnitIdentifier:adUnitId];
            result.delegate = self;
            result.revenueDelegate = self;
            _appOpenAds[adUnitId] = result;
        }
        return result;
    }
}

- (MARewardedAd *)retrieveRewardedAd:(NSString *)adUnitId {
    @synchronized (_fullscreenLock) {
        MARewardedAd *result = _rewardedAds[adUnitId];
        if (result == nil) {
            result = [MARewardedAd sharedWithAdUnitIdentifier:adUnitId];
            result.delegate = self;
            result.revenueDelegate = self;
            _rewardedAds[adUnitId] = result;
        }
        return result;
    }
}

- (void)LoadInterstitial:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"load interstitial"];
    [[self retrieveInterstitial:adUnitId] loadAd];
}

// Không dựng instance chỉ để hỏi ready (plugin dựng) — instance mới luôn chưa ready, kết quả như nhau.
- (BOOL)IsInterstitialReady:(NSString *)adUnitId {
    MAInterstitialAd *ad;
    @synchronized (_fullscreenLock) { ad = _interstitials[adUnitId]; }
    return ad != nil && [ad isReady];
}

- (void)ShowInterstitial:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"show interstitial"];
    if (![self IsInterstitialReady:adUnitId]) {
        [self userWarning:@"Not showing MAX Ads interstitial: ad not ready"];
        return;
    }
    [[self retrieveInterstitial:adUnitId] showAdForPlacement:nil customData:nil];
}

- (void)LoadRewardedAd:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"load rewarded ad"];
    [[self retrieveRewardedAd:adUnitId] loadAd];
}

- (BOOL)IsRewardedAdReady:(NSString *)adUnitId {
    MARewardedAd *ad;
    @synchronized (_fullscreenLock) { ad = _rewardedAds[adUnitId]; }
    return ad != nil && [ad isReady];
}

- (void)ShowRewardedAd:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"show rewarded ad"];
    if (![self IsRewardedAdReady:adUnitId]) {
        [self userWarning:@"Not showing MAX Ads rewarded ad: ad not ready"];
        return;
    }
    [[self retrieveRewardedAd:adUnitId] showAdForPlacement:nil customData:nil];
}

- (void)LoadAppOpenAd:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"load app open ad"];
    [[self retrieveAppOpenAd:adUnitId] loadAd];
}

- (BOOL)IsAppOpenAdReady:(NSString *)adUnitId {
    MAAppOpenAd *ad;
    @synchronized (_fullscreenLock) { ad = _appOpenAds[adUnitId]; }
    return ad != nil && [ad isReady];
}

- (void)ShowAppOpenAd:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"show app open ad"];
    if (![self IsAppOpenAdReady:adUnitId]) {
        [self userWarning:@"Not showing MAX Ads app open ad: ad not ready"];
        return;
    }
    [[self retrieveAppOpenAd:adUnitId] showAdForPlacement:nil customData:nil];
}

/// Callback fullscreen theo format, đọc lúc bắn (như `MaxSdkCallbacks.<Format>`).
- (nullable FGMaxFullscreenCallbacks *)fullscreenCallbacksFor:(MAAdFormat *)adFormat {
    if (MAAdFormat.interstitial == adFormat) return self.InterstitialCallbacks;
    if (MAAdFormat.appOpen == adFormat) return self.AppOpenCallbacks;
    if (MAAdFormat.rewarded == adFormat) return self.RewardedCallbacks;
    return nil;
}

- (nullable FGMaxAdViewCallbacks *)adViewCallbacksFor:(MAAdFormat *)adFormat {
    return MAAdFormat.mrec == adFormat ? self.MRecCallbacks : self.BannerCallbacks;
}

- (void)logInvalidAdFormat:(nullable MAAdFormat *)adFormat {
    [self pluginLog:@"invalid ad format: %@, from %@", adFormat, [NSThread callStackSymbols]];
}

// ── Ad view (banner / MRec) ────────────────────────────────────────────────────

/// `adViewAdFormatForAdUnitIdentifier:` — banner chưa tạo thì theo thiết bị (iPad → LEADER).
- (MAAdFormat *)adViewAdFormatFor:(NSString *)adUnitId {
    return _adViewAdFormats[adUnitId] ?: FGMaxDeviceSpecificAdViewAdFormat();
}

- (void)CreateBanner:(NSString *)adUnitId position:(NSString *)position {
    [self validate:adUnitId purpose:@"create banner"];
    // CreateBanner(id, BannerPosition) cũ ⇒ AdViewConfiguration(position) ⇒ IsAdaptive = true.
    [self createAdView:adUnitId adFormat:[self adViewAdFormatFor:adUnitId] position:position offset:CGPointZero isAdaptive:YES];
}

- (void)CreateMRec:(NSString *)adUnitId position:(NSString *)position {
    [self validate:adUnitId purpose:@"create MREC"];
    [self createAdView:adUnitId adFormat:MAAdFormat.mrec position:position offset:CGPointZero isAdaptive:NO];
}

- (void)SetBannerExtraParameter:(NSString *)adUnitId key:(NSString *)key value:(NSString *)value {
    [self validate:adUnitId purpose:@"set banner extra parameter"];
    [self setAdViewExtraParameter:adUnitId adFormat:[self adViewAdFormatFor:adUnitId] key:key value:value];
}

- (void)ShowBanner:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"show banner"];
    [self showAdView:adUnitId adFormat:[self adViewAdFormatFor:adUnitId]];
}

- (void)HideBanner:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"hide banner"];
    [self hideAdView:adUnitId adFormat:[self adViewAdFormatFor:adUnitId]];
}

- (void)UpdateMRecPosition:(NSString *)adUnitId x:(CGFloat)x y:(CGFloat)y {
    [self validate:adUnitId purpose:@"update MREC position"];
    [self updateAdViewPosition:kDefaultAdViewPosition offset:CGPointMake(x, y) adUnitId:adUnitId adFormat:MAAdFormat.mrec];
}

- (void)UpdateMRecPosition:(NSString *)adUnitId position:(NSString *)position {
    [self validate:adUnitId purpose:@"update MREC position"];
    [self updateAdViewPosition:position offset:CGPointZero adUnitId:adUnitId adFormat:MAAdFormat.mrec];
}

- (void)ShowMRec:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"show MREC"];
    [self showAdView:adUnitId adFormat:MAAdFormat.mrec];
}

- (void)HideMRec:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"hide MREC"];
    [self hideAdView:adUnitId adFormat:MAAdFormat.mrec];
}

- (void)DestroyMRec:(NSString *)adUnitId {
    [self validate:adUnitId purpose:@"destroy MREC"];
    [self destroyAdView:adUnitId adFormat:MAAdFormat.mrec];
}

- (void)createAdView:(NSString *)adUnitId
            adFormat:(MAAdFormat *)adFormat
            position:(NSString *)adViewPosition
              offset:(CGPoint)offset
          isAdaptive:(BOOL)isAdaptive {
    FGMaxOnMain(^{
        [self pluginLog:@"Creating %@ with ad unit identifier \"%@\" and position: \"%@\"", adFormat, adUnitId, adViewPosition];

        if (self->_adViews[adUnitId] != nil) {
            [self pluginLog:@"Trying to create a %@ that was already created. This will cause the current ad to be hidden.",
                            adFormat.label];
        }

        MAAdView *adView = [self retrieveAdView:adUnitId adFormat:adFormat position:adViewPosition offset:offset isAdaptive:isAdaptive];
        adView.hidden = YES;

        // Định vị ngay để view không chiếm cả màn trước khi có quảng cáo.
        self->_adViewAdFormats[adUnitId] = adFormat;
        [self positionAdView:adUnitId adFormat:adFormat];

        NSDictionary<NSString *, NSString *> *extraParameters = self->_adViewExtraParametersToSetAfterCreate[adUnitId];
        if (extraParameters != nil) {
            for (NSString *key in extraParameters) {
                [adView setExtraParameterForKey:key value:extraParameters[key]];
                [self handleExtraParameterChanges:adUnitId adFormat:adFormat key:key value:extraParameters[key]];
            }
            [self->_adViewExtraParametersToSetAfterCreate removeObjectForKey:adUnitId];
        }

        [adView loadAd];

        if ([self->_adUnitIdentifiersToShowAfterCreate containsObject:adUnitId]) {
            [self showAdView:adUnitId adFormat:adFormat];
            [self->_adUnitIdentifiersToShowAfterCreate removeObject:adUnitId];
        }
    });
}

/// `retrieveAdViewForAdUnitIdentifier:adFormat:atPosition:withOffset:isAdaptive:` — chỉ dựng khi có position.
- (nullable MAAdView *)retrieveAdView:(NSString *)adUnitId
                             adFormat:(MAAdFormat *)adFormat
                             position:(nullable NSString *)adViewPosition
                               offset:(CGPoint)offset
                           isAdaptive:(BOOL)isAdaptive {
    MAAdView *result = _adViews[adUnitId];
    if (result == nil && adViewPosition != nil) {
        NSMutableSet<NSString *> *disabledAdaptive = _disabledAdaptiveBannerAdUnitIdentifiers;
        MAAdViewConfiguration *config = [MAAdViewConfiguration configurationWithBuilderBlock:^(MAAdViewConfigurationBuilder *builder) {
            if ([adFormat isBannerOrLeaderAd]) {
                if (isAdaptive) {
                    builder.adaptiveType = MAAdViewAdaptiveTypeAnchored;
                } else {
                    builder.adaptiveType = MAAdViewAdaptiveTypeNone;
                    [disabledAdaptive addObject:adUnitId];
                }
            }
        }];

        result = [[MAAdView alloc] initWithAdUnitIdentifier:adUnitId adFormat:adFormat configuration:config];
        // Plugin tắt tương tác tới khi có quảng cáo (didLoadAd bật lại) — view rỗng không nuốt chạm của game.
        result.userInteractionEnabled = NO;
        result.translatesAutoresizingMaskIntoConstraints = NO;
        result.delegate = self;
        result.revenueDelegate = self;

        _adViews[adUnitId] = result;
        _adViewPositions[adUnitId] = adViewPosition;
        _adViewOffsets[adUnitId] = [NSValue valueWithCGPoint:offset];

        [[self rootViewController].view addSubview:result];

        // Cho phép dừng auto-refresh ngay (mặc định của plugin).
        [result setExtraParameterForKey:@"allow_pause_auto_refresh_immediately" value:@"true"];
    }
    return result;
}

- (void)setAdViewExtraParameter:(NSString *)adUnitId adFormat:(MAAdFormat *)adFormat key:(NSString *)key value:(NSString *)value {
    FGMaxOnMain(^{
        [self pluginLog:@"Setting %@ extra with key: \"%@\" value: \"%@\"", adFormat, key, value];

        MAAdView *adView = self->_adViews[adUnitId];
        if (adView != nil) {
            [adView setExtraParameterForKey:key value:value];
        } else {
            [self pluginLog:@"%@ does not exist for ad unit identifier \"%@\". Saving extra parameter to be set when it is created.",
                            adFormat, adUnitId];
            NSMutableDictionary<NSString *, NSString *> *extraParameters = self->_adViewExtraParametersToSetAfterCreate[adUnitId];
            if (extraParameters == nil) {
                extraParameters = [NSMutableDictionary dictionaryWithCapacity:1];
                self->_adViewExtraParametersToSetAfterCreate[adUnitId] = extraParameters;
            }
            extraParameters[key] = value;
        }

        [self handleExtraParameterChanges:adUnitId adFormat:adFormat key:key value:value];
    });
}

/// `handleExtraParameterChangesIfNeededForAdUnitIdentifier:` — chỉ phần `adaptive_banner` (FG không dùng key khác).
- (void)handleExtraParameterChanges:(NSString *)adUnitId adFormat:(MAAdFormat *)adFormat key:(NSString *)key value:(NSString *)value {
    if (MAAdFormat.mrec == adFormat) return;
    if ([@"adaptive_banner" isEqualToString:key]) {
        [self pluginLog:@"Setting adaptive banners via extra parameters is deprecated and will be removed in a future plugin version. Use the CreateBanner(adUnitIdentifier, AdViewConfiguration) API to properly configure adaptive banners."];

        BOOL shouldUseAdaptiveBanner = value != nil && [value caseInsensitiveCompare:@"true"] == NSOrderedSame;
        if (shouldUseAdaptiveBanner) {
            [_disabledAdaptiveBannerAdUnitIdentifiers removeObject:adUnitId];
        } else {
            [_disabledAdaptiveBannerAdUnitIdentifiers addObject:adUnitId];
        }
        [self positionAdView:adUnitId adFormat:adFormat];
    }
}

- (void)showAdView:(NSString *)adUnitId adFormat:(MAAdFormat *)adFormat {
    FGMaxOnMain(^{
        [self pluginLog:@"Showing %@ with ad unit identifier \"%@\"", adFormat, adUnitId];

        MAAdView *view = self->_adViews[adUnitId];
        if (view == nil) {
            [self pluginLog:@"%@ does not exist for ad unit identifier %@.", adFormat, adUnitId];
            // Show trước khi tạo → nhớ id, tạo xong thì hiện.
            [self->_adUnitIdentifiersToShowAfterCreate addObject:adUnitId];
        } else if (view.window.rootViewController == nil) {
            // View có thể bị tách khỏi VC (vd tạo lúc chưa có window) → gắn lại.
            UIViewController *rootViewController = [self rootViewController];
            [self pluginLog:@"%@ missing view controller - re-attaching to %@...", adFormat, rootViewController];
            [rootViewController.view addSubview:view];
            [self positionAdView:adUnitId adFormat:adFormat];
        }

        view.hidden = NO;
        [view startAutoRefresh];
    });
}

- (void)hideAdView:(NSString *)adUnitId adFormat:(MAAdFormat *)adFormat {
    FGMaxOnMain(^{
        [self pluginLog:@"Hiding %@ with ad unit identifier \"%@\"", adFormat, adUnitId];
        [self->_adUnitIdentifiersToShowAfterCreate removeObject:adUnitId];

        MAAdView *view = self->_adViews[adUnitId];
        view.hidden = YES;
        [view stopAutoRefresh];
    });
}

- (void)updateAdViewPosition:(NSString *)adViewPosition offset:(CGPoint)offset adUnitId:(NSString *)adUnitId adFormat:(MAAdFormat *)adFormat {
    FGMaxOnMain(^{
        self->_adViewPositions[adUnitId] = adViewPosition;
        self->_adViewOffsets[adUnitId] = [NSValue valueWithCGPoint:offset];
        [self positionAdView:adUnitId adFormat:adFormat];
    });
}

- (void)destroyAdView:(NSString *)adUnitId adFormat:(MAAdFormat *)adFormat {
    FGMaxOnMain(^{
        [self pluginLog:@"Destroying %@ with ad unit identifier \"%@\"", adFormat, adUnitId];

        MAAdView *view = self->_adViews[adUnitId];
        view.delegate = nil;
        view.revenueDelegate = nil;
        [view removeFromSuperview];

        [self->_adViews removeObjectForKey:adUnitId];
        [self->_adViewAdFormats removeObjectForKey:adUnitId];
        [self->_adViewPositions removeObjectForKey:adUnitId];
        [self->_adViewOffsets removeObjectForKey:adUnitId];
        [self->_disabledAdaptiveBannerAdUnitIdentifiers removeObject:adUnitId];
    });
}

/**
 * `positionAdViewForAdUnitIdentifier:adFormat:` — các nhánh FG dùng (không màu nền publisher, không đặt width, không
 * `ignore_safe_area_landscape`, không banner dọc): top/bottom_center (full ngang, banner cao theo adaptive), MRec
 * center_left/right, top_left (+offset), top_right, centered, bottom_left, bottom_right. Neo theo safe area như plugin.
 */
- (void)positionAdView:(NSString *)adUnitId adFormat:(MAAdFormat *)adFormat {
    FGMaxOnMain(^{
        MAAdView *adView = self->_adViews[adUnitId];
        NSString *adViewPosition = self->_adViewPositions[adUnitId];
        CGPoint adViewOffset = [self->_adViewOffsets[adUnitId] CGPointValue];
        BOOL isAdaptiveBannerDisabled = [self->_disabledAdaptiveBannerAdUnitIdentifiers containsObject:adUnitId];

        UIView *superview = adView.superview;
        if (superview == nil) return;

        // Bỏ constraint cũ + xoay để định vị lại từ đầu.
        NSArray<NSLayoutConstraint *> *activeConstraints = self->_adViewConstraints[adUnitId];
        if (activeConstraints != nil) [NSLayoutConstraint deactivateConstraints:activeConstraints];
        adView.transform = CGAffineTransformIdentity;

        // Rộng: top/bottom_center kéo full màn; còn lại theo chuẩn 320 / 728 / 300.
        CGFloat adViewWidth;
        if ([adViewPosition isEqual:@"top_center"] || [adViewPosition isEqual:@"bottom_center"]) {
            adViewWidth = CGRectGetWidth([FGViewControllerTracker keyWindow].bounds);
        } else {
            adViewWidth = adFormat.size.width;
        }

        CGFloat adViewHeight;
        if ((adFormat == MAAdFormat.banner || adFormat == MAAdFormat.leader) && !isAdaptiveBannerDisabled) {
            adViewHeight = [adFormat adaptiveSizeForWidth:adViewWidth].height;
        } else {
            adViewHeight = adFormat.size.height;
        }

        NSMutableArray<NSLayoutConstraint *> *constraints =
            [NSMutableArray arrayWithObject:[adView.heightAnchor constraintEqualToConstant:adViewHeight]];

        UILayoutGuide *layoutGuide = superview.safeAreaLayoutGuide;
        NSLayoutYAxisAnchor *topAnchor = layoutGuide.topAnchor;

        if ([adViewPosition isEqual:@"top_center"] || [adViewPosition isEqual:@"bottom_center"]) {
            // Banner không phải AdMob vẫn cao 50/90pt → ghim view trong theo mép trên/dưới.
            if (!isAdaptiveBannerDisabled) {
                adView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
                if ([@"top_center" isEqual:adViewPosition]) {
                    adView.autoresizingMask |= UIViewAutoresizingFlexibleBottomMargin;
                } else {
                    adView.autoresizingMask |= UIViewAutoresizingFlexibleTopMargin;
                }
            }

            [constraints addObjectsFromArray:@[[adView.widthAnchor constraintEqualToConstant:adViewWidth],
                                               [adView.centerXAnchor constraintEqualToAnchor:layoutGuide.centerXAnchor]]];
            if ([adViewPosition isEqual:@"top_center"]) {
                [constraints addObject:[adView.topAnchor constraintEqualToAnchor:topAnchor]];
            } else {
                [constraints addObject:[adView.bottomAnchor constraintEqualToAnchor:layoutGuide.bottomAnchor]];
            }
        } else if ([adViewPosition isEqual:@"center_left"] || [adViewPosition isEqual:@"center_right"]) {
            // Chỉ nhánh MRec (FG không dựng banner dọc).
            if (MAAdFormat.mrec == adFormat) {
                [constraints addObject:[adView.widthAnchor constraintEqualToConstant:adViewWidth]];
                if ([adViewPosition isEqual:@"center_left"]) {
                    [constraints addObjectsFromArray:@[[adView.centerYAnchor constraintEqualToAnchor:layoutGuide.centerYAnchor],
                                                       [adView.leftAnchor constraintEqualToAnchor:superview.leftAnchor]]];
                } else {
                    [constraints addObjectsFromArray:@[[adView.centerYAnchor constraintEqualToAnchor:layoutGuide.centerYAnchor],
                                                       [adView.rightAnchor constraintEqualToAnchor:superview.rightAnchor]]];
                }
            }
        } else {
            [constraints addObject:[adView.widthAnchor constraintEqualToConstant:adViewWidth]];

            if ([adViewPosition isEqual:@"top_left"]) {
                [constraints addObjectsFromArray:@[[adView.leftAnchor constraintEqualToAnchor:superview.leftAnchor constant:adViewOffset.x],
                                                   [adView.topAnchor constraintEqualToAnchor:topAnchor constant:adViewOffset.y]]];
            } else if ([adViewPosition isEqual:@"top_right"]) {
                [constraints addObjectsFromArray:@[[adView.topAnchor constraintEqualToAnchor:topAnchor],
                                                   [adView.rightAnchor constraintEqualToAnchor:superview.rightAnchor]]];
            } else if ([adViewPosition isEqual:@"centered"]) {
                [constraints addObjectsFromArray:@[[adView.centerXAnchor constraintEqualToAnchor:layoutGuide.centerXAnchor],
                                                   [adView.centerYAnchor constraintEqualToAnchor:layoutGuide.centerYAnchor]]];
            } else if ([adViewPosition isEqual:@"bottom_left"]) {
                [constraints addObjectsFromArray:@[[adView.bottomAnchor constraintEqualToAnchor:layoutGuide.bottomAnchor],
                                                   [adView.leftAnchor constraintEqualToAnchor:superview.leftAnchor]]];
            } else if ([adViewPosition isEqual:@"bottom_right"]) {
                [constraints addObjectsFromArray:@[[adView.bottomAnchor constraintEqualToAnchor:layoutGuide.bottomAnchor],
                                                   [adView.rightAnchor constraintEqualToAnchor:superview.rightAnchor]]];
            }
        }

        self->_adViewConstraints[adUnitId] = constraints;
        [NSLayoutConstraint activateConstraints:constraints];
    });
}

/// `FGUtils.ScreenToMRecPosMax` — kết quả là point, cùng hệ toạ độ `UpdateMRecPosition(id, x, y)` của plugin.
- (CGPoint)ScreenToMRecPosMax:(CGPoint)screenPos { return [FGUtils ScreenToMRecPosMax:screenPos]; }

// ── MAAdDelegate / MAAdViewAdDelegate / MARewardedAdDelegate / MAAdRevenueDelegate ──────────────────────────────

- (void)didLoadAd:(MAAd *)ad {
    MAAdFormat *adFormat = ad.format;
    NSString *adUnitId = ad.adUnitIdentifier;
    FGMaxAdInfo *info = FGMaxInfoFor(ad);
    __weak FGMaxSdkIOS *weakSelf = self;

    if ([adFormat isAdViewAd]) {
        MAAdView *adView = _adViews[adUnitId];
        // Đã có quảng cáo → cho tương tác.
        adView.userInteractionEnabled = YES;
        [self positionAdView:adUnitId adFormat:adFormat];

        // View chưa hiện (load lần đầu, chưa ai gọi Show) → không tự refresh; Show bật lại.
        if (adView != nil && [adView isHidden]) [adView stopAutoRefresh];

        [self fire:^{
            FGMaxAdViewCallbacks *cb = [weakSelf adViewCallbacksFor:adFormat];
            if (cb.OnAdLoadedEvent) cb.OnAdLoadedEvent(adUnitId, info);
        }];
        return;
    }

    if (MAAdFormat.interstitial != adFormat && MAAdFormat.appOpen != adFormat && MAAdFormat.rewarded != adFormat) {
        [self logInvalidAdFormat:adFormat];
        return;
    }
    [self fire:^{
        FGMaxFullscreenCallbacks *cb = [weakSelf fullscreenCallbacksFor:adFormat];
        if (cb.OnAdLoadedEvent) cb.OnAdLoadedEvent(adUnitId, info);
    }];
}

- (void)didFailToLoadAdForAdUnitIdentifier:(NSString *)adUnitIdentifier withError:(MAError *)error {
    if (adUnitIdentifier == nil) {
        [self pluginLog:@"adUnitIdentifier cannot be nil from %@", [NSThread callStackSymbols]];
        return;
    }
    FGMaxErrorInfo *err = FGMaxErrFor(error);
    __weak FGMaxSdkIOS *weakSelf = self;

    // Plugin định tuyến theo map id (không có MAAd): ad view → interstitial → app open → rewarded.
    if (_adViews[adUnitIdentifier] != nil) {
        MAAdFormat *adFormat = _adViewAdFormats[adUnitIdentifier];
        [self fire:^{
            FGMaxAdViewCallbacks *cb = [weakSelf adViewCallbacksFor:adFormat];
            if (cb.OnAdLoadFailedEvent) cb.OnAdLoadFailedEvent(adUnitIdentifier, err);
        }];
        return;
    }

    MAAdFormat *fullscreenFormat = nil;
    @synchronized (_fullscreenLock) {
        if (_interstitials[adUnitIdentifier] != nil) fullscreenFormat = MAAdFormat.interstitial;
        else if (_appOpenAds[adUnitIdentifier] != nil) fullscreenFormat = MAAdFormat.appOpen;
        else if (_rewardedAds[adUnitIdentifier] != nil) fullscreenFormat = MAAdFormat.rewarded;
    }
    if (fullscreenFormat == nil) {
        [self pluginLog:@"invalid adUnitId from %@", [NSThread callStackSymbols]];
        return;
    }
    [self fire:^{
        FGMaxFullscreenCallbacks *cb = [weakSelf fullscreenCallbacksFor:fullscreenFormat];
        if (cb.OnAdLoadFailedEvent) cb.OnAdLoadFailedEvent(adUnitIdentifier, err);
    }];
}

- (void)didClickAd:(MAAd *)ad {
    MAAdFormat *adFormat = ad.format;
    NSString *adUnitId = ad.adUnitIdentifier;
    FGMaxAdInfo *info = FGMaxInfoFor(ad);
    __weak FGMaxSdkIOS *weakSelf = self;

    if (MAAdFormat.banner == adFormat || MAAdFormat.leader == adFormat || MAAdFormat.mrec == adFormat) {
        [self fire:^{
            FGMaxAdViewCallbacks *cb = [weakSelf adViewCallbacksFor:adFormat];
            if (cb.OnAdClickedEvent) cb.OnAdClickedEvent(adUnitId, info);
        }];
    } else if (MAAdFormat.interstitial == adFormat || MAAdFormat.appOpen == adFormat || MAAdFormat.rewarded == adFormat) {
        [self fire:^{
            FGMaxFullscreenCallbacks *cb = [weakSelf fullscreenCallbacksFor:adFormat];
            if (cb.OnAdClickedEvent) cb.OnAdClickedEvent(adUnitId, info);
        }];
    } else {
        [self logInvalidAdFormat:adFormat];
    }
}

- (void)didDisplayAd:(MAAd *)ad {
    // BMLs do not support [DISPLAY] events in Unity
    MAAdFormat *adFormat = ad.format;
    if (![adFormat isFullscreenAd]) return;

    NSString *adUnitId = ad.adUnitIdentifier;
    FGMaxAdInfo *info = FGMaxInfoFor(ad);
    __weak FGMaxSdkIOS *weakSelf = self;
    // Plugin: không phải inter/app open thì coi là rewarded.
    MAAdFormat *routed = (MAAdFormat.interstitial == adFormat || MAAdFormat.appOpen == adFormat) ? adFormat : MAAdFormat.rewarded;
    [self fire:^{
        FGMaxFullscreenCallbacks *cb = [weakSelf fullscreenCallbacksFor:routed];
        if (cb.OnAdDisplayedEvent) cb.OnAdDisplayedEvent(adUnitId, info);
    }];
}

- (void)didFailToDisplayAd:(MAAd *)ad withError:(MAError *)error {
    MAAdFormat *adFormat = ad.format;
    if (![adFormat isFullscreenAd]) return;

    NSString *adUnitId = ad.adUnitIdentifier;
    FGMaxAdInfo *info = FGMaxInfoFor(ad);
    FGMaxErrorInfo *err = FGMaxErrFor(error);
    __weak FGMaxSdkIOS *weakSelf = self;
    MAAdFormat *routed = (MAAdFormat.interstitial == adFormat || MAAdFormat.appOpen == adFormat) ? adFormat : MAAdFormat.rewarded;
    [self fire:^{
        FGMaxFullscreenCallbacks *cb = [weakSelf fullscreenCallbacksFor:routed];
        if (cb.OnAdDisplayFailedEvent) cb.OnAdDisplayFailedEvent(adUnitId, err, info);
    }];
}

- (void)didHideAd:(MAAd *)ad {
    // BMLs do not support [HIDDEN] events in Unity
    MAAdFormat *adFormat = ad.format;
    if (![adFormat isFullscreenAd]) return;

    NSString *adUnitId = ad.adUnitIdentifier;
    FGMaxAdInfo *info = FGMaxInfoFor(ad);
    __weak FGMaxSdkIOS *weakSelf = self;
    MAAdFormat *routed = (MAAdFormat.interstitial == adFormat || MAAdFormat.appOpen == adFormat) ? adFormat : MAAdFormat.rewarded;
    [self fire:^{
        FGMaxFullscreenCallbacks *cb = [weakSelf fullscreenCallbacksFor:routed];
        if (cb.OnAdHiddenEvent) cb.OnAdHiddenEvent(adUnitId, info);
    }];
}

// Expand/collapse: FG không nghe (plugin chỉ UnityPause + forward).
- (void)didExpandAd:(MAAd *)ad {}

- (void)didCollapseAd:(MAAd *)ad {}

- (void)didRewardUserForAd:(MAAd *)ad withReward:(MAReward *)reward {
    MAAdFormat *adFormat = ad.format;
    if (adFormat != MAAdFormat.rewarded) {
        [self logInvalidAdFormat:adFormat];
        return;
    }

    NSString *adUnitId = ad.adUnitIdentifier;
    FGMaxAdInfo *info = FGMaxInfoFor(ad);
    FGMaxReward *r = [[FGMaxReward alloc] initWithLabel:(reward ? reward.label : @"") Amount:(reward ? reward.amount : 0)];
    __weak FGMaxSdkIOS *weakSelf = self;
    [self fire:^{
        FGMaxRewardedCallbacks *cb = weakSelf.RewardedCallbacks;
        if (cb.OnAdReceivedRewardEvent) cb.OnAdReceivedRewardEvent(adUnitId, r, info);
    }];
}

- (void)didPayRevenueForAd:(MAAd *)ad {
    MAAdFormat *adFormat = ad.format;
    NSString *adUnitId = ad.adUnitIdentifier;
    FGMaxAdInfo *info = FGMaxInfoFor(ad);
    __weak FGMaxSdkIOS *weakSelf = self;

    if (MAAdFormat.banner == adFormat || MAAdFormat.leader == adFormat || MAAdFormat.mrec == adFormat) {
        [self fire:^{
            FGMaxAdViewCallbacks *cb = [weakSelf adViewCallbacksFor:adFormat];
            if (cb.OnAdRevenuePaidEvent) cb.OnAdRevenuePaidEvent(adUnitId, info);
        }];
    } else if (MAAdFormat.interstitial == adFormat || MAAdFormat.appOpen == adFormat || MAAdFormat.rewarded == adFormat) {
        [self fire:^{
            FGMaxFullscreenCallbacks *cb = [weakSelf fullscreenCallbacksFor:adFormat];
            if (cb.OnAdRevenuePaidEvent) cb.OnAdRevenuePaidEvent(adUnitId, info);
        }];
    } else {
        [self logInvalidAdFormat:adFormat];
    }
}

@end

#endif // FGSDK_HAS_MAX
