//
//  FGEventRouter.mm — mirror KA/tracking/FGEventRouter.kt.
//
#import "FGEventRouter.h"
#import "../util/FGLogHelper.h"
#include <algorithm>

@implementation FGEventRouter

- (void)RouteEvent:(FGTrackingEvent *)trackingEvent providers:(NSArray<id<IFGTrackingService>> *)providers {
    if (trackingEvent == nil || providers == nil) return;

    for (id<IFGTrackingService> provider in providers) {
        if (![FGEventRouter IsProviderEnabled:trackingEvent provider:provider]) continue;
        // Khác nền tảng: Unity để exception của 1 provider bay lên (bỏ cả provider sau + mirror AppLovin); native
        // exception ở main thread là crash app → chặn từng provider, log lại.
        @try {
            [provider LogEvent:trackingEvent];
        } @catch (id e) {
            FG_ERR(@"[Tracking] %@ LogEvent %@ lỗi: %@", FGTrackingServiceName(provider), trackingEvent.EventName,
                   [e isKindOfClass:NSException.class] ? ((NSException *)e).reason : e);
        }
    }
}

+ (BOOL)IsProviderEnabled:(FGTrackingEvent *)trackingEvent provider:(id<IFGTrackingService>)provider {
    NSNumber *type = provider.providerType;
    if (type == nil) return YES;
    const std::vector<ProviderType> provs = trackingEvent.Providers;
    return std::find(provs.begin(), provs.end(), ProviderTypeFrom(type.integerValue)) != provs.end();
}

@end
