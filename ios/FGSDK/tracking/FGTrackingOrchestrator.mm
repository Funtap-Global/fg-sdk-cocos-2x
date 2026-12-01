//
//  FGTrackingOrchestrator.mm — mirror KA/tracking/FGTrackingOrchestrator.kt (U:…/FGTrackingOrchestrator.cs 4.1.1-beta.3).
//
#import "FGTrackingOrchestrator.h"
#import "FGEventRouter.h"
#import "FGTrackingQueue.h"
#import "applovin/FGAppLovinEventService.h"
#import "appsflyer/FGAppsFlyerTrackingService.h"
#import "firebase/FGFirebaseTrackingService.h"
#import "../event/FGEvent.h"
#import "../init/FGInitFunnel.h"
#import "../init/FGInitStateMachine.h"
#import "../util/FGLogHelper.h"
#import "../util/FGMainThreadDispatcher.h"
#include <set>

@interface FGTrackingOrchestrator ()
- (void)OnProviderReady:(ProviderType)provider;
- (void)OnAllProvidersReady;
- (void)Register:(id<IFGTrackingService>)service type:(ProviderType)type;
@end

@implementation FGTrackingOrchestrator {
    NSMutableArray<id<IFGTrackingService>> *_providers;
    /// Danh tính provider đã đăng ký, song song 1-1 với _providers.
    std::vector<ProviderType> _providerTypes;
    std::set<ProviderType> _readyProviders;
    FGEventRouter *_eventRouter;
    FGTrackingQueue *_queue;
    FGTrackingState _state;
}

+ (float)ProviderTimeoutSeconds { return 10.0f; }

/** U:FGTrackingOrchestrator.cs:175-186 — chọn theo define build; Firebase Analytics luôn có trong pod nên luôn đăng ký. */
- (instancetype)init {
    NSMutableArray<id<IFGTrackingService>> *services = [NSMutableArray array];
    NSMutableArray<NSNumber *> *types = [NSMutableArray array];
    [services addObject:[[FGFirebaseTrackingService alloc] init]];
    [types addObject:@(ProviderTypeFirebase)];
#if APPSFLYER_SDK_ENABLE
    [services addObject:FGAppsFlyerTrackingService.Instance];
    [types addObject:@(ProviderTypeAppsFlyer)];
#endif
    return [self initWithServices:services types:types];
}

- (instancetype)initWithServices:(NSArray<id<IFGTrackingService>> *)services types:(NSArray<NSNumber *> *)types {
    self = [super init];
    if (self) {
        _providers = [NSMutableArray array];
        _eventRouter = [[FGEventRouter alloc] init];
        _queue = [[FGTrackingQueue alloc] init];
        _state = FGTrackingStateNotInitialized;
        NSUInteger n = MIN(services.count, types.count);
        for (NSUInteger i = 0; i < n; i++) {
            [self Register:services[i] type:ProviderTypeFrom(types[i].integerValue)];
        }
    }
    return self;
}

- (NSNumber *)providerType { return nil; }

- (void)Initialize:(BOOL)isConsent isATTAuthorized:(BOOL)isATTAuthorized {
    if (_state != FGTrackingStateNotInitialized) return;

    // Orchestrator sống suốt tiến trình (FGAnalyticsController giữ) → bắt strong.
    FGTrackingOrchestrator *sf = self;
    FGEvent::Tracking::OnProviderReady.add([sf](ProviderType provider) { [sf OnProviderReady:provider]; });
    _state = FGTrackingStateInitializing;

#if !APPSFLYER_SDK_ENABLE
    // U:FGTrackingOrchestrator.cs:54-56 — build không có AppsFlyer: step funnel không bao giờ về → skip.
    [FGInitFunnel Complete:FGInitFunnelStepAppsFlyer result:FGInitFunnel.Skip];
#endif
    [FGAppLovinEventService Start];

    if (_providers.count == 0) {
        [FGLogHelper Warning:@"[Tracking] Không có provider nào được biên dịch — ready ngay."];
        [self OnAllProvidersReady];
        return;
    }

    // WaitForSecondsRealtime(10) — dispatch_after trên main, không dừng khi game pause.
    [FGMainThreadDispatcher postDelayed:(int64_t)(FGTrackingOrchestrator.ProviderTimeoutSeconds * 1000)
                                 action:^{ [sf OnProviderTimeout]; }];

    for (id<IFGTrackingService> provider in [_providers copy]) {
        [provider Initialize:isConsent isATTAuthorized:isATTAuthorized];
    }
}

- (void)OnProviderTimeout {
    if (_state == FGTrackingStateReady) return;

    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    for (ProviderType t : _providerTypes) {
        if (_readyProviders.find(t) == _readyProviders.end()) [missing addObject:ProviderTypeName(t)];
    }
    // C# nội suy float 10f ra "10".
    FG_WARN(@"[Tracking] Hết %@s mà chưa đủ provider — ép ready. Chưa về: %@",
            @"10", missing.count == 0 ? @"(không rõ)" : [missing componentsJoinedByString:@", "]);

    [self OnAllProvidersReady];
}

- (void)OnProviderReady:(ProviderType)provider {
    // Idempotent theo danh tính: provider báo 2 lần không đẩy state lên sớm.
    if (!_readyProviders.insert(provider).second) {
        FG_WARN(@"[Tracking] %@ báo ready lần 2 — bỏ qua.", ProviderTypeName(provider));
        return;
    }

    FG_LOG(@"[Tracking] %@ ready (%lu/%lu).", ProviderTypeName(provider),
           (unsigned long)_readyProviders.size(), (unsigned long)_providers.count);

    if (_readyProviders.size() >= _providers.count) {
        [self OnAllProvidersReady];
    }
}

- (void)OnAllProvidersReady {
    if (_state == FGTrackingStateReady) return;

    _state = FGTrackingStateReady;

    [_queue Flush:self];

    [FGInitStateMachine SetReady:FGInitStateAnalystic];
    FGEvent::Tracking::OnAllProvidersReady.invoke();
}

- (void)LogEvent:(FGTrackingEvent *)trackingEvent {
    if (_state != FGTrackingStateReady) {
        [_queue EnqueueEvent:trackingEvent];
        return;
    }

    [_eventRouter RouteEvent:trackingEvent providers:_providers];

    // Sau router và KHÔNG đi qua nó: ad_revenue_sdk chỉ gửi Firebase nhưng AppLovin vẫn phải thấy để suy ra ad_view.
    [FGAppLovinEventService Mirror:trackingEvent];
}

- (void)SetConsent:(BOOL)consent isATTAuthorized:(BOOL)isATTAuthorized {
    for (id<IFGTrackingService> provider in _providers) [provider SetConsent:consent isATTAuthorized:isATTAuthorized];
}

- (void)SetUserProperties:(FGParams)userpropertiesParam {
    if (_state != FGTrackingStateReady) {
        [_queue EnqueueUserProperties:[[FGSetUserPropertiesEvent alloc] initWithUserProperties:userpropertiesParam]];
        return;
    }

    FGParams props = userpropertiesParam ?: @{};
    for (id<IFGTrackingService> provider in _providers) {
        @try {
            [provider SetUserProperties:props];
        } @catch (id e) {
            FG_ERR(@"[Tracking] %@ SetUserProperties lỗi: %@", FGTrackingServiceName(provider),
                   [e isKindOfClass:NSException.class] ? ((NSException *)e).reason : e);
        }
    }
}

/** Không buffer, Unity không có nơi gọi. */
- (void)SaveUserId:(NSString *)userId {
    if (_state != FGTrackingStateReady) return;
    for (id<IFGTrackingService> provider in _providers) [provider SaveUserId:userId];
}

- (void)Register:(id<IFGTrackingService>)service type:(ProviderType)type {
    [_providers addObject:service];
    _providerTypes.push_back(type);
}

- (FGTrackingState)State { return _state; }

- (NSInteger)QueueCount { return _queue.Count; }

@end
