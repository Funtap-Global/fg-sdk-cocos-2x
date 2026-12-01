//
//  FGTracking.mm — mirror KA/tracking/FGTracking.kt (U:Analytics/Tracking/Public/FGTracking.cs).
//
#import "FGTracking.h"
#import "FGTrackingEvent.h"
#import "FGTrackingOrchestrator.h"
#import "../event/FGEvent.h"
#import "../util/FGLogHelper.h"
#import "../util/FGMainThreadDispatcher.h"
#include <utility>

static FGTrackingOrchestrator *sOrchestrator = nil;
static BOOL sIsInitialized = NO;

@interface FGTracking ()
+ (void)Dispatch:(FGTrackingEvent *)trackingEvent;
+ (nullable FGTrackingOrchestrator *)Orchestrator;
@end

@implementation FGTracking

+ (void)InitializeEvent:(FGTrackingOrchestrator *)orchestrator {
    sOrchestrator = orchestrator;
    using namespace FGEvent;
    Tracking::LogEvent = [](NSString *name) { [FGTracking LogEvent:name]; };
    Tracking::LogEventWithParams = [](NSString *name, FGParams p) { [FGTracking LogEvent:name parameters:p]; };
    Tracking::LogEventWithProvider = [](NSString *name, FGParams p, ProviderType prov) {
        [FGTracking LogEvent:name parameters:p provider:prov];
    };
    Tracking::LogEventWithProviders = [](NSString *name, FGParams p, std::vector<ProviderType> provs) {
        [FGTracking LogEvent:name parameters:p providers:std::move(provs)];
    };
    Tracking::LogEventProvider = [](NSString *name, ProviderType prov) { [FGTracking LogEvent:name provider:prov]; };
    Tracking::LogEventProviders = [](NSString *name, std::vector<ProviderType> provs) {
        [FGTracking LogEvent:name providers:std::move(provs)];
    };
    Tracking::SetUserProperties = [](FGParams props) { [FGTracking SetUserProperties:props]; };
    sIsInitialized = YES;
}

+ (void)DestroyEvent {
    using namespace FGEvent;
    Tracking::LogEvent = nullptr;
    Tracking::LogEventWithParams = nullptr;
    Tracking::LogEventWithProvider = nullptr;
    Tracking::LogEventWithProviders = nullptr;
    Tracking::LogEventProvider = nullptr;
    Tracking::LogEventProviders = nullptr;
    Tracking::SetUserProperties = nullptr;
    sIsInitialized = NO;
    sOrchestrator = nil;
}

+ (void)LogEvent:(NSString *)eventName parameters:(FGParams)parameters {
    [self Dispatch:[[FGTrackingEvent alloc] initWithEventName:eventName
                                                    providers:std::vector<ProviderType>{ ProviderTypeFirebase }
                                                   parameters:parameters]];
}

+ (void)LogEvent:(NSString *)eventName parameters:(FGParams)parameters provider:(ProviderType)provider {
    [self Dispatch:[[FGTrackingEvent alloc] initWithEventName:eventName
                                                    providers:std::vector<ProviderType>{ provider }
                                                   parameters:parameters]];
}

+ (void)LogEvent:(NSString *)eventName parameters:(FGParams)parameters providers:(std::vector<ProviderType>)providers {
    [self Dispatch:[[FGTrackingEvent alloc] initWithEventName:eventName providers:std::move(providers)
                                                   parameters:parameters]];
}

+ (void)LogEvent:(NSString *)eventName {
    [self Dispatch:[[FGTrackingEvent alloc] initWithEventName:eventName
                                                    providers:std::vector<ProviderType>{ ProviderTypeFirebase }]];
}

+ (void)LogEvent:(NSString *)eventName provider:(ProviderType)provider {
    [self Dispatch:[[FGTrackingEvent alloc] initWithEventName:eventName
                                                    providers:std::vector<ProviderType>{ provider }]];
}

+ (void)LogEvent:(NSString *)eventName providers:(std::vector<ProviderType>)providers {
    [self Dispatch:[[FGTrackingEvent alloc] initWithEventName:eventName providers:std::move(providers)]];
}

+ (void)SetUserProperties:(FGParams)userpropertiesParam {
    FGTrackingOrchestrator *orch = [self Orchestrator];
    if (orch == nil) return;
    FGParams props = [userpropertiesParam copy] ?: @{};
    [FGMainThreadDispatcher enqueue:^{ [orch SetUserProperties:props]; }];
}

+ (void)Dispatch:(FGTrackingEvent *)trackingEvent {
    FGTrackingOrchestrator *orch = [self Orchestrator];
    if (orch == nil) return;
    [FGMainThreadDispatcher enqueue:^{ [orch LogEvent:trackingEvent]; }];
}

+ (FGTrackingOrchestrator *)Orchestrator {
    FGTrackingOrchestrator *orch = sOrchestrator;
    if (!sIsInitialized || orch == nil) {
        FG_ERR(@"[FG Tracking] LogEvent failed: FGTracking is isInitialized = %@ or orchestrator is null = %@.",
               FG_BOOLSTR(sIsInitialized), FG_BOOLSTR(orch == nil));
        return nil;
    }
    return orch;
}

@end
