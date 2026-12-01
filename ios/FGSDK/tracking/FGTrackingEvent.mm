//
//  FGTrackingEvent.mm — mirror KA/tracking/FGTrackingEvent.kt.
//
#import "FGTrackingEvent.h"
#include <utility>

@implementation FGSetUserPropertiesEvent

- (instancetype)initWithUserProperties:(FGParams)userProperties {
    self = [super init];
    if (self) {
        _UserProperties = [userProperties copy] ?: @{};
    }
    return self;
}

@end

@implementation FGTrackingEvent

- (instancetype)initWithEventName:(NSString *)eventName
                        providers:(std::vector<ProviderType>)providers
                       parameters:(FGParams)parameters {
    self = [super init];
    if (self) {
        _EventName = [eventName copy] ?: @"";
        _Providers = std::move(providers);
        // copy: game có thể sửa NSMutableDictionary sau khi gọi, event nằm trong queue không được đổi theo.
        _Parameters = [parameters copy] ?: @{};
        _Timestamp = (int64_t)([NSDate date].timeIntervalSince1970 * 1000.0);
    }
    return self;
}

- (instancetype)initWithEventName:(NSString *)eventName providers:(std::vector<ProviderType>)providers {
    return [self initWithEventName:eventName providers:std::move(providers) parameters:nil];
}

@end
