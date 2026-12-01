//
//  FGRemoteConfigFirebase.mm — mirror KA/remoteconfig/FGRemoteConfigFirebase.kt
//  (U:Analytics/RemoteConfig/FGRemoteConfigFirebase.cs 4.1.1-beta.3).
//
#import "FGRemoteConfigFirebase.h"
#import "../event/FGEvent.h"
#import "../event/FGPublicEvent.h"
#import "../init/FGInitFunnel.h"
#import "../util/FGLogHelper.h"
#import "../util/FGMainThreadDispatcher.h"
#import "../util/FGSDKDefines.h"
#include <atomic>

#if FIREBASE_REMOTECONFIG_ENABLE
#import <FirebaseRemoteConfig/FirebaseRemoteConfig.h>
#endif

static BOOL sRegistered = NO;
static BOOL sEventRegistered = NO; // C# `_registered` (ngoài #if như Unity)
static std::atomic<bool> sIsInitialize{false};

#if FIREBASE_REMOTECONFIG_ENABLE
static FIRRemoteConfig *sRc = nil;

static FIRRemoteConfig *FGRCInstance() {
    if (sRc == nil) sRc = [FIRRemoteConfig remoteConfig];
    return sRc;
}

static FIRRemoteConfigValue *_Nullable FGRCValue(NSString *key) {
    return sIsInitialize.load() ? [FGRCInstance() configValueForKey:key] : nil;
}

static NSString *FGRCErrorMessage(NSError *_Nullable error, NSString *fallback) {
    return error.localizedDescription ?: fallback;
}
#endif

@interface FGRemoteConfigFirebase ()
+ (void)OnFetchedAndActivated;
@end

@implementation FGRemoteConfigFirebase

+ (void)register {
    if (sRegistered) return;
    sRegistered = YES;

    FGEvent::RemoteConfig::IsRemoteConfigReady = []() -> BOOL { return [FGRemoteConfigFirebase RemoteConfigReady]; };
    FGEvent::RemoteConfig::GetInt = [](NSString *key, NSInteger def) {
        return [FGRemoteConfigFirebase GetRemoteConfigInt:key defaultValue:def];
    };
    FGEvent::RemoteConfig::GetBool = [](NSString *key, BOOL def) {
        return [FGRemoteConfigFirebase GetRemoteConfigBool:key defaultValue:def];
    };
    FGEvent::RemoteConfig::GetString = [](NSString *key, NSString *def) {
        return [FGRemoteConfigFirebase GetRemoteConfigString:key defaultValue:def];
    };
    FGEvent::RemoteConfig::GetJson = [](NSString *key) { return [FGRemoteConfigFirebase GetRemoteConfig:key]; };

#if !FIREBASE_REMOTECONFIG_ENABLE
    [FGLogHelper Log:@"[Firebase Remote Config] FIREBASE_REMOTECONFIG_ENABLE=false → RemoteConfig off"];
#endif
}

+ (void)RegisterEvent {
    if (sEventRegistered) return;
    sEventRegistered = YES;
#if FIREBASE_REMOTECONFIG_ENABLE
    FGEvent::InitEvent::FirebaseInitComplete.add([] { [FGRemoteConfigFirebase FetchRemoteConfig]; });
    // Gọi RC trước khi Firebase ready là lỗi — mạng có lại lúc Firebase chưa lên thì để FirebaseInitComplete lo.
    FGEvent::Network::OnNetworkRestored.add([] {
        if (!sIsInitialize.load() && FGEvent::InitEvent::FirebaseReady) [FGRemoteConfigFirebase FetchRemoteConfig];
    });

    // Đăng ký sau khi Firebase đã báo xong (event đã qua) → fetch luôn.
    if (FGEvent::InitEvent::FirebaseReady) [FGRemoteConfigFirebase FetchRemoteConfig];
#else
    [FGInitFunnel Complete:FGInitFunnelStepRemoteConfig result:FGInitFunnel.Skip];
#endif
}

+ (BOOL)RemoteConfigReady {
#if FIREBASE_REMOTECONFIG_ENABLE
    return sIsInitialize.load();
#else
    return NO;
#endif
}

+ (void)FetchRemoteConfig {
#if FIREBASE_REMOTECONFIG_ENABLE
    // Lần fetch sau (mạng có lại) không đổi funnel: step đã xong thì Started/timeout/Complete đều bỏ qua.
    [FGInitFunnel Started:FGInitFunnelStepRemoteConfig];
    [FGInitFunnel StartTimeout:FGInitFunnelStepRemoteConfig];
    @try {
        FIRRemoteConfig *cfg = FGRCInstance();
        // TimeSpan.Zero — ép lấy mới, bỏ throttle.
        [cfg fetchWithExpirationDuration:0 completionHandler:^(FIRRemoteConfigFetchStatus status, NSError *error) {
            [FGMainThreadDispatcher enqueue:^{
                if (status != FIRRemoteConfigFetchStatusSuccess) {
                    FG_ERR(@"[Firebase Remote Config] Fetch failed: %@", FGRCErrorMessage(error, @"fetch status not success"));
                    [FGInitFunnel Complete:FGInitFunnelStepRemoteConfig result:FGInitFunnel.Fail];
                    return;
                }
                [cfg activateWithCompletion:^(BOOL changed, NSError *activateError) {
                    [FGMainThreadDispatcher enqueue:^{
                        // ⇔ ActivateAsync ném (Task lỗi) → catch chung của Unity, chưa ready.
                        if (activateError != nil) {
                            FG_ERR(@"[Firebase Remote Config] Fetch failed: %@", FGRCErrorMessage(activateError, @"activate"));
                            [FGInitFunnel Complete:FGInitFunnelStepRemoteConfig result:FGInitFunnel.Fail];
                            return;
                        }
                        [FGRemoteConfigFirebase OnFetchedAndActivated];
                    }];
                }];
            }];
        }];
    } @catch (id e) {
        FG_ERR(@"[Firebase Remote Config] Fetch failed: %@",
               [e isKindOfClass:NSException.class] ? ((NSException *)e).reason : e);
        [FGInitFunnel Complete:FGInitFunnelStepRemoteConfig result:FGInitFunnel.Fail];
    }
#endif
}

+ (void)OnFetchedAndActivated {
    sIsInitialize.store(true);
    [FGLogHelper Log:@"[Firebase Remote Config] Fetched Data"];
    [FGInitFunnel Complete:FGInitFunnelStepRemoteConfig result:FGInitFunnel.Success];
    FGEvent::RemoteConfig::OnRemoteConfigFetched.invoke();
    FGPublicEvent::RemoteConfig::OnRemoteConfigFetched.invoke();
}

+ (NSString *)GetRemoteConfig:(NSString *)key {
#if FIREBASE_REMOTECONFIG_ENABLE
    @try {
        FIRRemoteConfigValue *v = FGRCValue(key);
        if (v == nil) return nil;
        NSString *s = v.stringValue;
        return s.length > 0 ? s : nil;
    } @catch (id e) {
        return nil;
    }
#else
    return nil;
#endif
}

+ (NSInteger)GetRemoteConfigInt:(NSString *)key defaultValue:(NSInteger)defaultValue {
#if FIREBASE_REMOTECONFIG_ENABLE
    if (!sIsInitialize.load()) return defaultValue;
    @try {
        FIRRemoteConfigValue *v = FGRCValue(key);
        if (v == nil) return defaultValue;
        if (v.source != FIRRemoteConfigSourceDefault) {
            long long l = v.numberValue.longLongValue;
            FG_LOG(@"remote int %@ = %lld", key, l);
            return (NSInteger)(int32_t)l; // (int)LongValue — tràn số thì cắt bit như C#
        }
        return defaultValue;
    } @catch (id e) {
        return defaultValue;
    }
#else
    return defaultValue;
#endif
}

+ (NSString *)GetRemoteConfigString:(NSString *)key defaultValue:(NSString *)defaultValue {
#if FIREBASE_REMOTECONFIG_ENABLE
    if (!sIsInitialize.load()) return defaultValue;
    @try {
        FIRRemoteConfigValue *v = FGRCValue(key);
        NSString *s = v.stringValue;
        return s.length > 0 ? s : defaultValue;
    } @catch (id e) {
        return defaultValue;
    }
#else
    return defaultValue;
#endif
}

+ (BOOL)GetRemoteConfigBool:(NSString *)key defaultValue:(BOOL)defaultValue {
#if FIREBASE_REMOTECONFIG_ENABLE
    if (!sIsInitialize.load()) return defaultValue;
    @try {
        FIRRemoteConfigValue *v = FGRCValue(key);
        if (v == nil) return defaultValue;
        if (v.source != FIRRemoteConfigSourceDefault) {
            BOOL b = v.boolValue;
            FG_LOG(@"remote bool %@ = %@", key, b ? @"True" : @"False");
            return b;
        }
        return defaultValue;
    } @catch (id e) {
        return defaultValue;
    }
#else
    return defaultValue;
#endif
}

@end
