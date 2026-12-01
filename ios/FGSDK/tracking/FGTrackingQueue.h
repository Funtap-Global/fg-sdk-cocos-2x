//
//  FGTrackingQueue.h — U:Analytics/Tracking/Core/FGTrackingQueue.cs (mirror KA/tracking/FGTrackingQueue.kt).
//  Hàng chờ FIFO chung cho event + SetUserProperties khi tracking chưa ready. Không chặn trên, không drop; chỉ cảnh báo
//  1 lần khi dồn ≥ 200 (ads init song song nên dồn ít là bình thường).
//
#pragma once
#import <Foundation/Foundation.h>
#import "FGTrackingEvent.h"

#if !defined(__OBJC__)
#error "FGTrackingQueue.h là ObjC++ — chỉ include từ file .mm"
#endif

@class FGTrackingOrchestrator;

NS_ASSUME_NONNULL_BEGIN

@interface FGTrackingQueue : NSObject

@property (class, nonatomic, readonly) NSInteger WarnThreshold; // 200

- (void)EnqueueEvent:(nullable FGTrackingEvent *)trackingEvent;
- (void)EnqueueUserProperties:(nullable FGSetUserPropertiesEvent *)et;

/// Mỗi item gọi lại orchestrator (đã Ready) → đi router + mirror AppLovin đúng lúc flush.
- (void)Flush:(nullable FGTrackingOrchestrator *)orchestrator;

- (void)Clear;

@property (nonatomic, readonly) NSInteger Count;
@property (nonatomic, readonly) BOOL HasWarned;

@end

NS_ASSUME_NONNULL_END
