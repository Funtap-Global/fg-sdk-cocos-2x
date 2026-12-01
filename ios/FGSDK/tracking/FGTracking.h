//
//  FGTracking.h — U:Analytics/Tracking/Public/FGTracking.cs (mirror KA/tracking/FGTracking.kt): nối bus
//  `FGEvent::Tracking::LogEvent*` / `SetUserProperties` vào orchestrator. Overload không chỉ định provider → CHỈ Firebase.
//  `SetConsent` của bus KHÔNG được nối (Unity cũng không — đường chết).
//  Khác nền tảng: game/bridge có thể gọi ngoài main → đưa về main trước khi chạm orchestrator (Unity luôn ở main);
//  đang ở main thì chạy ngay.
//
#pragma once
#import <Foundation/Foundation.h>
#import "../event/FGEventTypes.h"
#import "../util/FGSDKDefines.h"
#include <vector>

#if !defined(__OBJC__)
#error "FGTracking.h là ObjC++ — chỉ include từ file .mm"
#endif

@class FGTrackingOrchestrator;

NS_ASSUME_NONNULL_BEGIN

@interface FGTracking : NSObject

+ (void)InitializeEvent:(FGTrackingOrchestrator *)orchestrator;
+ (void)DestroyEvent;

+ (void)LogEvent:(NSString *)eventName parameters:(FGParams _Nullable)parameters;
+ (void)LogEvent:(NSString *)eventName parameters:(FGParams _Nullable)parameters provider:(ProviderType)provider;
+ (void)LogEvent:(NSString *)eventName parameters:(FGParams _Nullable)parameters
       providers:(std::vector<ProviderType>)providers;
+ (void)LogEvent:(NSString *)eventName;
+ (void)LogEvent:(NSString *)eventName provider:(ProviderType)provider;
+ (void)LogEvent:(NSString *)eventName providers:(std::vector<ProviderType>)providers;
+ (void)SetUserProperties:(FGParams _Nullable)userpropertiesParam;

@end

NS_ASSUME_NONNULL_END
