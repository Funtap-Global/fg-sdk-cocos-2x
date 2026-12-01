//
//  FGAdsQueue.h — U:Ads/Core/FGAdsQueue.cs (mirror KA/ads/FGAdsQueue.kt): hàng đợi request ads.
//  Quirk Unity 4.1.0 (giữ 100%, §16-1): orchestrator chỉ `Flush`, KHÔNG chỗ nào `Enqueue` — request lúc Initializing
//  bị bỏ (log "bỏ qua request này (không hoãn lại)").
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGAdsQueue : NSObject

- (void)Enqueue:(nullable dispatch_block_t)action;
- (void)Flush;

@end

NS_ASSUME_NONNULL_END
