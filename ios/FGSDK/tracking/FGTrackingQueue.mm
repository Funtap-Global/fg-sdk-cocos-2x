//
//  FGTrackingQueue.mm — mirror KA/tracking/FGTrackingQueue.kt.
//
#import "FGTrackingQueue.h"
#import "FGTrackingOrchestrator.h"
#import "../util/FGLogHelper.h"

@interface FGTrackingQueue ()
- (void)WarnIfGrowing;
@end

@implementation FGTrackingQueue {
    NSMutableArray *_queue;
    BOOL _hasWarned;
}

+ (NSInteger)WarnThreshold { return 200; }

- (instancetype)init {
    self = [super init];
    if (self) {
        _queue = [NSMutableArray array];
        _hasWarned = NO;
    }
    return self;
}

- (void)EnqueueEvent:(FGTrackingEvent *)trackingEvent {
    if (trackingEvent == nil) return;
    [_queue addObject:trackingEvent];
    [self WarnIfGrowing];
}

- (void)EnqueueUserProperties:(FGSetUserPropertiesEvent *)et {
    if (et == nil) return;
    [_queue addObject:et];
    [self WarnIfGrowing];
}

- (void)WarnIfGrowing {
    if (_hasWarned || (NSInteger)_queue.count < FGTrackingQueue.WarnThreshold) return;
    _hasWarned = YES;
    FG_WARN(@"[Tracking] Queue đã dồn %lu event mà tracking chưa ready — "
            @"nhiều khả năng có provider treo. Không event nào bị bỏ, nhưng nên kiểm tra log init.",
            (unsigned long)_queue.count);
}

- (void)Flush:(FGTrackingOrchestrator *)orchestrator {
    if (orchestrator == nil) return;

    _hasWarned = NO;

    while (_queue.count > 0) {
        id item = _queue.firstObject;
        [_queue removeObjectAtIndex:0];
        if ([item isKindOfClass:FGTrackingEvent.class]) {
            [orchestrator LogEvent:(FGTrackingEvent *)item];
        } else if ([item isKindOfClass:FGSetUserPropertiesEvent.class]) {
            [orchestrator SetUserProperties:((FGSetUserPropertiesEvent *)item).UserProperties];
        }
    }
}

- (void)Clear { [_queue removeAllObjects]; }

- (NSInteger)Count { return (NSInteger)_queue.count; }

- (BOOL)HasWarned { return _hasWarned; }

@end
