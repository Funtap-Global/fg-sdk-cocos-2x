//
//  FGMaxAdUnits.mm — U:Ads/Providers/Max/FGMaxAdUnits.cs (mirror KA/ads/max/FGMaxAdUnits.kt).
//
#import "FGMaxAdUnits.h"
#import "../../config/FGAdsConfig.h" // FGMaxFloors.All

@implementation FGMaxFloor

- (instancetype)initWithName:(NSString *)name Id:(NSString *)adUnitId {
    if ((self = [super init])) {
        _Name = [name copy] ?: FGMaxFloors.All;
        _Id = [adUnitId copy] ?: @"";
    }
    return self;
}

- (instancetype)init {
    return [self initWithName:FGMaxFloors.All Id:@""];
}

@end

@implementation FGMaxAdUnit

- (instancetype)init {
    if ((self = [super init])) {
        _Id = @"";
        _Enabled = NO;
        _Floors = [NSMutableArray array];
    }
    return self;
}

- (NSInteger)FloorCount { return (NSInteger)_Floors.count; }

- (BOOL)IsTiered { return self.FloorCount > 1; }

- (FGMaxFloor *)FloorAt:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_Floors.count) return nil;
    return _Floors[(NSUInteger)index];
}

- (NSString *)FloorNameOf:(NSString *)adUnitId {
    if (adUnitId.length == 0) return nil;
    for (FGMaxFloor *f in _Floors)
        if ([f.Id isEqualToString:adUnitId]) return f.Name;
    return nil;
}

@end

@implementation FGMaxAdUnits

- (instancetype)init {
    if ((self = [super init])) {
        _SdkKey = @"";
        _AdaptiveBanner = YES;
        _BannerPosition = @"bottom";
        _Interstitial = [FGMaxAdUnit new];
        _Rewarded = [FGMaxAdUnit new];
        _Banner = [FGMaxAdUnit new];
        _AppOpen = [FGMaxAdUnit new];
        _MRec = [FGMaxAdUnit new];
    }
    return self;
}

- (NSString *)FloorOf:(NSString *)adUnitId {
    NSString *n = [_Interstitial FloorNameOf:adUnitId];
    if (n != nil) return n;
    n = [_Rewarded FloorNameOf:adUnitId];
    if (n != nil) return n;
    return FGMaxFloors.All;
}

@end
