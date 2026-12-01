//
//  FGMaxRetry.h — U:Ads/Providers/Max/FGMaxAdsProvider.cs:56-58,116-141 (mirror KA/ads/max/FGMaxRetry.kt): retry load
//  của MAX: tối đa 8 lần, chờ `2 · 2ⁿ` giây (2, 4, 8 … 256s), gọi retry TRƯỚC rồi mới `count++` (delay dùng count trước
//  khi tăng), load OK thì count = 0.
//  Quirk Unity 4.1.0 (giữ 100%, Q14): MAX hardcode, KHÔNG đọc `behavior.retry*` của config (chỉ AdMob đọc).
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGMaxRetry : NSObject

@property (class, nonatomic, readonly) NSInteger MaxRetryAttempts; // 8 — comment C# ghi "tối đa 5 lần" (quirk §16-4)
@property (class, nonatomic, readonly) float BaseRetryDelay;       // 2

/// `BaseRetryDelay * (float)Math.Pow(2, retryCount)` — float như C#.
+ (float)RetryDelaySeconds:(NSInteger)retryCount;

/// `RetryLoadAd(retryCount, loadAction, adFormat)` — log verbatim, hẹn giờ realtime (`WaitForSecondsRealtime`).
/// Trả NO khi đã cạn lượt (không hẹn).
+ (BOOL)RetryLoadAd:(NSInteger)retryCount loadAction:(dispatch_block_t)loadAction adFormat:(NSString *)adFormat;

/// API cũ (log riêng của port) — provider AdMob iOS bản cũ còn gọi; MAX không dùng nữa.
+ (void)retryLoadAd:(NSInteger)count format:(NSString *)format loadAction:(dispatch_block_t)loadAction;

@end

NS_ASSUME_NONNULL_END
