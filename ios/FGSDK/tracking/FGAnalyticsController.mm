//
//  FGAnalyticsController.mm — mirror KA/tracking/FGAnalyticsController.kt (U:Analytics/Internal/FGAnalyticsController.cs
//  4.1.1-beta.3). `register` ⇔ Awake + Start: RemoteConfig đăng ký fetch + Firebase Prepare NGAY lúc mở app (trước consent);
//  `Initialize` (sau consent) chỉ còn dựng tracking orchestrator.
//
#import "FGAnalyticsController.h"
#import "FGTracking.h"
#import "FGTrackingOrchestrator.h"
#import "firebase/FGFirebaseTrackingService.h"
#import "../event/FGEvent.h"
#import "../remoteconfig/FGRemoteConfigFirebase.h"

static BOOL sRegistered = NO;
static FGTrackingOrchestrator *sOrchestrator = nil;

@implementation FGAnalyticsController

+ (void)register {
    if (sRegistered) return;
    sRegistered = YES;

    FGTrackingOrchestrator *orch = [[FGTrackingOrchestrator alloc] init];
    sOrchestrator = orch;
    [FGTracking InitializeEvent:orch];

    FGEvent::Tracking::OnInitTracking.add([](BOOL isConsent, BOOL isATTAuthorized) {
        [FGAnalyticsController Initialize:isConsent isATTAuthorized:isATTAuthorized];
    });

    // U:Analytics/Internal/FGAnalyticsController.cs:21-25 (Start) — RC đăng ký trước để FirebaseInitComplete của Prepare
    // (vòng main sau) tới là fetch luôn; Firebase lên không chờ consent.
    [FGRemoteConfigFirebase RegisterEvent];
    [FGFirebaseTrackingService Prepare];
}

+ (void)Initialize:(BOOL)isConsent isATTAuthorized:(BOOL)isATTAuthorized {
    [sOrchestrator Initialize:isConsent isATTAuthorized:isATTAuthorized];
}

@end
