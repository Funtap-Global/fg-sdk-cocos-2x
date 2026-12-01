//
//  FGConsentManager.mm — U:Public/Consent/FGConsentManager.cs (4.1.1-beta.3, nhánh UNITY_IOS). Mirror KA/consent/FGConsentManager.kt
//  (Deliver / UmpSession / OnUmpUpdated) + bước ATT của RequestConsentIOS.
//
//  4.1.1-beta.1: bỏ khung `Task.WhenAny(flow, 5s)` bao toàn flow (QD7 cũ hết hiệu lực) — timeout 5s chỉ canh phần gọi mạng
//  (UmpSession: update consent info, tải form); form đang hiện không có timeout; ATT chờ user trả lời thật.
//  Khác nền tảng: `Time.timeScale` (Unity pause game khi xin UMP, trả 1 ở mọi lối ra) không áp dụng — SDK native không
//  pause game Cocos/Flutter.
//
#import "FGConsentManager.h"
#import <UIKit/UIKit.h>
#import "FGATTManager.h"
#import "../init/FGInitFunnel.h"
#import "../util/FGSDKDefines.h"
#import "../util/FGLogHelper.h"
#import "../util/FGMainThreadDispatcher.h"
#import "../util/FGUtils.h"
#import "../util/FGViewControllerTracker.h"
#include <atomic>
#include <exception>

#if FGSDK_HAS_UMP
#import <UserMessagingPlatform/UserMessagingPlatform.h>
#endif

static const int64_t kNetworkTimeoutMs = 5000; // U:FGConsentManager.cs:28 NetworkTimeoutSeconds = 5f

/// ⇔ `try { body } catch (Exception e) { onError(e.Message) }` — bắt cả NSException lẫn C++ exception.
static void FGConsentTry(void (^body)(void), void (^onError)(NSString *message)) {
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

/// U:FGConsentManager.cs AttStatusName — giá trị `att_status` của sdk_init_att.
static NSString *FGConsentAttStatusName(FGATTStatus status) {
    switch (status) {
        case FGATTStatusAuthorized: return @"authorized";
        case FGATTStatusDenied:     return @"denied";
        case FGATTStatusRestricted: return @"restricted";
        default:                    return @"not_determined";
    }
}

#if FGSDK_HAS_UMP
// U:FGConsentManager.cs:30-32 — giá trị `result` của sdk_init_consent ngoài các hằng FGInitFunnel.
static NSString *const kResultNotRequired = @"not_required";
static NSString *const kResultObtained = @"obtained";
static NSString *const kResultFormDone = @"form_done";

/// Tên enum C# `GoogleMobileAds.Ump.Api.ConsentStatus` cho log.
static NSString *FGConsentStatusName(UMPConsentStatus status) {
    switch (status) {
        case UMPConsentStatusNotRequired: return @"NotRequired";
        case UMPConsentStatusRequired:    return @"Required";
        case UMPConsentStatusObtained:    return @"Obtained";
        default:                          return @"Unknown";
    }
}
#endif

/**
 * ⇔ `Deliver` (U:FGConsentManager.cs:61-71): trả kết quả ĐÚNG 1 lần dù UMP / exception về trước.
 * Unity giữ cờ ở field instance reset mỗi lần gọi RequestConsent; ở đây cờ theo từng lần gọi (tương đương vì SDK chỉ xin
 * consent 1 lần mỗi phiên, và không để kết quả muộn của lần trước lọt sang lần sau) — y bản Android.
 */
@interface FGConsentDeliverer : NSObject
- (instancetype)initWithResult:(void (^ _Nullable)(BOOL, BOOL))onResult;
@property (nonatomic, readonly) BOOL IsDelivered;
- (void)Deliver:(BOOL)isConsent isATT:(BOOL)isATT source:(NSString *)source;
@end

@implementation FGConsentDeliverer {
    std::atomic<bool> _delivered;
    void (^_onResult)(BOOL, BOOL);
}

- (instancetype)initWithResult:(void (^)(BOOL, BOOL))onResult {
    self = [super init];
    if (self) {
        _delivered.store(false);
        _onResult = [onResult copy];
    }
    return self;
}

- (BOOL)IsDelivered { return _delivered.load(); }

- (void)Deliver:(BOOL)isConsent isATT:(BOOL)isATT source:(NSString *)source {
    bool expected = false;
    if (!_delivered.compare_exchange_strong(expected, true)) {
        FG_LOG(@"[Consent] Kết quả từ '%@' về muộn — đã trả rồi, bỏ qua.", source);
        return;
    }
    FG_LOG(@"[Consent] Deliver (%@) — isConsent: %@, ATT: %@", source, FG_BOOLSTR(isConsent), FG_BOOLSTR(isATT));
    if (_onResult) _onResult(isConsent, isATT);
}

@end

/**
 * ⇔ UmpSession (U:FGConsentManager.cs:231-275): `Watch` hẹn 5s cho phase mạng hiện tại, `StopWatching` huỷ hẹn (form
 * bắt đầu hiện), `Finish` đúng 1 lần → Complete(Consent, result) rồi onResult. Chỉ chạm trên main.
 * Không dùng symbol UMP nên nằm ngoài `#if FGSDK_HAS_UMP` (chỉ được dùng khi có UMP).
 */
@interface FGUmpSession : NSObject
- (instancetype)initWithResult:(void (^ _Nullable)(BOOL canRequestAds))onResult;
@property (nonatomic, readonly) BOOL Finished;
- (void)Watch;
- (void)StopWatching;
- (void)Finish:(BOOL)canRequestAds result:(NSString *)result;
@end

@implementation FGUmpSession {
    void (^_onResult)(BOOL);
    BOOL _finished;
    NSInteger _phase;
}

- (instancetype)initWithResult:(void (^)(BOOL))onResult {
    self = [super init];
    if (self) _onResult = [onResult copy];
    return self;
}

- (BOOL)Finished { return _finished; }

- (void)Watch {
    NSInteger phase = ++_phase;
    // Giữ session tới lúc hẹn giờ chạy (one-shot 5s) — không vòng giữ lâu dài.
    FGUmpSession *sf = self;
    [FGMainThreadDispatcher postDelayed:kNetworkTimeoutMs action:^{
        if (sf->_finished || phase != sf->_phase) return;
        FG_WARN(@"[Consent] Không có phản hồi sau %llds — fail-open, chạy tiếp non-personalized.",
                (long long)(kNetworkTimeoutMs / 1000));
        [sf Finish:YES result:FGInitFunnel.Timeout];
    }];
}

- (void)StopWatching { _phase++; }

- (void)Finish:(BOOL)canRequestAds result:(NSString *)result {
    if (_finished) return;
    _finished = YES;
    _phase++;
    [FGInitFunnel Complete:FGInitFunnelStepConsent result:result];
    if (_onResult) _onResult(canRequestAds);
}

@end

@interface FGConsentManager ()
+ (void)RunFlow:(void (^ _Nullable)(BOOL, BOOL))onResult;
+ (void)RequestConsentIOS:(void (^)(BOOL isConsent, BOOL isATTAuthorized))onDone
              onException:(void (^)(NSString *message))onException;
+ (void)CompleteAtt:(FGATTStatus)status prompt:(BOOL)prompt;
+ (void)CompleteAttWithoutPrompt;
+ (void)RequestUMPConsent:(void (^)(BOOL canRequestAds))onResult;
#if FGSDK_HAS_UMP
+ (void)OnUmpUpdated:(nullable NSError *)error session:(FGUmpSession *)session;
+ (void)OnConsentFormLoaded:(nullable UMPConsentForm *)form
                      error:(nullable NSError *)loadError
                    session:(FGUmpSession *)session;
#endif
@end

@implementation FGConsentManager

+ (int64_t)NetworkTimeoutMs { return kNetworkTimeoutMs; }

// ─────────────────────────────────────────────────────────────────────
//  Main entry point
// ─────────────────────────────────────────────────────────────────────

+ (void)RequestConsent:(void (^)(BOOL, BOOL))onResult {
    // UMP + ATT cần main thread; Unity gọi từ FGSDK.Start (main).
    [FGMainThreadDispatcher enqueue:^{ [FGConsentManager RunFlow:onResult]; }];
}

/**
 * U:FGConsentManager.cs:57-91 — `await RequestConsentIOS()` → Deliver("ump"); exception (kể cả ném ở bước sau UMP) →
 * Complete(Consent, error) + ATT không prompt + Deliver(true, false, "exception").
 */
+ (void)RunFlow:(void (^)(BOOL, BOOL))onResult {
    FGConsentDeliverer *d = [[FGConsentDeliverer alloc] initWithResult:onResult];
    void (^onException)(NSString *) = ^(NSString *message) {
        FG_ERR(@"[Consent] Unexpected error: %@", message);
        [FGInitFunnel Complete:FGInitFunnelStepConsent result:FGInitFunnel.Error];
        [FGConsentManager CompleteAttWithoutPrompt];
        [d Deliver:YES isATT:NO source:@"exception"];
    };
    FGConsentTry(^{
        [FGLogHelper Log:@"[Consent] iOS — starting UMP → ATT flow."];
        [FGConsentManager RequestConsentIOS:^(BOOL isConsent, BOOL isATTAuthorized) {
            [d Deliver:isConsent isATT:isATTAuthorized source:@"ump"];
        } onException:onException];
    }, onException);
}

/**
 * U:FGConsentManager.cs:114-138. 4.1.1-beta.1 (hết quirk iOS cũ): CHỜ user trả lời ATT rồi mới trả kết quả,
 * `isATTAuthorized = (status == AUTHORIZED)` — trước luôn YES khi UMP cho phép.
 */
+ (void)RequestConsentIOS:(void (^)(BOOL, BOOL))onDone onException:(void (^)(NSString *))onException {
    [FGConsentManager RequestUMPConsent:^(BOOL canRequestAds) {
        FGConsentTry(^{
            // Step 2: ATT — chỉ hỏi khi user đồng ý UMP (từ chối UMP thì IDFA vô dụng, thêm hộp thoại là UX tệ).
            if (!canRequestAds) {
                [FGLogHelper Log:@"[Consent] iOS — UMP denied, skipping ATT dialog."];
                [FGConsentManager CompleteAttWithoutPrompt];
                onDone(NO, NO);
                return;
            }

            BOOL prompt = [FGATTManager GetAuthorizationTrackingStatus] == FGATTStatusNotDetermined;
            if (prompt) [FGInitFunnel Started:FGInitFunnelStepAtt];

            [FGATTManager RequestTrackingStatusAsync:^(FGATTStatus status) {
                FGConsentTry(^{
                    [FGConsentManager CompleteAtt:status prompt:prompt];
                    FG_LOG(@"[Consent] iOS — ATT: %@", [FGATTManager StatusName:status]);
                    onDone(YES, status == FGATTStatusAuthorized);
                }, onException);
            }];
        }, onException);
    }];
}

/** U:FGConsentManager.cs CompleteAtt — `prompt_shown` long 1/0. */
+ (void)CompleteAtt:(FGATTStatus)status prompt:(BOOL)prompt {
    [FGInitFunnel Complete:FGInitFunnelStepAtt
                    result:nil
                     extra:@{
                         @"att_status": FGConsentAttStatusName(status),
                         @"prompt_shown": @(prompt ? 1LL : 0LL),
                     }];
}

/** U:FGConsentManager.cs CompleteAttWithoutPrompt (nhánh iOS): trạng thái ATT hiện tại, không hỏi. */
+ (void)CompleteAttWithoutPrompt {
    [self CompleteAtt:[FGATTManager GetAuthorizationTrackingStatus] prompt:NO];
}

// ─────────────────────────────────────────────────────────────────────
//  UMP Consent (internal)
// ─────────────────────────────────────────────────────────────────────

/** U:FGConsentManager.cs:185-228. */
+ (void)RequestUMPConsent:(void (^)(BOOL))onResult {
#if FGSDK_HAS_UMP
    [FGInitFunnel Started:FGInitFunnelStepConsent];
    [FGLogHelper Log:@"[Consent] Requesting UMP consent..."];

    FGUmpSession *session = [[FGUmpSession alloc] initWithResult:onResult];

    FGConsentTry(^{
        // Quirk Unity (giữ 100%): máy hiện tại luôn được khai là test device (IDFV chữ thường), DebugGeography Disabled
        // (dòng EEA bị comment).
        UMPDebugSettings *debugSettings = [[UMPDebugSettings alloc] init];
        debugSettings.testDeviceIdentifiers = @[ [FGUtils GetDeviceId] ];
        debugSettings.geography = UMPDebugGeographyDisabled;

        UMPRequestParameters *request = [[UMPRequestParameters alloc] init];
        request.tagForUnderAgeOfConsent = NO;
        request.debugSettings = debugSettings;

        [session Watch];
        [UMPConsentInformation.sharedInstance
            requestConsentInfoUpdateWithParameters:request
                                 completionHandler:^(NSError *_Nullable error) {
            [FGMainThreadDispatcher enqueue:^{ [FGConsentManager OnUmpUpdated:error session:session]; }];
        }];
    }, ^(NSString *message) {
        FG_ERR(@"[Consent] Exception requesting UMP update: %@", message);
        [session Finish:YES result:FGInitFunnel.Error];
    });
#else
    [FGLogHelper Log:@"[Consent] Google Mobile Ads SDK not imported. Skipping UMP consent check."];
    [FGInitFunnel Complete:FGInitFunnelStepConsent result:FGInitFunnel.Skip];
    if (onResult) onResult(YES);
#endif
}

#if FGSDK_HAS_UMP
/**
 * U:FGConsentManager.cs:277-322 — NotRequired / Obtained → xong ngay; không Required hoặc form không có → error (fail-open);
 * Required + form có → canh 5s lần nữa rồi tải form.
 */
+ (void)OnUmpUpdated:(NSError *)error session:(FGUmpSession *)session {
    if (session.Finished) return;

    FGConsentTry(^{
        if (error != nil) {
            FG_ERR(@"[Consent] UMP update error: %@", error.localizedDescription);
            [session Finish:YES result:FGInitFunnel.Error];
            return;
        }

        UMPConsentInformation *ci = UMPConsentInformation.sharedInstance;
        UMPConsentStatus status = ci.consentStatus;
        // ⇔ ConsentInformation.IsConsentFormAvailable() của plugin GMA iOS = formStatus == Available.
        BOOL isConsentFormAvailable = (ci.formStatus == UMPFormStatusAvailable);

        FG_LOG(@"[Consent] UMP — FormAvailable: %@, CanRequestAds: %@, Status: %@",
               FG_BOOLSTR(isConsentFormAvailable), FG_BOOLSTR(ci.canRequestAds), FGConsentStatusName(status));

        if (status == UMPConsentStatusNotRequired) {
            [session Finish:YES result:kResultNotRequired];
            return;
        }

        if (status == UMPConsentStatusObtained) {
            [session Finish:YES result:kResultObtained];
            return;
        }

        if (status != UMPConsentStatusRequired || !isConsentFormAvailable) {
            [session Finish:YES result:FGInitFunnel.Error];
            return;
        }

        [session Watch];
        [UMPConsentForm loadWithCompletionHandler:^(UMPConsentForm *_Nullable form, NSError *_Nullable loadError) {
            [FGMainThreadDispatcher enqueue:^{
                [FGConsentManager OnConsentFormLoaded:form error:loadError session:session];
            }];
        }];
    }, ^(NSString *message) {
        FG_ERR(@"[Consent] Exception in UMP update callback: %@", message);
        [session Finish:YES result:FGInitFunnel.Error];
    });
}

/** U:FGConsentManager.cs:324-357 — form tải xong thì thôi canh giờ: user đọc form bao lâu cũng được. */
+ (void)OnConsentFormLoaded:(UMPConsentForm *)form error:(NSError *)loadError session:(FGUmpSession *)session {
    if (session.Finished) return;

    if (loadError != nil || form == nil) {
        FG_ERR(@"[Consent] Error loading consent form: %@", loadError.localizedDescription ?: @"");
        [session Finish:YES result:FGInitFunnel.Error];
        return;
    }

    [session StopWatching];

    FGConsentTry(^{
        // Unity trình bày từ UnityGetGLViewController(); native lấy VC trên cùng lúc form cần hiện (lúc init SDK có thể
        // root VC chưa gắn). nil → UMP tự lấy top VC của main window.
        UIViewController *vc = [FGViewControllerTracker topViewController];
        [form presentFromViewController:vc completionHandler:^(NSError *_Nullable showError) {
            [FGMainThreadDispatcher enqueue:^{
                if (showError != nil) {
                    FG_ERR(@"[Consent] Error showing consent form: %@", showError.localizedDescription);
                    [session Finish:YES result:FGInitFunnel.Error];
                    return;
                }
                [session Finish:UMPConsentInformation.sharedInstance.canRequestAds result:kResultFormDone];
            }];
        }];
    }, ^(NSString *message) {
        FG_ERR(@"[Consent] Exception in consent form callback: %@", message);
        [session Finish:YES result:FGInitFunnel.Error];
    });
}
#endif

// ─────────────────────────────────────────────────────────────────────
//  Public API — đọc UMPConsentInformation.sharedInstance sống như plugin Unity
// ─────────────────────────────────────────────────────────────────────

+ (void)ShowPrivacyOptionsForm:(void (^)(BOOL))onFormShown {
    [FGMainThreadDispatcher enqueue:^{
#if FGSDK_HAS_UMP
        UMPConsentInformation *ci = UMPConsentInformation.sharedInstance;
        if (ci.privacyOptionsRequirementStatus == UMPPrivacyOptionsRequirementStatusRequired) {
            UIViewController *vc = [FGViewControllerTracker topViewController];
            if (vc == nil) {
                // Khác nền tảng: Unity luôn có UnityGetGLViewController.
                [FGLogHelper Error:@"Error showing privacy options form: không có ViewController hiện tại"];
                if (onFormShown) onFormShown(NO);
                return;
            }
            [UMPConsentForm presentPrivacyOptionsFormFromViewController:vc
                                                      completionHandler:^(NSError *_Nullable formError) {
                if (formError != nil) {
                    FG_ERR(@"Error showing privacy options form: %@", formError.localizedDescription);
                    if (onFormShown) onFormShown(NO);
                    return;
                }
                if (onFormShown) onFormShown(YES);
            }];
        } else {
            [FGLogHelper Log:@"Privacy options form not required."];
            if (onFormShown) onFormShown(NO);
        }
#else
        if (onFormShown) onFormShown(YES); // y nhánh #else của Unity
#endif
    }];
}

+ (void)ResetConsentState {
#if FGSDK_HAS_UMP
    FGConsentTry(^{ [UMPConsentInformation.sharedInstance reset]; },
                 ^(NSString *message) { FG_ERR(@"[Consent] reset fail: %@", message); });
#endif
    [FGLogHelper Log:@"Consent state reset (for testing only)."];
}

+ (BOOL)IsConsentFormAvailable {
#if FGSDK_HAS_UMP
    UMPConsentInformation *ci = UMPConsentInformation.sharedInstance;
    return ci.formStatus == UMPFormStatusAvailable || ci.consentStatus == UMPConsentStatusObtained;
#else
    return YES;
#endif
}

+ (BOOL)CanRequestAds {
#if FGSDK_HAS_UMP
    return UMPConsentInformation.sharedInstance.canRequestAds;
#else
    return YES;
#endif
}

+ (BOOL)HasConsentForAds {
#if FGSDK_HAS_UMP
    UMPConsentStatus s = UMPConsentInformation.sharedInstance.consentStatus;
    return s == UMPConsentStatusObtained || s == UMPConsentStatusNotRequired;
#else
    return YES;
#endif
}

@end
