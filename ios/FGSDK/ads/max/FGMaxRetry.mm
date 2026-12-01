//
//  FGMaxRetry.mm — mirror KA/ads/max/FGMaxRetry.kt.
//
#import "FGMaxRetry.h"
#import "../../util/FGCSharpFormat.h"
#import "../../util/FGLogHelper.h"
#import "../../util/FGMainThreadDispatcher.h"
#include <cmath>

static NSString *const TAG = @"FGMaxRetry";
static const NSInteger kMaxRetryAttempts = 8;
static const float kBaseRetryDelay = 2.0f;

@implementation FGMaxRetry

+ (NSInteger)MaxRetryAttempts { return kMaxRetryAttempts; }
+ (float)BaseRetryDelay { return kBaseRetryDelay; }

+ (float)RetryDelaySeconds:(NSInteger)retryCount {
    return kBaseRetryDelay * (float)std::pow(2.0, (double)retryCount);
}

+ (BOOL)RetryLoadAd:(NSInteger)retryCount loadAction:(dispatch_block_t)loadAction adFormat:(NSString *)adFormat {
    if (retryCount >= kMaxRetryAttempts) {
        FG_WARN(@"[Ads MAX][%@] Max retry (%ld) reached. Stop retrying.", adFormat, (long)kMaxRetryAttempts);
        return NO;
    }

    float delay = [self RetryDelaySeconds:retryCount];
    // `{delay}` của float C# = "G" 7 chữ số: "2", "4" … "256".
    FG_LOG(@"[Ads MAX][%@] Retry #%ld in %@s...", adFormat, (long)(retryCount + 1),
           [FGCSharpFormat FormatG:(double)delay precision:7]);
    [FGMainThreadDispatcher postDelayed:(int64_t)(delay * 1000) action:loadAction];
    return YES;
}

+ (void)retryLoadAd:(NSInteger)count format:(NSString *)format loadAction:(dispatch_block_t)loadAction {
    if (count >= kMaxRetryAttempts) {
        NSLog(@"[%@] %@: retry exhausted (%ld >= %ld)", TAG, format, (long)count, (long)kMaxRetryAttempts);
        return;
    }
    double delaySec = kBaseRetryDelay * std::pow(2.0, (double)count);
    int64_t delayMs = (int64_t)(delaySec * 1000);
    NSLog(@"[%@] %@: retry #%ld in %.1fs", TAG, format, (long)count, delaySec);
    [FGMainThreadDispatcher postDelayed:delayMs action:loadAction];
}

@end
