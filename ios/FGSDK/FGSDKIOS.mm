//
//  FGSDKIOS.mm — impl entry point + facade. Mirror KA/FGSDK.kt + FGSDKCore.kt + FGSDK*.kt (U:Public/FGSDK.cs 4.1.1-beta.3).
//  Vòng đời: identity → funnel Begin → subscribe OnSDKReady (Awake) → InitSDK (Start) → consent → [hẹn 20s → ConsentInitComplete
//  → OnInitTracking] → ready (state machine) hoặc timeout 20s tính từ lúc consent xong (ép SetReady) → OnSDKReady →
//  `init_sdk` (chỉ Firebase) → funnel Done.
//  Route mọi API qua FGEvent::* bus (bus null = chưa init/guard tắt → no-op / giá trị an toàn, mirror Kotlin `?.invoke`).
//
#import "FGSDKIOS.h"

#import <QuartzCore/QuartzCore.h>   // CACurrentMediaTime (stopwatch int_time)
#import <UIKit/UIKit.h>             // UIScreen (GetMRecSize)

#import "config/FGConfigController.h"
#import "init/FGInitFunnel.h"
#import "init/FGInitStateMachine.h"
#import "consent/FGConsentManager.h"
#import "identity/FGIdentity.h"
#import "ads/FGAds.h"
#import "util/FGSDKDefines.h"         // FGSDK_HAS_MAX (subspec MAX)
#if FGSDK_HAS_MAX
#import <AppLovinSDK/AppLovinSDK.h>   // showMediationDebugger (QA)
#endif
#import "util/FGConstValue.h"
#import "util/FGInternalData.h"
#import "util/FGLogHelper.h"
#import "util/FGMainThreadDispatcher.h"
#import "util/FGInternetChecker.h"
#import "util/FGPlayerprefHelper.h"
#import "tracking/FGAnalyticsController.h"
#import "remoteconfig/FGRemoteConfigFirebase.h"
#import "ads/FGAdsController.h"
#import "iap/FGIAPManager.h"
#import "deeplink/FGDeeplinkManager.h"
#import "auth/FGAuthManager.h"
#import "event/FGBannerRequest.h"
#import "event/FGEvent.h"
#include <exception>

/// U:FGSDK.cs:729 — `SDKReadyTimeoutCoroutine(20f)`, WaitForSecondsRealtime; 4.1.1-beta.1 bắt đầu đếm lúc consent xong.
static const int kSDKReadyTimeoutS = 20;

// U:FGSDK.cs:28-29
static NSString *const kPrefFirstInterEcpm  = @"fg_first_inter_ecpm";
static NSString *const kPrefFirstRewardEcpm = @"fg_first_reward_ecpm";

// State tĩnh (Kotlin object field). Toàn bộ chạm ở main thread (init flow + OnSDKReady + timeout).
static BOOL sStarted = NO;
static BOOL sAwoken = NO;
static BOOL sIsInit = NO;
static int sOnSDKReadyToken = 0;
// Stopwatch: chưa Start (OnSDKReady tới từ nhánh Awake trước InitSDK) → int_time = 0 như `_stopwatch == null`.
static CFTimeInterval sInitStartTime = 0;
static BOOL sStopwatchRunning = NO;

@interface FGSDKIOS ()
+ (void)subscribeSDKReady;
+ (void)startInitSDK;
+ (void)Init;
+ (void)onReadyTimeout;
+ (void)onConsentResult:(BOOL)isConsent isATTAuthorized:(BOOL)isATTAuthorized;
+ (void)onSDKReady;
+ (void)resetAOAction;
+ (NSString *)InitReason:(BOOL)success analysticOk:(BOOL)analysticOk maxOk:(BOOL)maxOk;
@end

// Convenience logs — build param cố định rồi → Firebase (mirror Kotlin `log()`): additionalParams ghi đè key trùng
// (`eventParams[key] = value`).
static void fgLog(NSString *name, NSMutableDictionary *base, FGParams extra) {
    if (extra.count > 0) [base addEntriesFromDictionary:extra];
    if (FGEvent::Tracking::LogEventWithParams) FGEvent::Tracking::LogEventWithParams(name, base);
}

// ⇔ `catch (Exception e) { FGLogHelper.Warning(...); return defaultValue; }` của FGEvent.RemoteConfig.Get (U:FGEvent.cs:113-161).
static NSString *fgExMessage(id e) {
    return [e isKindOfClass:NSException.class] ? (((NSException *)e).reason ?: ((NSException *)e).name) : [e description];
}

/// ⇔ `try { body } catch (Exception e) { onError(e.Message) }` — exception đi lên từ `invokeOrThrow` (NSException / C++).
static void FGSDKTry(void (^body)(void), void (^onError)(NSString *message)) {
    NSString *failure = nil;
    try {
        @try {
            body();
        } @catch (id ex) {
            failure = [ex isKindOfClass:NSException.class] ? (((NSException *)ex).reason ?: ((NSException *)ex).name)
                                                           : [ex description];
        }
    } catch (const std::exception &e) {
        failure = [NSString stringWithUTF8String:e.what()] ?: @"std::exception";
    } catch (...) {
        failure = @"unknown exception";
    }
    if (failure != nil) onError(failure);
}

/// Tên enum C# OpenAppAction (log).
static NSString *FGOpenAppActionName(OpenAppAction a) {
    switch (a) {
        case OpenAppActionATT:    return @"ATT";
        case OpenAppActionAds:    return @"Ads";
        case OpenAppActionReview: return @"Review";
        case OpenAppActionAO:     return @"AO";
        default:                  return @"NONE";
    }
}

static void FGRecordFirstEcpm(NSString *key, double revenue, NSString *label) {
    if ([FGPlayerprefHelper HasKey:key]) return;
    // Unity lưu `revenue.ToString(InvariantCulture)` rồi parse lại; NSNumber stringValue không theo locale (dấu chấm)
    // và đủ chữ số để đọc lại đúng giá trị double.
    [FGPlayerprefHelper SetString:key value:[@(revenue) stringValue]];
    FG_LOG(@"[FGSDK] first %@ eCPM recorded: %@", label, @(revenue));
}

/// ⇔ `double.TryParse(s, NumberStyles.Any, InvariantCulture, out v) ? v : -1`.
static double FGReadFirstEcpm(NSString *key) {
    NSString *s = [[FGPlayerprefHelper GetString:key defaultValue:@""]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (s.length == 0) return -1;
    NSScanner *scanner = [NSScanner scannerWithString:s]; // locale nil = dấu chấm thập phân, không theo máy
    double v = 0;
    if ([scanner scanDouble:&v] && scanner.isAtEnd) return v;
    return -1;
}

/** ObjC block → std::function cho bus FGEvent::Ads (nil → rỗng, ≈ Kotlin callback null). */
static std::function<void()> fgFn(void (^_Nullable block)(void)) {
    if (!block) return nullptr;
    void (^heap)(void) = [block copy]; // block có thể còn trên stack — copy trước khi lambda giữ lâu
    return [heap] { heap(); };
}

static std::function<void(NSString *)> fgReasonFn(void (^_Nullable block)(NSString *)) {
    if (!block) return nullptr;
    void (^heap)(NSString *) = [block copy];
    return [heap](NSString *reason) { heap(reason); };
}

@implementation FGSDKIOS

// ── core getters / openAppAction ─────────────────────────────────────────────
+ (BOOL)isInit { return sIsInit; }

+ (NSString *)sdkVersion { return [FGConstValue SdkVersion]; }

+ (OpenAppAction)openAppAction { return [FGAds openAppAction]; }
+ (void)setOpenAppAction:(OpenAppAction)value { [FGAds setOpenAppAction:value]; }

// ── Vòng đời ─────────────────────────────────────────────────────────────────
+ (void)initSDK {
    if (!NSThread.isMainThread) {
        // Unity chạy Awake/Start trên main; mọi state vòng đời ở đây chỉ chạm trên main.
        dispatch_async(dispatch_get_main_queue(), ^{ [FGSDKIOS initSDK]; });
        return;
    }
    if (sStarted) return;
    sStarted = YES;

    // U:FGSDK.cs:661-663 — trước consent và trước mọi SDK: AF/Firebase/MAX đều cần user_id lúc init; funnel bắt đầu đếm
    // giờ (launch_index +1) trước khi Firebase Prepare chạy trong FGAnalyticsController register.
    [FGIdentity Initialize];
    [FGInitFunnel Begin];

    // Đăng ký module đúng THỨ TỰ Android FGSDK.kt (FGActivityTracker → iOS FGViewControllerTracker lấy top VC on-demand
    // nên KHÔNG cần register — README adaptation).
    [FGAnalyticsController register];     // §9 — subscribe OnInitTracking + wire bus tracking
    [FGRemoteConfigFirebase register];   // §10
    [FGAdsController register];           // §7 — ads init theo ConsentInitComplete (U:FGAdsController.cs:29)
    [FGIAPManager register];             // §11
    [FGDeeplinkManager register];        // §12
    [FGAuthManager register];            // §13
    [FGInternetChecker start];           // U: AutoStart AfterSceneLoad — độc lập config

    [self subscribeSDKReady];
    [self startInitSDK];
}

/** U:FGSDK.cs:640-646 — subscribe TRƯỚC khi check; đã ready sẵn → gỡ subscribe rồi gọi thẳng. */
+ (void)subscribeSDKReady {
    if (sAwoken) return;
    sAwoken = YES;
    sOnSDKReadyToken = FGEvent::InitEvent::OnSDKReady.add([] { [FGSDKIOS onSDKReady]; });
    FGEvent::Ads::ResetAOAction.add([] { [FGSDKIOS resetAOAction]; });
    if ([FGInitStateMachine IsReady]) {
        FGEvent::InitEvent::OnSDKReady.remove(sOnSDKReadyToken);
        [self onSDKReady];
    }
}

/** U:FGSDK.cs:659-672 (InitSDK). */
+ (void)startInitSDK {
    FGMainConfig *config = FGConfigController.MainConfig;
    if (config == nil) {
        // Unity return im lặng; log thêm để biết vì sao SDK không chạy.
        [FGLogHelper Error:@"[SDK] MainConfig null → KHÔNG init (thiếu/parse lỗi fg_main_config.json)"];
        return;
    }
    [FGLogHelper Log:@"[SDK] Start"];
    FG_LOG(@"[SDK] fg_main_config %@ — sdk_version %@",
           FGConfigController.IsV1 ? @"v1 (map → v2)"
                                   : [NSString stringWithFormat:@"v%ld", (long)config.configVersion],
           [self sdkVersion]);
    sInitStartTime = CACurrentMediaTime();
    sStopwatchRunning = YES;

    // 4.1.1-beta.1: lưới 20s KHÔNG hẹn ở đây nữa — hẹn trong callback consent (form / ATT có thể giữ user lâu).
    [self Init];
}

/**
 * U:FGSDK.cs:674-687. QD6 (giữ 100%, ⚠️1): ép `SetReady(Analystic|Ads)` → `init_sdk` gần như luôn success="true",
 * reason="none". Gỡ subscribe TRƯỚC SetReady để OnSDKReady của state machine (bắn cho subscriber khác) không gọi lại
 * FGSDKIOS → init_sdk đúng 1 lần, và cờ đã set nên ready thật về sau không bắn lần 2.
 */
+ (void)onReadyTimeout {
    if (sIsInit) return;
    FG_WARN(@"[SDK] OnSDKReady not called after %ds — forcing ready. State: Analystic=%@ | Ads=%@",
            kSDKReadyTimeoutS,
            [FGInitStateMachine IsAnalysticReady] ? @"✅" : @"❌",
            [FGInitStateMachine IsMaxReady] ? @"✅" : @"❌");
    FGEvent::InitEvent::OnSDKReady.remove(sOnSDKReadyToken);
    [FGInitStateMachine SetReady:(FGInitState)(FGInitStateAnalystic | FGInitStateAds)];
    [self onSDKReady];
}

/** U:FGSDK.cs:689-725. */
+ (void)Init {
    [FGLogHelper Log:@"[SDK] Init — platform: iOS"];
    [FGConsentManager RequestConsent:^(BOOL isConsent, BOOL isATTAuthorized) {
        FG_LOG(@"[SDK] Consent result — isConsent: %@, isATTAuthorized: %@",
               FG_BOOLSTR(isConsent), FG_BOOLSTR(isATTAuthorized));
        [FGMainThreadDispatcher enqueue:^{
            // U:FGSDK.cs:729 — lưới 20s tính từ lúc consent xong, hẹn TRƯỚC ConsentInitComplete.
            [FGMainThreadDispatcher postDelayed:(int64_t)kSDKReadyTimeoutS * 1000 action:^{ [FGSDKIOS onReadyTimeout]; }];
            [FGSDKIOS onConsentResult:isConsent isATTAuthorized:isATTAuthorized];
        }];
    }];
}

/**
 * Thứ tự 4.1.0: ads (ConsentInitComplete) TRƯỚC tracking (OnInitTracking), mỗi bên try/catch riêng — Firebase treo
 * không chặn ads. Exception đi lên như C# multicast (`invokeOrThrow`).
 */
+ (void)onConsentResult:(BOOL)isConsent isATTAuthorized:(BOOL)isATTAuthorized {
    FGSDKTry(^{
        FGEvent::InitEvent::ConsentInitComplete.invokeOrThrow(isConsent);
    }, ^(NSString *message) {
        FG_ERR(@"[SDK] Ads initialization failed: %@", message);
    });

    FGSDKTry(^{
        FGEvent::Tracking::OnInitTracking.invokeOrThrow(isConsent, isATTAuthorized);
    }, ^(NSString *message) {
        FGEvent::Consent::OnConsentFailed.invoke();
        FG_ERR(@"[SDK] Tracking initialization failed: %@", message);
    });
}

/** U:FGSDK.cs:750-791 — bắn `init_sdk` (CHỈ Firebase) → funnel Done → `isInit = YES`. */
+ (void)onSDKReady {
    // Unity không cần guard (luôn tới đúng 1 lần nhờ gỡ subscribe); giữ guard phòng gọi chồng.
    if (sIsInit) return;
    float elapsedTime = 0.0f;
    if (sStopwatchRunning) {
        sStopwatchRunning = NO;
        long long elapsedMs = (long long)((CACurrentMediaTime() - sInitStartTime) * 1000.0); // ⇔ ElapsedMilliseconds
        elapsedTime = (float)elapsedMs / 1000.0f;
    }

    BOOL success = [FGInitStateMachine IsReady];
    NSString *reason = [self InitReason:success
                            analysticOk:[FGInitStateMachine IsAnalysticReady]
                                  maxOk:[FGInitStateMachine IsMaxReady]];

    FG_LOG(@"[SDK] OnSDKReady | success=%@ | reason=%@ | time=%.2fs", FG_BOOLSTR(success), reason, elapsedTime);

    // int_time giữ kiểu float như Unity (Firebase nhận double của giá trị float).
    NSDictionary *initParams = @{
        @"success":     success ? @"true" : @"false",
        @"int_time":    [NSNumber numberWithFloat:elapsedTime],
        @"reason":      reason,
        @"sdk_version": [FGConstValue SdkVersion],
    };

    [FGMainThreadDispatcher enqueue:^{
        if (FGEvent::Tracking::LogEventWithParams) {
            FGEvent::Tracking::LogEventWithParams([FGConstValue InitSDK], initParams);
        }
    }];

    [FGInitFunnel Complete:FGInitFunnelStepDone]; // U:FGSDK.cs:789
    sIsInit = YES;
}

/** U:FGSDK.cs:736-746. */
+ (NSString *)InitReason:(BOOL)success analysticOk:(BOOL)analysticOk maxOk:(BOOL)maxOk {
    if (success) return @"none";
    if (!analysticOk && !maxOk) return @"mediation_fail,analytic_fail";
    if (!maxOk) return @"mediation_fail";
    if (!analysticOk) return @"analytic_fail";
    return @"none";
}

/** U:FGSDK.cs:766-777 — đang NONE thì thôi; còn lại chờ 4s (ignoreFullScreenAdsTime, đếm realtime) rồi về NONE. */
+ (void)resetAOAction {
    FG_LOG(@"reset appopen ads %@", FGOpenAppActionName([FGAds openAppAction]));
    if ([FGAds openAppAction] == OpenAppActionNONE) return;
    int64_t delayMs = (int64_t)([FGConstValue ignoreFullScreenAdsTime] * 1000); // 4000ms
    [FGMainThreadDispatcher postDelayed:delayMs action:^{
        [FGAds setOpenAppAction:OpenAppActionNONE];
        FG_LOG(@"reset appopen ads %@", FGOpenAppActionName([FGAds openAppAction]));
    }];
}

// ── Identity / attribution (U:FGSDK.cs:551-571) ─────────────────────────────────
+ (NSString *)GetUserId { return FGIdentity.UserId; }

+ (BOOL)IsFromUACampaign { return FGAttribution.Source == FGUserSourceCampaign; }

+ (FGUserSource)GetUserSource { return FGAttribution.Source; }

+ (NSString *)GetMediaSource { return FGAttribution.MediaSource; }

+ (NSString *)GetCampaignName { return FGAttribution.Campaign; }

// ── First Ad eCPM (U:FGSDK.cs:27-58) ─────────────────────────────────────────────
+ (void)RecordFirstInterEcpm:(double)revenue { FGRecordFirstEcpm(kPrefFirstInterEcpm, revenue, @"inter"); }

+ (void)RecordFirstRewardEcpm:(double)revenue { FGRecordFirstEcpm(kPrefFirstRewardEcpm, revenue, @"reward"); }

+ (double)GetFirstInterEcpm { return FGReadFirstEcpm(kPrefFirstInterEcpm); }

+ (double)GetFirstRewardEcpm { return FGReadFirstEcpm(kPrefFirstRewardEcpm); }

// ── Consent / privacy ─────────────────────────────────────────────────────────
+ (void)ShowPrivacyOptionsForm:(void (^)(BOOL))onFormShown { [FGConsentManager ShowPrivacyOptionsForm:onFormShown]; }

+ (BOOL)IsConsentFormAvailable { return [FGConsentManager IsConsentFormAvailable]; }

+ (BOOL)CanRequestAds { return [FGConsentManager CanRequestAds]; }

+ (BOOL)HasConsentForAds { return [FGConsentManager HasConsentForAds]; }

+ (void)ResetConsentState { [FGConsentManager ResetConsentState]; }

// ── Remove ads state ──────────────────────────────────────────────────────────
+ (BOOL)IsRemoveAds { return FGInternalData.IsRemoveAds; }

// ── §4.1 Tracking ────────────────────────────────────────────────────────────
+ (void)LogEvent:(NSString *)eventName {
    if (FGEvent::Tracking::LogEvent) FGEvent::Tracking::LogEvent(eventName);
}
+ (void)LogEvent:(NSString *)eventName parameters:(FGParams)parameters {
    if (FGEvent::Tracking::LogEventWithParams) FGEvent::Tracking::LogEventWithParams(eventName, parameters);
}
+ (void)LogEvent:(NSString *)eventName provider:(ProviderType)provider {
    if (FGEvent::Tracking::LogEventProvider) FGEvent::Tracking::LogEventProvider(eventName, provider);
}
+ (void)LogEvent:(NSString *)eventName providers:(std::vector<ProviderType>)providers {
    if (FGEvent::Tracking::LogEventProviders) FGEvent::Tracking::LogEventProviders(eventName, providers);
}
+ (void)LogEvent:(NSString *)eventName parameters:(FGParams)parameters provider:(ProviderType)provider {
    if (FGEvent::Tracking::LogEventWithProvider) FGEvent::Tracking::LogEventWithProvider(eventName, parameters, provider);
}
+ (void)LogEvent:(NSString *)eventName parameters:(FGParams)parameters providers:(std::vector<ProviderType>)providers {
    if (FGEvent::Tracking::LogEventWithProviders) FGEvent::Tracking::LogEventWithProviders(eventName, parameters, providers);
}

+ (void)SetUserProperties:(FGParams)userProperties {
    if (FGEvent::Tracking::SetUserProperties) FGEvent::Tracking::SetUserProperties(userProperties);
}

+ (void)LogLevelStart:(NSInteger)level playCount:(NSInteger)playCount loseCount:(NSInteger)loseCount
             playMode:(NSString *)playMode additionalParams:(FGParams)additionalParams {
    fgLog(@"level_start", [@{
        @"level": @(level), @"play_count": @(playCount), @"lose_count": @(loseCount), @"play_mode": playMode,
    } mutableCopy], additionalParams);
}

+ (void)LogLevelEnd:(NSInteger)level playCount:(NSInteger)playCount loseCount:(NSInteger)loseCount
           playMode:(NSString *)playMode playDuration:(int64_t)playDuration success:(BOOL)success
             reason:(NSString *)reason additionalParams:(FGParams)additionalParams {
    fgLog(@"level_end", [@{
        @"level": @(level), @"play_mode": playMode, @"play_count": @(playCount), @"lose_count": @(loseCount),
        @"play_duration": @(playDuration), @"success": success ? @"true" : @"false", @"reason": reason,
    } mutableCopy], additionalParams);
}

+ (void)LogEarnResource:(NSString *)playMode level:(NSInteger)level itemType:(NSString *)itemType
                   name:(NSString *)name amount:(NSInteger)amount earnPlacement:(NSString *)earnPlacement
                   item:(NSString *)item booster:(NSString *)booster balance:(NSInteger)balance
       additionalParams:(FGParams)additionalParams {
    fgLog(@"resource_source", [@{
        @"play_mode": playMode, @"level": @(level), @"item_type": itemType, @"name": name, @"amount": @(amount),
        @"earn_placement": earnPlacement, @"item": item, @"booster": booster, @"balance": @(balance),
    } mutableCopy], additionalParams);
}

+ (void)LogSpendResource:(NSString *)playMode level:(NSInteger)level itemType:(NSString *)itemType
                    name:(NSString *)name amount:(NSInteger)amount spendPlacement:(NSString *)spendPlacement
             spendReason:(NSString *)spendReason item:(NSString *)item booster:(NSString *)booster
                 balance:(NSInteger)balance additionalParams:(FGParams)additionalParams {
    fgLog(@"resource_sink", [@{
        @"play_mode": playMode, @"level": @(level), @"item_type": itemType, @"name": name, @"amount": @(amount),
        @"spend_placement": spendPlacement, @"spend_reason": spendReason, @"item": item, @"booster": booster, @"balance": @(balance),
    } mutableCopy], additionalParams);
}

+ (void)LogTutorial:(NSString *)actionName actionValue:(NSString *)actionValue
   additionalParams:(FGParams)additionalParams {
    fgLog(@"tut_action", [@{ @"name": actionName, @"value": actionValue } mutableCopy], additionalParams);
}

+ (void)LogShopEnter {
    if (FGEvent::Tracking::LogShopEnter) FGEvent::Tracking::LogShopEnter();
}

+ (void)LogLoadingStart:(NSString *)placement additionalParams:(FGParams)additionalParams {
    fgLog(@"loading_start", [@{ @"placement": placement } mutableCopy], additionalParams);
}

+ (void)LogLoadingEnd:(NSString *)placement isLoad:(BOOL)isLoad loadTime:(double)loadTime
     additionalParams:(FGParams)additionalParams {
    fgLog(@"loading_finish", [@{
        @"placement": placement, @"is_load": @(isLoad ? 1 : 0), @"value": @(loadTime),
    } mutableCopy], additionalParams);
}

+ (void)LogIAPShow:(NSString *)playMode level:(double)level location:(NSString *)location
              type:(NSString *)type productId:(NSString *)productId additionalParams:(FGParams)additionalParams {
    fgLog(@"iap_show", [@{
        @"play_mode": playMode, @"level": @(level), @"location": location, @"type": type, @"product_id": productId,
    } mutableCopy], additionalParams);
}

+ (void)LogIAPClick:(NSString *)playMode level:(double)level location:(NSString *)location
               type:(NSString *)type productId:(NSString *)productId additionalParams:(FGParams)additionalParams {
    fgLog(@"iap_click", [@{
        @"play_mode": playMode, @"level": @(level), @"location": location, @"type": type, @"product_id": productId,
    } mutableCopy], additionalParams);
}

// ── §4.2 Ads (U:Public/FGSDK.cs:329-397) — route qua FGEvent::Ads; bus rỗng → no-op (giữ 100% Unity) ─────────────
+ (void)LoadInterstitial:(NSString *)group {
    if (FGEvent::Ads::LoadInterstitial) FGEvent::Ads::LoadInterstitial(group);
}

+ (void)LoadAppOpen:(NSString *)group {
    if (FGEvent::Ads::LoadAppOpen) FGEvent::Ads::LoadAppOpen(group);
}

+ (void)LoadBanner {
    if (FGEvent::Ads::LoadBanner) FGEvent::Ads::LoadBanner();
}

+ (BOOL)IsInterstitialReady:(NSString *)group {
    return FGEvent::Ads::IsInterstitialReady ? FGEvent::Ads::IsInterstitialReady(group) : NO;
}

+ (BOOL)IsAppOpenReady:(NSString *)group {
    return FGEvent::Ads::IsAppOpenReady ? FGEvent::Ads::IsAppOpenReady(group) : NO;
}

+ (void)ShowInterstitial:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
                   group:(NSString *)group parameters:(FGParams)parameters
  onInterstitialComplete:(void (^)(void))onInterstitialComplete {
    if (!FGEvent::Ads::ShowInterstitial) return;
    FGEvent::Ads::ShowInterstitial(placement, playMode, currentLevel, group, parameters, fgFn(onInterstitialComplete));
}

+ (void)ShowRewarded:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
          onRewarded:(void (^)(void))onRewarded parameters:(FGParams)parameters
            onFailed:(void (^)(NSString *))onFailed {
    if (!FGEvent::Ads::ShowRewarded) return;
    FGEvent::Ads::ShowRewarded(placement, playMode, currentLevel, fgFn(onRewarded), parameters, fgReasonFn(onFailed));
}

+ (BOOL)IsRewardedReady {
    return FGEvent::Ads::IsRewardedReady ? FGEvent::Ads::IsRewardedReady() : NO;
}

+ (void)LoadRewarded {
    if (FGEvent::Ads::LoadRewarded) FGEvent::Ads::LoadRewarded();
}

/// Gọi lúc nào cũng được — kể cả trước khi SDK ready hay khi banner chưa load xong (Unity 4.1.2). Ý muốn được ghi
/// ngay ở đây, trước khi chạm bus: ads chỉ init sau consent nên lệnh của màn đầu game rất hay rơi vào lúc
/// FGEvent::Ads::ShowBanner còn rỗng, bỏ đi là banner không bao giờ lên.
+ (void)ShowBanner:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
        parameters:(FGParams)parameters {
    [FGBannerRequest Show:placement playMode:playMode level:currentLevel parameters:parameters];
    if (FGEvent::Ads::ShowBanner) FGEvent::Ads::ShowBanner(placement, playMode, currentLevel, parameters);
}

+ (void)HideBanner {
    [FGBannerRequest Hide];
    if (FGEvent::Ads::HideBanner) FGEvent::Ads::HideBanner();
}

+ (void)ShowAppOpen:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
              group:(NSString *)group parameters:(FGParams)parameters {
    if (FGEvent::Ads::ShowAppOpen) FGEvent::Ads::ShowAppOpen(placement, playMode, currentLevel, group, parameters);
}

// ── §4.3 MREC ────────────────────────────────────────────────────────────────
+ (void)LoadMRec {
    if (FGEvent::Ads::LoadMRec) FGEvent::Ads::LoadMRec();
}

+ (void)ShowMRec:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
      parameters:(FGParams)parameters {
    if (FGEvent::Ads::ShowMRec) FGEvent::Ads::ShowMRec(placement, playMode, currentLevel, parameters);
}

+ (void)ShowMRec:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
      adPosition:(NSInteger)adPosition parameters:(FGParams)parameters {
    if (FGEvent::Ads::ShowMRecPreset) FGEvent::Ads::ShowMRecPreset(placement, playMode, currentLevel, adPosition, parameters);
}

+ (void)ShowMRec:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
       screenPos:(CGPoint)screenPos parameters:(FGParams)parameters {
    if (FGEvent::Ads::ShowMRecAt) FGEvent::Ads::ShowMRecAt(placement, playMode, currentLevel, screenPos, parameters);
}

+ (void)UpdateMRecPosition:(CGPoint)screenPos {
    if (FGEvent::Ads::UpdateMRecPosition) FGEvent::Ads::UpdateMRecPosition(screenPos);
}

+ (void)UpdateMRecPositionPreset:(NSInteger)adPosition {
    if (FGEvent::Ads::UpdateMRecPositionPreset) FGEvent::Ads::UpdateMRecPositionPreset(adPosition);
}

+ (void)HideMRec {
    if (FGEvent::Ads::HideMRec) FGEvent::Ads::HideMRec();
}

+ (void)DestroyMRec {
    if (FGEvent::Ads::DestroyMRec) FGEvent::Ads::DestroyMRec();
}

+ (BOOL)IsMRecReady {
    return FGEvent::Ads::IsMRecReady ? FGEvent::Ads::IsMRecReady() : NO;
}

+ (CGPoint)GetMRecSize {
    CGFloat scale = UIScreen.mainScreen.scale; // ≈ DisplayMetrics.density Android (§7.7)
    return CGPointMake(300 * scale, 250 * scale);
}

// ── Native advance (U:FGSDK.cs:469-523) — bus FGEvent::Ads; thân iOS no-op ở FGAds ─────────────
+ (BOOL)IsNativeAdsAvailable {
    return FGEvent::Ads::IsNativeAdsAvailable ? FGEvent::Ads::IsNativeAdsAvailable() : NO;
}

+ (void)LoadNativeAd:(NSString *)group {
    if (FGEvent::Ads::LoadNativeAd) FGEvent::Ads::LoadNativeAd(group);
}

+ (BOOL)IsNativeAdReady:(NSString *)group {
    return FGEvent::Ads::IsNativeAdReady ? FGEvent::Ads::IsNativeAdReady(group) : NO;
}

+ (void)ShowNativeInter:(NSString *)group playMode:(NSString *)playMode level:(double)level
              placement:(NSString *)placement onClosed:(void (^)(void))onClosed {
    // Delegate rỗng → gọi onClosed ngay (hợp đồng "callback luôn chạy" của native, U:FGSDK.cs:491-495).
    if (!FGEvent::Ads::ShowNativeInter) {
        if (onClosed) onClosed();
        return;
    }
    FGEvent::Ads::ShowNativeInter(group, playMode, level, placement, fgFn(onClosed));
}

+ (void)ShowNativeInline:(NSString *)group playMode:(NSString *)playMode level:(double)level
               placement:(NSString *)placement {
    if (FGEvent::Ads::ShowNativeInline) FGEvent::Ads::ShowNativeInline(group, playMode, level, placement);
}

+ (void)HideNativeAd:(NSString *)group {
    if (FGEvent::Ads::HideNativeAd) FGEvent::Ads::HideNativeAd(group);
}

+ (void)SetNativeExpanded:(NSString *)group expanded:(BOOL)expanded {
    if (FGEvent::Ads::SetNativeExpanded) FGEvent::Ads::SetNativeExpanded(group, expanded);
}

+ (BOOL)IsNativeExpanded:(NSString *)group {
    return FGEvent::Ads::IsNativeExpanded ? FGEvent::Ads::IsNativeExpanded(group) : NO;
}

+ (void)RemoveAds { [self ActivateRemoveAds]; }

// ── §4.4 RemoteConfig ────────────────────────────────────────────────────────
+ (NSInteger)GetRemoteConfigInt:(NSString *)key defaultValue:(NSInteger)defaultValue {
    if (!FGEvent::RemoteConfig::GetInt) return defaultValue;
    @try {
        return FGEvent::RemoteConfig::GetInt(key, defaultValue);
    } @catch (id e) {
        FG_WARN(@"[RemoteConfig] Lỗi khi lấy giá trị int cho key: %@. Error: %@", key, fgExMessage(e));
        return defaultValue;
    }
}
+ (BOOL)GetRemoteConfigBool:(NSString *)key defaultValue:(BOOL)defaultValue {
    if (!FGEvent::RemoteConfig::GetBool) return defaultValue;
    @try {
        return FGEvent::RemoteConfig::GetBool(key, defaultValue);
    } @catch (id e) {
        // Quirk Unity (giữ): message ghi chữ "int" ở cả 3 getter (U:FGEvent.cs:140,156).
        FG_WARN(@"[RemoteConfig] Lỗi khi lấy giá trị int cho key: %@. Error: %@", key, fgExMessage(e));
        return defaultValue;
    }
}
+ (NSString *)GetRemoteConfigString:(NSString *)key defaultValue:(NSString *)defaultValue {
    if (!FGEvent::RemoteConfig::GetString) return defaultValue;
    @try {
        return FGEvent::RemoteConfig::GetString(key, defaultValue);
    } @catch (id e) {
        FG_WARN(@"[RemoteConfig] Lỗi khi lấy giá trị int cho key: %@. Error: %@", key, fgExMessage(e));
        return defaultValue;
    }
}
+ (BOOL)IsRemoteConfigReady {
    return FGEvent::RemoteConfig::IsRemoteConfigReady ? FGEvent::RemoteConfig::IsRemoteConfigReady() : NO;
}

// ── §4.5 IAP ─────────────────────────────────────────────────────────────────
/**
 * U:FGSDK.cs:581-584 — `FGEvent.Ads.RemoveAds?.Invoke()`. Handler ở FGAds (U:Ads/Main/FGAds.cs:104-114) idempotent:
 * đã IsRemoveAds → return; ngược lại set cờ + HideBanner.
 */
+ (void)ActivateRemoveAds {
    if (FGEvent::Ads::RemoveAds) {
        FGEvent::Ads::RemoveAds();
        return;
    }
    // SỬA (QD3, quirk mới AG2a#2): Unity chỉ gắn handler trong FGAds.Initialize → gọi lúc ads CHƯA wire (restore IAP
    // lúc mở app, config ads thiếu/chặn/enabled=false) là no-op, user đã trả tiền mất cờ. Vẫn lưu cờ để lần init ads
    // sau thấy (orchestrator/provider đọc FGInternalData.IsRemoveAds); không có gì đang hiện nên không cần HideBanner.
    FGInternalData.IsRemoveAds = YES;
}

/** U:FGSDK.cs:591-600 — module IAP không có (bus rỗng) → (false, "IAP module not available"). */
+ (void)BuyProduct:(NSString *)productId location:(NSString *)location playMode:(NSString *)playMode
             level:(NSInteger)level result:(void (^)(BOOL, NSString *))result {
    [self BuyProduct:productId location:location playMode:playMode level:level offerId:nil result:result];
}

+ (void)BuyProduct:(NSString *)productId location:(NSString *)location playMode:(NSString *)playMode
             level:(NSInteger)level offerId:(NSString *)offerId result:(void (^)(BOOL, NSString *))result {
    void (^heap)(BOOL, NSString *) = [result copy];
    if (FGEvent::IAP::BuyProduct) {
        FGEvent::IAP::BuyProduct(productId, location, playMode, level, offerId,
                                 [heap](BOOL success, NSString *tx) { if (heap) heap(success, tx); });
    } else if (heap) {
        heap(NO, @"IAP module not available");
    }
}

/** U:FGSDK.cs:602-612 — module IAP không có → (NotInitialized, "IAP module not available"). */
+ (void)Purchase:(NSString *)productId location:(NSString *)location playMode:(NSString *)playMode
           level:(NSInteger)level result:(void (^)(FGPurchaseStatus, NSString *))result {
    [self Purchase:productId location:location playMode:playMode level:level offerId:nil result:result];
}

+ (void)Purchase:(NSString *)productId location:(NSString *)location playMode:(NSString *)playMode
           level:(NSInteger)level offerId:(NSString *)offerId result:(void (^)(FGPurchaseStatus, NSString *))result {
    void (^heap)(FGPurchaseStatus, NSString *) = [result copy];
    if (FGEvent::IAP::Purchase) {
        FGEvent::IAP::Purchase(productId, location, playMode, level, offerId,
                               [heap](FGPurchaseStatus status, NSString *message) { if (heap) heap(status, message); });
    } else if (heap) {
        heap(FGPurchaseStatusNotInitialized, @"IAP module not available");
    }
}

/**
 * U:FGSDK.cs:614-618 — handler sync (như Unity) bọc vào bus dạng async. Đặt / thay / bỏ (nil) đều bắn
 * PurchaseHandlerChanged → manager giao lại đơn đang giữ. Đổi bus trên main (manager đọc trên main).
 */
+ (void)SetPurchaseHandler:(FGPurchaseHandler)handler {
    FGPurchaseHandler heap = [handler copy];
    [FGMainThreadDispatcher enqueue:^{
        if (heap) {
            FGEvent::IAP::PurchaseHandler = [heap](NSString *productId, NSString *orderId, std::function<void(BOOL)> done) {
                BOOL granted = heap(productId, orderId); // ném → manager bắt, coi như chưa nhận
                if (done) done(granted);
            };
        } else {
            FGEvent::IAP::PurchaseHandler = nullptr;
        }
        FGEvent::IAP::PurchaseHandlerChanged.invoke();
    }];
}

/** Bản async cho bridge (script trả lời sau): gọi `done(granted)` đúng 1 lần; chưa trả lời thì đơn "in-flight". */
+ (void)SetPurchaseHandlerAsync:(FGPurchaseHandlerAsync)handler {
    FGPurchaseHandlerAsync heap = [handler copy];
    [FGMainThreadDispatcher enqueue:^{
        if (heap) {
            FGEvent::IAP::PurchaseHandler = [heap](NSString *productId, NSString *orderId, std::function<void(BOOL)> done) {
                heap(productId, orderId, ^(BOOL granted) { if (done) done(granted); });
            };
        } else {
            FGEvent::IAP::PurchaseHandler = nullptr;
        }
        FGEvent::IAP::PurchaseHandlerChanged.invoke();
    }];
}

+ (void)RestorePurchases:(void (^)(BOOL))callback {
    if (FGEvent::IAP::RestorePurchase) {
        FGEvent::IAP::RestorePurchase([callback](BOOL success){ if (callback) callback(success); });
    } else if (callback) {
        callback(NO);
    }
}

+ (BOOL)ProductIsPurchased:(NSString *)productId {
    return FGEvent::IAP::IsPurchased ? FGEvent::IAP::IsPurchased(productId) : NO;
}
+ (NSInteger)GetProductPurchaseCount:(NSString *)productId {
    return FGEvent::IAP::GetPurchaseCount ? FGEvent::IAP::GetPurchaseCount(productId) : 0;
}
+ (NSString *)GetProductTitle:(NSString *)productId {
    return FGEvent::IAP::GetProductTitle ? FGEvent::IAP::GetProductTitle(productId) : @"";
}
+ (NSDictionary *)GetProductInfo:(NSString *)productId {
    return FGEvent::IAP::GetProductInfo ? FGEvent::IAP::GetProductInfo(productId) : nil;
}

+ (NSString *)GetProductPrice:(NSString *)productId {
    return FGEvent::IAP::GetProductPrice ? FGEvent::IAP::GetProductPrice(productId) : @"";
}

// ── §4.6 Deeplink ────────────────────────────────────────────────────────────
+ (NSArray *)GetDeeplinkResult {
    if (!FGEvent::Deeplink::OnRequestDeepLink) return nil;
    auto r = FGEvent::Deeplink::OnRequestDeepLink();
    if (!r.has_value()) return nil;                 // quirk 2 guard đã áp ở manager
    return @[r->first, @(r->second)];               // Pair<String,Int> → @[NSString, NSNumber]
}

+ (void)handleOpenURL:(NSURL *)url { [FGDeeplinkManager handleURL:url]; }

#pragma mark - QA

+ (void)showMediationDebugger {
#if FGSDK_HAS_MAX
    [FGMainThreadDispatcher enqueue:^{
        @try {
            [[ALSdk shared] showMediationDebugger];
            [FGLogHelper Log:@"showMediationDebugger: opened"];
        } @catch (NSException *e) {
            // MAX chưa init → không được để crash game.
            FG_WARN(@"showMediationDebugger lỗi: %@", e.reason);
        }
    }];
#else
    // Mediation Debugger là màn của AppLovin — app build không kèm subspec MAX thì không có gì để mở.
    FG_WARN(@"showMediationDebugger: app build không kèm AppLovin MAX (subspec FGSDK/MAX) — bỏ qua.");
#endif
}

// Giữ 100% Unity: nhánh không-Android của FGNativeJni.OpenAdInspector rỗng (U:Ads/Native/FGNativeJni.cs:239-243), không log.
+ (void)OpenAdInspector {}

@end
