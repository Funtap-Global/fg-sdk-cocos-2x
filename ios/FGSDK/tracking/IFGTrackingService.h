//
//  IFGTrackingService.h — U:Analytics/Tracking/Providers/Base/IFGTrackingService.cs (mirror KA/tracking/IFGTrackingService.kt).
//  1 tracking provider. `Initialize` phải báo `FGEvent::Tracking::OnProviderReady(<type>)` đúng 1 lần kể cả khi init lỗi
//  (không thì tracking chờ tới timeout 10s).
//  `providerType` thay `FGEventRouter.GetProviderType` (Unity đoán theo tên class): @(ProviderType); nil ⇔ provider "lạ",
//  luôn nhận event.
//
#pragma once
#import <Foundation/Foundation.h>
#import "../event/FGEventTypes.h"
#import "../util/FGSDKDefines.h"

#if !defined(__OBJC__)
#error "IFGTrackingService.h là ObjC++ — chỉ include từ file .mm"
#endif

@class FGTrackingEvent;

NS_ASSUME_NONNULL_BEGIN

@protocol IFGTrackingService <NSObject>

/// @(ProviderType); nil = không xác định.
@property (nonatomic, readonly, nullable) NSNumber *providerType;

- (void)Initialize:(BOOL)isConsent isATTAuthorized:(BOOL)isATTAuthorized;
- (void)LogEvent:(FGTrackingEvent *)trackingEvent;
- (void)SetConsent:(BOOL)consent isATTAuthorized:(BOOL)isATTAuthorized;
- (void)SetUserProperties:(FGParams)userpropertiesParam;
- (void)SaveUserId:(NSString *)userId;

@end

/// Tên enum C# của provider để log (`{provider.providerType}` — nil in "null" như Kotlin).
static inline NSString *FGTrackingServiceName(id<IFGTrackingService> _Nullable s) {
    NSNumber *t = s.providerType;
    return t != nil ? ProviderTypeName(ProviderTypeFrom(t.integerValue)) : @"null";
}

NS_ASSUME_NONNULL_END
