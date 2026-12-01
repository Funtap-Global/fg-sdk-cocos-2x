//
//  FGFirebaseTrackingService.mm — mirror KA/tracking/firebase/FGFirebaseTrackingService.kt
//  (U:Analytics/Tracking/Providers/Firebase/FGFirebaseTrackingService.cs 4.1.1-beta.3).
//
//  `Prepare` chạy configure ở vòng main loop SAU (`post`) ⇔ `CheckAndFixDependenciesAsync().ContinueWithOnMainThread` của
//  Unity: `[FIRApp configure]` đồng bộ, chạy thẳng thì FirebaseInitComplete bắn ngay trong initSDK trước khi module sau kịp
//  đăng ký. Ai đăng ký muộn thì đọc `FGEvent::InitEvent::FirebaseReady`.
//
#import "FGFirebaseTrackingService.h"
#import "../FGTrackingEvent.h"
#import "../../consent/FGConsentManager.h"
#import "../../event/FGEvent.h"
#import "../../identity/FGIdentity.h"
#import "../../init/FGInitFunnel.h"
#import "../../util/FGCSharpFormat.h"
#import "../../util/FGInternetChecker.h"
#import "../../util/FGLogHelper.h"
#import "../../util/FGMainThreadDispatcher.h"
#import <FirebaseCore/FirebaseCore.h>
#import <FirebaseAnalytics/FirebaseAnalytics.h>
#include <cstring>

static const NSUInteger kMaxKey = 24;
static const NSUInteger kMaxValue = 36;

static NSString *FGExMessage(id e) {
    return [e isKindOfClass:NSException.class] ? (((NSException *)e).reason ?: ((NSException *)e).name) : [e description];
}

// Firebase app dùng chung tiến trình (C# static _appStarted/_appReady/_appDone/_onAppDone). Chỉ chạm trên main.
static BOOL sAppStarted = NO;
static BOOL sAppReady = NO;
static BOOL sAppDone = NO;
static NSMutableArray<dispatch_block_t> *sOnAppDone = nil;

@interface FGFirebaseTrackingService ()
- (void)SignalReady;
- (void)SetNetworkUserProperty:(NSString *)status;
- (void)ApplyConsent:(BOOL)isConsent;
+ (void)LogFunnelEvent:(NSString *)eventName parameters:(NSDictionary<NSString *, id> *)parameters;
@end

@implementation FGFirebaseTrackingService {
    BOOL _isInitialized;
    BOOL _isATTAuthorized;
    /// Firebase chỉ được tính "đã về" đúng 1 lần — báo 2 lần làm orchestrator đủ số sớm.
    BOOL _hasSignalledReady;
    BOOL _networkSubscribed;
}

- (NSNumber *)providerType { return @(ProviderTypeFirebase); }

- (void)SignalReady {
    if (_hasSignalledReady) return;
    _hasSignalledReady = YES;
    FGEvent::Tracking::OnProviderReady.invoke(ProviderTypeFirebase);
}

/** U:…:42-93 — Firebase app lên NGAY lúc mở app (trước consent); consent áp sau trong ApplyConsent. */
+ (void)Prepare {
    if (sAppStarted) return;
    sAppStarted = YES;
    [FGInitFunnel Started:FGInitFunnelStepFirebase];

    [FGMainThreadDispatcher post:^{
        BOOL faulted = NO;
        @try {
            // Host app có thể đã tự configure ở AppDelegate. Thiếu GoogleService-Info.plist → configure ném NSException.
            if ([FIRApp defaultApp] == nil) [FIRApp configure];
        } @catch (id e) {
            // ⇔ task.IsFaulted (U:…:52-59).
            faulted = YES;
            FG_ERR(@"[Firebase] CheckAndFixDependencies lỗi: %@ — skip mọi Firebase call.", FGExMessage(e));
        }

        if (!faulted && [FIRApp defaultApp] != nil) {
            @try {
                sAppReady = YES;
                [FGLogHelper Log:@"[Firebase] Ready"];

                // Không hồi tố (first_open đã log không mang user_id). Tên property là fg_user_id chứ không phải user_id —
                // Firebase giữ riêng tên đó, set vào bị từ chối im lặng. Set thẳng, không qua cắt 24/36.
                [FIRAnalytics setUserID:FGIdentity.UserId];
                [FIRAnalytics setUserPropertyString:FGIdentity.UserId forName:@"fg_user_id"];
                [FIRAnalytics setUserPropertyString:FGIdentity.LegacyDeviceId forName:@"legacy_device_id"];

                [FGInitFunnel AttachSink:^(NSString *eventName, NSDictionary<NSString *, id> *parameters) {
                    [FGFirebaseTrackingService LogFunnelEvent:eventName parameters:parameters];
                }];
                [FGInitFunnel Complete:FGInitFunnelStepFirebase];

                // CHỈ bật khi Firebase thực sự sẵn sàng — tín hiệu cho RemoteConfig (gọi Firebase trước lúc này là lỗi).
                FGEvent::InitEvent::FirebaseReady = true;
                FGEvent::InitEvent::FirebaseInitComplete.invoke();
            } @catch (id e) {
                // Unity: exception trong continuation làm mất _appDone (Initialize chờ mãi, tracking chờ timeout 10s).
                // Native: log rồi vẫn đi tiếp để ApplyConsent / SignalReady chạy.
                FG_ERR(@"[Firebase] Init exception: %@", FGExMessage(e));
            }
        } else if (!faulted) {
            FG_ERR(@"[Firebase] Init Failed: %@ — skip mọi Firebase call.", @"no FirebaseApp");
        }

        sAppDone = YES;
        NSArray<dispatch_block_t> *onDone = [sOnAppDone copy];
        sOnAppDone = nil;
        for (dispatch_block_t b in onDone) b();
    }];
}

/** U:…:95-108 — sau consent: chờ Prepare xong rồi ApplyConsent. */
- (void)Initialize:(BOOL)isConsent isATTAuthorized:(BOOL)isATTAuthorized {
    if (_isInitialized) return;
    _isATTAuthorized = isATTAuthorized;
    FG_LOG(@"[Firebase] Initialize Start — ATT authorized: %@", FG_BOOLSTR(isATTAuthorized));

    [FGFirebaseTrackingService Prepare];
    if (sAppDone) {
        [self ApplyConsent:isConsent];
        return;
    }
    // Provider sống suốt tiến trình (orchestrator giữ) → bắt strong.
    FGFirebaseTrackingService *sf = self;
    if (sOnAppDone == nil) sOnAppDone = [NSMutableArray array];
    [sOnAppDone addObject:[^{ [sf ApplyConsent:isConsent]; } copy]];
}

/** U:…:111-126. */
- (void)ApplyConsent:(BOOL)isConsent {
    if (sAppReady) {
        @try {
            _isInitialized = YES;
            [self SetConsent:isConsent isATTAuthorized:_isATTAuthorized];

            if (!_networkSubscribed) {
                _networkSubscribed = YES;
                FGFirebaseTrackingService *sf = self;
                FGEvent::Network::OnNetworkRestored.add([sf] { [sf SetNetworkUserProperty:@"online"]; });
                FGEvent::Network::OnNetworkLost.add([sf] { [sf SetNetworkUserProperty:@"offline"]; });
            }
            [self SetNetworkUserProperty:(FGInternetChecker.IsConnected ? @"online" : @"offline")];
        } @catch (id e) {
            FG_ERR(@"[Firebase] Init exception: %@", FGExMessage(e));
        }
    }

    // Luôn báo provider ready để init SDK không bị treo, kể cả khi Firebase fail.
    [self SignalReady];
}

/** U:…:128-132 — sink của FGInitFunnel: log thẳng Firebase, không qua orchestrator / router / mirror AppLovin. */
+ (void)LogFunnelEvent:(NSString *)eventName parameters:(NSDictionary<NSString *, id> *)parameters {
    if (FGLogHelper.Enabled) {
        // C# `string.Join(", ", Dictionary)` in từng KeyValuePair dạng "[key, value]".
        NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:parameters.count];
        [parameters enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
            [parts addObject:[NSString stringWithFormat:@"[%@, %@]", k, [FGCSharpFormat ToString:v] ?: @""]];
        }];
        [FGLogHelper TrackingLog:[NSString stringWithFormat:@"[Firebase] Event: %@ | Params: %@", eventName,
                                                             [parts componentsJoinedByString:@", "]]];
    }
    NSDictionary<NSString *, id> *firebaseParams = [FGFirebaseTrackingService ConvertParameters:parameters];
    [FIRAnalytics logEventWithName:eventName parameters:(firebaseParams.count == 0 ? nil : firebaseParams)];
}

- (void)LogEvent:(FGTrackingEvent *)trackingEvent {
    if (!_isInitialized || trackingEvent == nil) return;
    NSString *name = trackingEvent.EventName;
    if (name.length == 0) return;

    FGParams parameters = trackingEvent.Parameters;
    if (parameters.count == 0) {
        FG_TLOG(@"[Firebase] Event: %@", name);
        [FIRAnalytics logEventWithName:name parameters:nil];
        return;
    }

    NSDictionary<NSString *, id> *firebaseParams = [FGFirebaseTrackingService ConvertParameters:parameters];

    if (FGLogHelper.Enabled) {
        NSMutableString *sb = [NSMutableString stringWithFormat:@"[Firebase] Event: %@ | Params: ", name];
        [parameters enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
            [sb appendFormat:@"%@=%@, ", k, [FGCSharpFormat ToString:v] ?: @""];
        }];
        [FGLogHelper TrackingLog:sb];
    }

    [FIRAnalytics logEventWithName:name parameters:(firebaseParams.count == 0 ? nil : firebaseParams)];
}

- (void)SetConsent:(BOOL)consent isATTAuthorized:(BOOL)isATTAuthorized {
    _isATTAuthorized = isATTAuthorized;
    @try {
        BOOL hasConsent = [FGConsentManager CanRequestAds];
        BOOL hasConsentForAds = [FGConsentManager HasConsentForAds];
        FGFirebaseConsentResult m = [FGFirebaseTrackingService ConsentMapping:hasConsent
                                                             hasConsentForAds:hasConsentForAds
                                                                    isConsent:consent
                                                              isATTAuthorized:isATTAuthorized];
        if (_isInitialized) {
            FIRConsentStatus g = FIRConsentStatusGranted;
            FIRConsentStatus d = FIRConsentStatusDenied;
            [FIRAnalytics setConsent:@{
                FIRConsentTypeAdUserData:        m.AdUserData ? g : d,
                FIRConsentTypeAdPersonalization: m.AdPersonalization ? g : d,
                FIRConsentTypeAdStorage:         m.AdStorage ? g : d,
                FIRConsentTypeAnalyticsStorage:  m.AnalyticsStorage ? g : d,
            }];
        }
        FG_LOG(@"[Firebase] SetConsent — AdData: %@, AdPersonalization: %@, Analytics: %@, ATT: %@",
               FG_BOOLSTR(m.AdStorage), FG_BOOLSTR(m.AdPersonalization), FG_BOOLSTR(consent), FG_BOOLSTR(isATTAuthorized));
    } @catch (id e) {
        FG_ERR(@"[Firebase] - SetConsent failed: %@", FGExMessage(e));
    }
}

- (void)SetUserProperties:(FGParams)userpropertiesParam {
    if (!_isInitialized) return;
    if (userpropertiesParam.count == 0) {
        [FGLogHelper Warning:@"[Firebase] - User properties are null or empty: Cannot save!"];
        return;
    }

    [userpropertiesParam enumerateKeysAndObjectsUsingBlock:^(NSString *rawKey, id rawValue, BOOL *stop) {
        NSString *key = rawKey;
        NSString *value = [FGCSharpFormat ToString:rawValue] ?: @"";
        if (key.length > kMaxKey) {
            key = [key substringToIndex:kMaxKey];
            FG_WARN(@"[Firebase] User property key exceeds 24 characters. Trimmed to: %@", key);
        }
        if (value.length > kMaxValue) {
            value = [value substringToIndex:kMaxValue];
            FG_WARN(@"[Firebase] User property value exceeds 36 characters. Trimmed to: %@", value);
        }
        FG_TLOG(@"[Firebase] SetUserProperty: %@ = %@", key, value);
        [FIRAnalytics setUserPropertyString:value forName:key];
    }];
}

- (void)SaveUserId:(NSString *)userId {}

- (void)SetNetworkUserProperty:(NSString *)status {
    [self SetUserProperties:@{ @"connection": status }];
}

+ (FGFirebaseConsentResult)ConsentMapping:(BOOL)canRequestAds
                         hasConsentForAds:(BOOL)hasConsentForAds
                                isConsent:(BOOL)isConsent
                          isATTAuthorized:(BOOL)isATTAuthorized {
    BOOL canCollectAdData = canRequestAds && isATTAuthorized;
    BOOL canPersonalizeAds = hasConsentForAds && isATTAuthorized;
    FGFirebaseConsentResult r;
    r.AdUserData = canCollectAdData;
    r.AdPersonalization = canPersonalizeAds;
    r.AdStorage = canCollectAdData;
    r.AnalyticsStorage = isConsent;
    return r;
}

+ (NSDictionary<NSString *, id> *)ConvertParameters:(FGParams)parameters {
    if (parameters.count == 0) return @{};
    NSMutableDictionary<NSString *, id> *out = [NSMutableDictionary dictionaryWithCapacity:parameters.count];
    [parameters enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
        if (v == nil || v == (id)NSNull.null) return;                // `kvp.Value != null` mới thêm
        if ([v isKindOfClass:NSString.class]) { out[k] = v; return; }
        if ([v isKindOfClass:NSNumber.class] && ![FGCSharpFormat IsBool:v]) {
            NSNumber *n = (NSNumber *)v;
            if ([FGCSharpFormat IsFloatNumber:n]) { out[k] = @(n.doubleValue); return; }      // double/float → số thực
            if (strcmp(n.objCType, "Q") != 0) { out[k] = @(n.longLongValue); return; }      // int/long → số nguyên
        }
        // Kiểu khác → ToString() (bool → "True"/"False" như C#, Firebase lưu chuỗi).
        out[k] = [FGCSharpFormat ToString:v] ?: @"";
    }];
    return out;
}

@end
