//
//  FGAppsFlyerTrackingService.mm — mirror KA/tracking/appsflyer/FGAppsFlyerTrackingService.kt
//  (U:Analytics/Tracking/Providers/AppsFlyer/FGAppsFlyerTrackingService.cs 4.1.1-beta.3, nhánh UNITY_IOS).
//
//  Unity tách `AutoInit` (AfterSceneLoad, trước consent: initSDK devKey/appId/delegate + deeplink) và `Initialize` (sau
//  consent: ATT wait, connector, CUID, startSDK). Port gộp vào `Initialize` như bản Android — AF iOS không gửi gì trước
//  `start` nên dời devKey/delegate xuống sau consent không đổi dữ liệu.
//
#import "FGAppsFlyerTrackingService.h"
#import "../FGTrackingEvent.h"
#import "../../config/FGConfigController.h"
#import "../../event/FGEvent.h"
#import "../../identity/FGAttribution.h"
#import "../../identity/FGIdentity.h"
#import "../../init/FGInitFunnel.h"
#import "../../util/FGCSharpFormat.h"
#import "../../util/FGConstValue.h"
#import "../../util/FGLogHelper.h"
#import "../../util/FGMainThreadDispatcher.h"
#include <cstring>

#if APPSFLYER_SDK_ENABLE
#import <AppsFlyerLib/AppsFlyerLib.h>
// AppsFlyerConsent chỉ khai trong header Swift của framework (AppsFlyerLib.h chỉ @class) — ObjC++ không tự kéo module.
#if __has_include(<AppsFlyerLib/AppsFlyerLib-Swift.h>)
#import <AppsFlyerLib/AppsFlyerLib-Swift.h>
#endif
#import <PurchaseConnector/PurchaseConnector.h>
#endif

static NSString *FGAFExMessage(id e) {
    return [e isKindOfClass:NSException.class] ? (((NSException *)e).reason ?: ((NSException *)e).name) : [e description];
}

/// `ContainsKey ? data[k]?.ToString() : ""` — NSNull (JSON null) → nil như C# null.
static NSString *_Nullable FGAFRead(NSDictionary *data, NSString *key) {
    id v = data[key];
    if (v == nil) return @"";
    return [FGCSharpFormat ToString:v];
}

#if APPSFLYER_SDK_ENABLE
@interface FGAppsFlyerTrackingService () <AppsFlyerLibDelegate, AppsFlyerDeepLinkDelegate, AppsFlyerPurchaseRevenueDelegate>
#else
@interface FGAppsFlyerTrackingService ()
#endif
- (instancetype)initPrivate;
- (void)SignalReady;
#if APPSFLYER_SDK_ENABLE
- (void)LogAdRevenueHook:(NSString *)network isAdmob:(BOOL)isAdmob currency:(NSString *)currency
                 revenue:(double)revenue format:(NSString *)format adUnit:(NSString *)adUnit;
- (void)StartPurchaseConnector;
- (void)OnDeepLink:(AppsFlyerDeepLinkResult *)result;
#endif
@end

@implementation FGAppsFlyerTrackingService {
    BOOL _isInitialized;
    /// AppsFlyer chỉ được tính "đã về" đúng 1 lần (singleton sống suốt tiến trình).
    BOOL _hasSignalledReady;
}

+ (FGAppsFlyerTrackingService *)Instance {
    static FGAppsFlyerTrackingService *instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[FGAppsFlyerTrackingService alloc] initPrivate]; });
    return instance;
}

- (instancetype)initPrivate { return [super init]; }

- (NSNumber *)providerType { return @(ProviderTypeAppsFlyer); }

- (void)SignalReady {
    if (_hasSignalledReady) return;
    _hasSignalledReady = YES;
    FGEvent::Tracking::OnProviderReady.invoke(ProviderTypeAppsFlyer);
}

- (void)Initialize:(BOOL)isConsent isATTAuthorized:(BOOL)isATTAuthorized {
#if APPSFLYER_SDK_ENABLE
    if (_isInitialized) return;
    _isInitialized = YES;

    // Singleton sống suốt tiến trình; AppsFlyerLib.delegate / deepLinkDelegate / purchaseRevenueDelegate là weak.
    FGAppsFlyerTrackingService *sf = self;
    @try {
        // U:…:56-67 — config v2 `appsflyer.devKey` + `appsflyer.iosAppId`.
        FGMainConfig *cfg = FGConfigController.MainConfig;
        NSString *devKey = cfg.appsflyer.devKey;
        if (cfg == nil || cfg.appsflyer == nil || devKey.length == 0) {
            [FGLogHelper Error:@"[AppsFlyer] AutoInit failed: config or appsflyer is null."];
        } else {
            NSString *appId = cfg.appsflyer.iosAppId;
            FG_LOG(@"[AppsFlyer] AutoInit with devKey: %@ and appId: %@", devKey, appId ?: @"");
            AppsFlyerLib *af = [AppsFlyerLib shared];
            af.appsFlyerDevKey = devKey;
            af.appleAppID = appId ?: @"";
            af.delegate = sf;
            af.deepLinkDelegate = sf;

            // U:…:81-84 (UNITY_IOS) — start chờ tối đa 60s cho user trả lời ATT (IDFA vào dòng install nếu cho phép).
            [af waitForATTUserAuthorizationWithTimeoutInterval:60];
            FG_LOG(@"[AppsFlyer] ATT authorized: %@", FG_BOOLSTR(isATTAuthorized));

            // LỆCH CÓ CHỦ Ý (QD4-4): Unity có SetConsent nhưng không ai gọi → AF không bao giờ nhận setConsentData.
            // Port vẫn gửi consent (rủi ro GDPR nếu bỏ).
            [sf SetConsent:isConsent isATTAuthorized:isATTAuthorized];

            // CUID phải set TRƯỚC start: đặt sau thì dòng install trong AF raw data không mang Customer User ID.
            af.customerUserID = FGIdentity.UserId;
            [af start];
            // U:…:113-114 — conversion data về mới tính là xong (success/fail), không về sau 10s → timeout.
            [FGInitFunnel Started:FGInitFunnelStepAppsFlyer];
            [FGInitFunnel StartTimeout:FGInitFunnelStepAppsFlyer];
            FG_LOG(@"[AppsFlyer] SDK started with UserId: %@", FGIdentity.UserId);

            // Hook ad revenue của port (ads gọi FGEvent::Tracking::LogAdRevenue ⇔ AppsFlyer.logAdRevenue trong provider ads
            // của Unity). nil = AppsFlyer chưa init → no-op.
            FGEvent::Tracking::LogAdRevenue = [sf](NSString *network, BOOL isAdmob, NSString *currency, double revenue,
                                                   NSString *format, NSString *adUnit) {
                [sf LogAdRevenueHook:network isAdmob:isAdmob currency:currency revenue:revenue format:format adUnit:adUnit];
            };

            // PurchaseConnector ROI360 (af_purchase tự bắn). Giữ sau start như bản đã chạy thật (Unity build connector
            // trước startSDK — thứ tự không đổi dữ liệu).
            [sf StartPurchaseConnector];
        }
    } @catch (id e) {
        FG_ERR(@"[AppsFlyer] Initialize lỗi: %@", FGAFExMessage(e));
    }
#endif
    [self SignalReady];
    FGEvent::InitEvent::AppsFlyerInitComplete.invoke();
    [FGLogHelper Log:@"[AppsFlyer] Initialized"];
}

- (void)LogEvent:(FGTrackingEvent *)trackingEvent {
#if APPSFLYER_SDK_ENABLE
    if (!_isInitialized || trackingEvent == nil) {
        FG_ERR(@"[FG Tracking] LogEvent failed: FGTracking is isInitialized = %@ or trackingEvent is null = %@.",
               FG_BOOLSTR(_isInitialized), FG_BOOLSTR(trackingEvent == nil));
        return;
    }

    NSDictionary<NSString *, NSString *> *parameters = [FGAppsFlyerTrackingService ToStringParams:trackingEvent.Parameters];

    if ([trackingEvent.EventName isEqualToString:FGConstValue.AF_Revenue]) {
        // Quirk Unity 4.1.0 (giữ 100%): log nói "SKIPPED" nhưng thực tế gửi logAdRevenue applovinmax/USD; thiếu key hoặc
        // af_revenue không phải double → ném (router chặn + log) ⇔ `(double)obj` / KeyNotFound / NullReference của C#.
        [FGLogHelper TrackingLog:@"[AppsFlyer] AF_Revenue SKIPPED — Connector handles it at native layer (both IAP4/IAP5). Avoid double count."];
        FGParams p = trackingEvent.Parameters;
        id rev = p[FGConstValue.AF_Revenue];
        if (rev == nil) [NSException raise:@"KeyNotFoundException" format:@"af_revenue"];
        if (![rev isKindOfClass:NSNumber.class] || strcmp([(NSNumber *)rev objCType], "d") != 0) {
            [NSException raise:@"InvalidCastException" format:@"af_revenue không phải double"];
        }
        NSString *adUnit = [FGCSharpFormat ToString:p[@"ad_revenue_ad_unit"]];
        if (adUnit == nil) [NSException raise:@"NullReferenceException" format:@"ad_revenue_ad_unit"];
        NSString *adType = [FGCSharpFormat ToString:p[@"ad_revenue_ad_type"]];
        if (adType == nil) [NSException raise:@"NullReferenceException" format:@"ad_revenue_ad_type"];

        AFAdRevenueData *logRevenue =
            [[AFAdRevenueData alloc] initWithMonetizationNetwork:@"applovinmax"
                                                mediationNetwork:AppsFlyerAdRevenueMediationNetworkTypeApplovinMax
                                             currencyIso4217Code:@"USD"
                                                    eventRevenue:@([(NSNumber *)rev doubleValue])];
        [[AppsFlyerLib shared] logAdRevenue:logRevenue
                       additionalParameters:@{ @"ad_revenue_ad_unit": adUnit, @"ad_revenue_ad_type": adType }];
    } else {
        [[AppsFlyerLib shared] logEvent:trackingEvent.EventName withValues:parameters];
    }

    if (FGLogHelper.Enabled) {
        NSMutableString *sb = [NSMutableString stringWithFormat:@"[AppsFlyer] Event: %@", trackingEvent.EventName];
        if (parameters.count > 0) {
            [sb appendString:@" | Params: "];
            [parameters enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
                [sb appendFormat:@"%@=%@ | ", k, v];
            }];
        } else {
            [sb appendString:@" | Params: (none)"];
        }
        [FGLogHelper TrackingLog:sb];
    }
#else
    if (trackingEvent == nil) return;
    FG_TLOG(@"[AppsFlyer][DISABLED] Event: %@ (SDK not enabled)", trackingEvent.EventName);
#endif
}

/**
 * U:…:231-250 — AppsFlyerConsent(isUserSubjectToGDPR=true, dataUsage=consent, adsPersonalization=consent&&ATT,
 * adStorage=consent).
 */
- (void)SetConsent:(BOOL)consent isATTAuthorized:(BOOL)isATTAuthorized {
#if APPSFLYER_SDK_ENABLE
    @try {
        BOOL canPersonalizeAds = consent && isATTAuthorized;
        AppsFlyerConsent *afConsent =
            [[AppsFlyerConsent alloc] initWithIsUserSubjectToGDPR:@YES
                                           hasConsentForDataUsage:@(consent)
                                  hasConsentForAdsPersonalization:@(canPersonalizeAds)
                                           hasConsentForAdStorage:@(consent)];
        [[AppsFlyerLib shared] setConsentData:afConsent];
        FG_LOG(@"[AppsFlyer] SetConsent — DataUsage: %@, AdsPersonalization: %@, ATT: %@",
               FG_BOOLSTR(consent), FG_BOOLSTR(canPersonalizeAds), FG_BOOLSTR(isATTAuthorized));
    } @catch (id e) {
        FG_ERR(@"[AppsFlyer] SetConsent failed: %@", FGAFExMessage(e));
    }
#else
    FG_LOG(@"[AppsFlyer - Consent]: %@, ATT: %@", FG_BOOLSTR(consent), FG_BOOLSTR(isATTAuthorized));
#endif
}

/** Quirk Unity (giữ): thân hàm bị comment hết → AppsFlyer không nhận user property. */
- (void)SetUserProperties:(FGParams)userpropertiesParam {}

/** Unity không có nơi gọi. */
- (void)SaveUserId:(NSString *)userId {
#if APPSFLYER_SDK_ENABLE
    if (!_isInitialized) {
        [FGLogHelper Error:@"[AppsFlyer] Not initialized: Cannot save userId!"];
        return;
    }
    if (userId.length == 0) {
        [FGLogHelper Error:@"[AppsFlyer] - UserId is empty: Cannot save!"];
        return;
    }
    @try {
        [AppsFlyerLib shared].customerUserID = userId;
        FG_TLOG(@"[AppsFlyer] - Saved userId: %@", userId);
    } @catch (id e) {
        FG_ERR(@"[AppsFlyer] - Failed to save userId: %@", FGAFExMessage(e));
    }
#endif
}

+ (NSDictionary<NSString *, NSString *> *)ToStringParams:(FGParams)parameters {
    NSMutableDictionary<NSString *, NSString *> *out = [NSMutableDictionary dictionaryWithCapacity:parameters.count];
    [parameters enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
        out[k] = [FGCSharpFormat ToString:v] ?: @"";
    }];
    return out;
}

+ (void)HandleConversionData:(NSDictionary *)conversionData {
    if (conversionData == nil) {
        [FGLogHelper Warning:@"[AppsFlyer] onConversionDataSuccess: parsed data is null"];
        [FGInitFunnel Complete:FGInitFunnelStepAppsFlyer result:FGInitFunnel.Fail];
        return;
    }

    NSString *mediaSource = FGAFRead(conversionData, @"media_source");
    NSString *campaign = FGAFRead(conversionData, @"campaign");
    NSString *adGroup = FGAFRead(conversionData, @"adgroup");
    NSString *adSet = FGAFRead(conversionData, @"adset");
    NSString *adSetId = FGAFRead(conversionData, @"adset_id");
    NSString *afStatus = FGAFRead(conversionData, @"af_status");

    FG_LOG(@"[AppsFlyer] af_status=%@ | media_source=%@ | campaign=%@ | adgroup=%@",
           afStatus ?: @"", mediaSource ?: @"", campaign ?: @"", adGroup ?: @"");

    // U:…:411-414 — `af_status` chỉ khi khác rỗng.
    [FGInitFunnel Complete:FGInitFunnelStepAppsFlyer
                    result:FGInitFunnel.Success
                     extra:(afStatus.length > 0 ? @{ @"af_status": afStatus } : nil)];

    [FGAttribution Resolve:afStatus
             isFirstLaunch:[FGAttribution ReadBool:conversionData key:@"is_first_launch"]
               mediaSource:mediaSource
                  campaign:campaign];

    // Giá trị null (JSON null) giữ "null" → NSNull; Firebase SetUserProperties ghi "" (`Value?.ToString() ?? ""`).
    NSDictionary *paramUserproperties = @{
        @"media_source": mediaSource ?: (id)NSNull.null,
        @"campaign":     campaign ?: (id)NSNull.null,
        @"ad_group":     adGroup ?: (id)NSNull.null,
        @"adset_id":     adSetId ?: (id)NSNull.null,
        @"ad_set":       adSet ?: (id)NSNull.null,
    };
    if (FGEvent::Tracking::SetUserProperties) FGEvent::Tracking::SetUserProperties(paramUserproperties);
}

#if APPSFLYER_SDK_ENABLE

/**
 * Ad revenue từ provider ads: AFAdRevenueData(network, ApplovinMax|GoogleAdMob, currency, revenue) + { ad_type, ad_unit }
 * (U:Ads/Providers/Max/FGMaxAdsProvider.cs, Admob tương tự).
 */
- (void)LogAdRevenueHook:(NSString *)network isAdmob:(BOOL)isAdmob currency:(NSString *)currency
                 revenue:(double)revenue format:(NSString *)format adUnit:(NSString *)adUnit {
    @try {
        AppsFlyerAdRevenueMediationNetworkType mediation = isAdmob
            ? AppsFlyerAdRevenueMediationNetworkTypeGoogleAdMob
            : AppsFlyerAdRevenueMediationNetworkTypeApplovinMax;
        AFAdRevenueData *data = [[AFAdRevenueData alloc] initWithMonetizationNetwork:(network ?: @"")
                                                                    mediationNetwork:mediation
                                                                 currencyIso4217Code:(currency ?: @"")
                                                                        eventRevenue:@(revenue)];
        [[AppsFlyerLib shared] logAdRevenue:data
                       additionalParameters:@{ @"ad_type": format ?: @"", @"ad_unit": adUnit ?: @"" }];
    } @catch (id e) {
        FG_ERR(@"[AppsFlyer] logAdRevenue lỗi: %@", FGAFExMessage(e));
    }
}

/**
 * ROI360 PurchaseConnector: tự observe StoreKit → bắn af_purchase (sub + in-app) ⇔ autoLog subs + in-app của Unity.
 * StoreKit 1 (mặc định connector) — IAP port iOS chạy StoreKit 1; Unity đặt SK2 vì Unity IAP 5 (xem notes).
 */
- (void)StartPurchaseConnector {
    @try {
        PurchaseConnector *pc = [PurchaseConnector shared];
        pc.purchaseRevenueDelegate = self;
        pc.autoLogPurchaseRevenue = AFSDKAutoLogPurchaseRevenueOptionsAutoRenewableSubscriptions
                                  | AFSDKAutoLogPurchaseRevenueOptionsInAppPurchases;
#if APPSFLYER_CONNECTOR_SANDBOX
        pc.isSandbox = YES;
#endif
        [pc startObservingTransactions];
        [FGLogHelper Log:@"[AppsFlyer] - AppsFlyer Connector initialized successfully"];
    } @catch (id e) {
        FG_ERR(@"[AppsFlyer] - Failed to initialize AppsFlyer Connector: %@", FGAFExMessage(e));
    }
}

#pragma mark - AppsFlyerPurchaseRevenueDelegate

- (void)didReceivePurchaseRevenueValidationInfo:(NSDictionary *)validationInfo error:(NSError *)error {
    // U:…:442-448 — callback rỗng.
}

#pragma mark - AppsFlyerDeepLinkDelegate

- (void)didResolveDeepLink:(AppsFlyerDeepLinkResult *)result {
    FGAppsFlyerTrackingService *sf = self;
    [FGMainThreadDispatcher enqueue:^{ [sf OnDeepLink:result]; }];
}

/**
 * U:…:312-374 — chỉ xử lý deferred; iOS đọc tham số từ `click_event`. Quirk Unity (giữ): `deep_link_sub1` không parse →
 * luôn 0; có click_event là bắn kể cả `deep_link_value` rỗng (FGDeeplinkManager bỏ action rỗng).
 */
- (void)OnDeepLink:(AppsFlyerDeepLinkResult *)result {
    switch (result.status) {
        case AFSDKDeepLinkResultStatusFound: {
            AppsFlyerDeepLink *dl = result.deepLink;
            if (dl != nil && dl.isDeferred) {
                NSDictionary *p = dl.clickEvent;
                if (p.count > 0) {
                    NSString *deepLinkValue = p[@"deep_link_value"] != nil ? ([FGCSharpFormat ToString:p[@"deep_link_value"]] ?: @"") : @"";
                    NSString *sub1Str = p[@"deep_link_sub1"] != nil ? ([FGCSharpFormat ToString:p[@"deep_link_sub1"]] ?: @"0") : @"0";
                    FG_LOG(@"DeepLink sub1 value: %@", sub1Str);
                    FGEvent::Deeplink::OnDeferredDeepLinkReceived.invoke(deepLinkValue, 0);
                } else {
                    FG_WARN(@"[AppsFlyer] - Deferred deep link params are empty or invalid: %@", dl);
                }
            } else if (dl == nil) {
                [FGLogHelper Warning:@"[AppsFlyer] - Deferred deep link params are empty or invalid: null"];
            } else {
                FG_LOG(@"[AppsFlyer] - Received direct deep link (not deferred), skipping AppsFlyer processing. Deep link data: %@",
                       dl.clickEvent);
            }
            break;
        }
        case AFSDKDeepLinkResultStatusNotFound:
            [FGLogHelper Log:@"[AppsFlyer] - Deep link not found"];
            break;
        default:
            // Tên status Unity iOS map Failure → "ERROR".
            [FGLogHelper Error:@"[AppsFlyer] - Deep link error (status: ERROR)"];
            break;
    }
}

#pragma mark - AppsFlyerLibDelegate

/** Callback AF có thể ở thread khác — đưa về main như UnitySendMessage của Unity. */
- (void)onConversionDataSuccess:(NSDictionary *)conversionInfo {
    NSDictionary *copy = [conversionInfo copy];
    [FGMainThreadDispatcher enqueue:^{ [FGAppsFlyerTrackingService HandleConversionData:copy]; }];
}

- (void)onConversionDataFail:(NSError *)error {
    FG_LOG(@"[AppsFlyer] onConversionDataFail : %@", error.localizedDescription);
    [FGInitFunnel Complete:FGInitFunnelStepAppsFlyer result:FGInitFunnel.Fail];
}

- (void)onAppOpenAttribution:(NSDictionary *)attributionData {
    FG_LOG(@"[AppsFlyer] onAppOpenAttribution : %@", attributionData);
}

- (void)onAppOpenAttributionFailure:(NSError *)error {
    FG_LOG(@"[AppsFlyer] onAppOpenAttributionFailure : %@", error.localizedDescription);
}

#endif // APPSFLYER_SDK_ENABLE

@end
