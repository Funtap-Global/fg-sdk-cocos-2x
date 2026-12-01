//
//  FGEventRouter.h — U:Analytics/Tracking/Core/FGEventRouter.cs (mirror KA/tracking/FGEventRouter.kt):
//  provider "lạ" (providerType nil) luôn nhận; còn lại chỉ khi có trong `Providers` của event.
//
#pragma once
#import <Foundation/Foundation.h>
#import "IFGTrackingService.h"
#import "FGTrackingEvent.h"

#if !defined(__OBJC__)
#error "FGEventRouter.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGEventRouter : NSObject

- (void)RouteEvent:(nullable FGTrackingEvent *)trackingEvent
         providers:(nullable NSArray<id<IFGTrackingService>> *)providers;

+ (BOOL)IsProviderEnabled:(FGTrackingEvent *)trackingEvent provider:(id<IFGTrackingService>)provider;

@end

NS_ASSUME_NONNULL_END
