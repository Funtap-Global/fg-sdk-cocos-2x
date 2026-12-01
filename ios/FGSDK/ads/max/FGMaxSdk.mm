//
//  FGMaxSdk.mm — mirror KA/ads/max/FGMaxSdk.kt (model + callback + FGMaxAdViewPosition).
//
#import "FGMaxSdk.h"

@implementation FGMaxSdkConfiguration

- (instancetype)initWithCountryCode:(NSString *)countryCode {
    if ((self = [super init])) {
        _CountryCode = [countryCode copy];
    }
    return self;
}

@end

@implementation FGMaxAdInfo

- (instancetype)initWithAdUnitIdentifier:(NSString *)adUnitIdentifier
                                AdFormat:(NSString *)adFormat
                             NetworkName:(NSString *)networkName
                        NetworkPlacement:(NSString *)networkPlacement
                               Placement:(NSString *)placement
                      CreativeIdentifier:(NSString *)creativeIdentifier
                                 Revenue:(double)revenue
                        RevenuePrecision:(NSString *)revenuePrecision
                           LatencyMillis:(long long)latencyMillis
                                 DspName:(NSString *)dspName {
    if ((self = [super init])) {
        _AdUnitIdentifier = [adUnitIdentifier copy];
        _AdFormat = [adFormat copy];
        _NetworkName = [networkName copy];
        _NetworkPlacement = [networkPlacement copy];
        _Placement = [placement copy];
        _CreativeIdentifier = [creativeIdentifier copy];
        _Revenue = revenue;
        _RevenuePrecision = [revenuePrecision copy];
        _LatencyMillis = latencyMillis;
        _DspName = [dspName copy];
    }
    return self;
}

@end

@implementation FGMaxErrorInfo

- (instancetype)initWithCode:(NSInteger)code Message:(NSString *)message {
    if ((self = [super init])) {
        _Code = code;
        _Message = [message copy];
    }
    return self;
}

@end

@implementation FGMaxReward

- (instancetype)initWithLabel:(NSString *)label Amount:(NSInteger)amount {
    if ((self = [super init])) {
        _Label = [label copy];
        _Amount = amount;
    }
    return self;
}

@end

@implementation FGMaxFullscreenCallbacks
@end

@implementation FGMaxRewardedCallbacks
@end

@implementation FGMaxAdViewCallbacks
@end

@implementation FGMaxAdViewPosition

+ (NSString *)TopLeft { return @"top_left"; }
+ (NSString *)TopCenter { return @"top_center"; }
+ (NSString *)TopRight { return @"top_right"; }
+ (NSString *)Centered { return @"centered"; }
+ (NSString *)CenterLeft { return @"center_left"; }
+ (NSString *)CenterRight { return @"center_right"; }
+ (NSString *)BottomLeft { return @"bottom_left"; }
+ (NSString *)BottomCenter { return @"bottom_center"; }
+ (NSString *)BottomRight { return @"bottom_right"; }

+ (NSString *)FromInt:(NSInteger)adPosition {
    switch (adPosition) {
        case 0: return self.TopLeft;
        case 1: return self.TopCenter;
        case 2: return self.TopRight;
        case 3: return self.Centered;
        case 4: return self.CenterLeft;
        case 5: return self.CenterRight;
        case 6: return self.BottomLeft;
        case 7: return self.BottomCenter;
        default: return self.BottomRight;
    }
}

@end
