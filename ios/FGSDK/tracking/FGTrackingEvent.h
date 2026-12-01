//
//  FGTrackingEvent.h — U:Analytics/Tracking/Models/FGTrackingEvent.cs (mirror KA/tracking/FGTrackingEvent.kt).
//
#pragma once
#import <Foundation/Foundation.h>
#import "../event/FGEventTypes.h"
#import "../util/FGSDKDefines.h"
#include <vector>

#if !defined(__OBJC__)
#error "FGTrackingEvent.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

/// U:…/FGTrackingEvent.cs:7-18 — lời gọi SetUserProperties xếp hàng khi tracking chưa ready.
@interface FGSetUserPropertiesEvent : NSObject

/// Không bao giờ nil (`userProperties ?? new Dictionary`).
@property (nonatomic, copy, readonly) FGParams UserProperties;

- (instancetype)initWithUserProperties:(FGParams _Nullable)userProperties;

@end

/**
 * U:…/FGTrackingEvent.cs:19-79 — event kèm danh sách provider đích. `Parameters` không bao giờ nil
 * (`parameters ?? new Dictionary`) → Firebase gửi không param khi rỗng, AppsFlyer vẫn gửi dict rỗng.
 */
@interface FGTrackingEvent : NSObject

@property (nonatomic, copy, readonly) NSString *EventName;
@property (nonatomic, readonly) std::vector<ProviderType> Providers;
@property (nonatomic, copy, readonly) FGParams Parameters;
/// Unix ms lúc tạo (`DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()`).
@property (nonatomic, readonly) int64_t Timestamp;

- (instancetype)initWithEventName:(NSString *)eventName
                        providers:(std::vector<ProviderType>)providers
                       parameters:(FGParams _Nullable)parameters;

- (instancetype)initWithEventName:(NSString *)eventName providers:(std::vector<ProviderType>)providers;

@end

NS_ASSUME_NONNULL_END
