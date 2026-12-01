//
//  FGAdmobProviderOptions.mm — U:Ads/Providers/Admob/FGAdmobProviderOptions.cs (mirror KA/ads/admob/FGAdmobProviderOptions.kt).
//
#import "FGAdmobProviderOptions.h"

@implementation FGAdmobProviderOptions

- (instancetype)init {
    if ((self = [super init])) {
        _AppId = nil;
        _RetryBaseSeconds = 4;
        _RetryMaxSeconds = 64;
        _RetryMaxAttempts = 6;
        _AutoReloadInterstitial = [^BOOL(NSString *adUnitId) { return YES; } copy];
        _AutoReloadRewarded = [^BOOL(NSString *adUnitId) { return YES; } copy];
        _AutoReloadAppOpen = [^BOOL(NSString *adUnitId) { return YES; } copy];
        _AdaptiveBanner = YES;
        _BannerPosition = @"bottom";
        _MRecPosition = @"center";
        _IsBackfill = NO;
    }
    return self;
}

@end
