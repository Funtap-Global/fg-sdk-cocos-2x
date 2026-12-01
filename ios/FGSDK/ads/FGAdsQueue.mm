//
//  FGAdsQueue.mm — U:Ads/Core/FGAdsQueue.cs (mirror KA/ads/FGAdsQueue.kt).
//
#import "FGAdsQueue.h"

@implementation FGAdsQueue {
    NSMutableArray<dispatch_block_t> *_queue;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = [NSMutableArray array];
    }
    return self;
}

- (void)Enqueue:(dispatch_block_t)action {
    if (action == nil) return;
    [_queue addObject:[action copy]];
}

- (void)Flush {
    while (_queue.count > 0) {
        dispatch_block_t action = _queue.firstObject;
        [_queue removeObjectAtIndex:0];
        action();
    }
}

@end
