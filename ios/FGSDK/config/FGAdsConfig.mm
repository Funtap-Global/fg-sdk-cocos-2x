//
//  FGAdsConfig.mm — mirror KA/config/FGAdsConfig.kt (U:Config/FGAdsConfig.cs). Parse theo luật Gson của bản
//  Android (FGConfigJson.h); thuật toán FGAdsRuntimeConfig port nguyên văn, Pick = `ios`.
//
#import "FGAdsConfig.h"
#import "FGConfigJson.h"
#import "FGTestAdUnits.h"

// ── Model ────────────────────────────────────────────────────────────────────

@implementation FGAdsConfig

- (instancetype)init {
    if ((self = [super init])) {
        _configVersion = 0;
        _enabled = YES;
        _providers = [[FGProviderList alloc] init];
        _maxSdkKey = @"";
        _admobAppId = [[FGPlatformString alloc] init];
        _behavior = [[FGAdsBehavior alloc] init];
        _formats = [[FGFormatSet alloc] init];
        _max = [[FGMaxUnits alloc] init];
        _admob = [[FGAdmobUnits alloc] init];
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGAdsConfig *c = [[self alloc] init];
    c.configVersion = FGJsonInt(d, @"configVersion", c.configVersion, ctx);
    c.enabled = FGJsonBool(d, @"enabled", c.enabled, ctx);
    c.maxOnlyCountries = FGJsonStringArray(d, @"maxOnlyCountries", c.maxOnlyCountries, ctx);
    c.providers = FGJsonChild(d, @"providers", c.providers, ctx, ^id(NSDictionary *o) {
        return [FGProviderList fromDict:o ctx:ctx];
    });
    c.maxSdkKey = FGJsonString(d, @"maxSdkKey", c.maxSdkKey, ctx);
    c.admobAppId = FGJsonChild(d, @"admobAppId", c.admobAppId, ctx, ^id(NSDictionary *o) {
        return [FGPlatformString fromDict:o ctx:ctx];
    });
    c.behavior = FGJsonChild(d, @"behavior", c.behavior, ctx, ^id(NSDictionary *o) {
        return [FGAdsBehavior fromDict:o ctx:ctx];
    });
    c.formats = FGJsonChild(d, @"formats", c.formats, ctx, ^id(NSDictionary *o) {
        return [FGFormatSet fromDict:o ctx:ctx];
    });
    c.max = FGJsonChild(d, @"max", c.max, ctx, ^id(NSDictionary *o) {
        return [FGMaxUnits fromDict:o ctx:ctx];
    });
    c.admob = FGJsonChild(d, @"admob", c.admob, ctx, ^id(NSDictionary *o) {
        return [FGAdmobUnits fromDict:o ctx:ctx];
    });
    return c;
}

@end

@implementation FGProviderList

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGProviderList *c = [[self alloc] init];
    c.android = FGJsonStringArray(d, @"android", c.android, ctx);
    c.ios = FGJsonStringArray(d, @"ios", c.ios, ctx);
    return c;
}

@end

@implementation FGPlatformString

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGPlatformString *c = [[self alloc] init];
    c.android = FGJsonString(d, @"android", c.android, ctx);
    c.ios = FGJsonString(d, @"ios", c.ios, ctx);
    return c;
}

@end

@implementation FGAdsBehavior

- (instancetype)init {
    if ((self = [super init])) {
        _retryBaseSeconds = 4;
        _retryMaxSeconds = 64;
        _retryMaxAttempts = 6;
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGAdsBehavior *c = [[self alloc] init];
    c.retryBaseSeconds = FGJsonInt(d, @"retryBaseSeconds", c.retryBaseSeconds, ctx);
    c.retryMaxSeconds = FGJsonInt(d, @"retryMaxSeconds", c.retryMaxSeconds, ctx);
    c.retryMaxAttempts = FGJsonInt(d, @"retryMaxAttempts", c.retryMaxAttempts, ctx);
    return c;
}

@end

// Lớp con đọc thêm field riêng qua -readFrom:ctx: (Gson đọc mọi field của cả cây kế thừa).
@interface FGFormatBehavior ()
- (void)readFrom:(NSDictionary *)d ctx:(FGJsonContext *)ctx;
@end

@implementation FGFormatBehavior

- (instancetype)init {
    if ((self = [super init])) {
        _enabled = NO;
        _autoLoad = YES;
    }
    return self;
}

- (void)readFrom:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    self.enabled = FGJsonBool(d, @"enabled", self.enabled, ctx);
    self.autoLoad = FGJsonBool(d, @"autoLoad", self.autoLoad, ctx);
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGFormatBehavior *c = [[self alloc] init];
    [c readFrom:d ctx:ctx];
    return c;
}

@end

@implementation FGFullscreenFormat

- (instancetype)init {
    if ((self = [super init])) {
        _autoReloadAfterClose = YES;
    }
    return self;
}

- (void)readFrom:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    [super readFrom:d ctx:ctx];
    self.autoReloadAfterClose = FGJsonBool(d, @"autoReloadAfterClose", self.autoReloadAfterClose, ctx);
}

@end

@implementation FGBannerFormat

- (instancetype)init {
    if ((self = [super init])) {
        _adaptive = NO;
        _position = nil;
    }
    return self;
}

- (void)readFrom:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    [super readFrom:d ctx:ctx];
    self.adaptive = FGJsonBool(d, @"adaptive", self.adaptive, ctx);
    self.position = FGJsonString(d, @"position", self.position, ctx);
}

@end

@implementation FGFormatSet

- (instancetype)init {
    if ((self = [super init])) {
        _interstitial = [[FGFullscreenFormat alloc] init];
        _rewarded = [[FGFullscreenFormat alloc] init];
        _appOpen = [[FGFullscreenFormat alloc] init];
        _banner = [[FGBannerFormat alloc] init];
        _mrec = [[FGFormatBehavior alloc] init];
        _native = [[FGFormatBehavior alloc] init];
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGFormatSet *c = [[self alloc] init];
    c.interstitial = FGJsonChild(d, @"interstitial", c.interstitial, ctx, ^id(NSDictionary *o) {
        return [FGFullscreenFormat fromDict:o ctx:ctx];
    });
    c.rewarded = FGJsonChild(d, @"rewarded", c.rewarded, ctx, ^id(NSDictionary *o) {
        return [FGFullscreenFormat fromDict:o ctx:ctx];
    });
    c.appOpen = FGJsonChild(d, @"appOpen", c.appOpen, ctx, ^id(NSDictionary *o) {
        return [FGFullscreenFormat fromDict:o ctx:ctx];
    });
    c.banner = FGJsonChild(d, @"banner", c.banner, ctx, ^id(NSDictionary *o) {
        return [FGBannerFormat fromDict:o ctx:ctx];
    });
    c.mrec = FGJsonChild(d, @"mrec", c.mrec, ctx, ^id(NSDictionary *o) {
        return [FGFormatBehavior fromDict:o ctx:ctx];
    });
    c.native = FGJsonChild(d, @"native", c.native, ctx, ^id(NSDictionary *o) {
        return [FGFormatBehavior fromDict:o ctx:ctx];
    });
    return c;
}

@end

@implementation FGSimpleUnit

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGSimpleUnit *c = [[self alloc] init];
    c.android = FGJsonString(d, @"android", c.android, ctx);
    c.ios = FGJsonString(d, @"ios", c.ios, ctx);
    return c;
}

@end

@implementation FGMaxFloors

+ (NSString *)All { return @"all"; }

@end

@implementation FGMaxFloorUnit

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGMaxFloorUnit *c = [[self alloc] init];
    c.floor = FGJsonString(d, @"floor", c.floor, ctx);
    c.android = FGJsonString(d, @"android", c.android, ctx);
    c.ios = FGJsonString(d, @"ios", c.ios, ctx);
    return c;
}

@end

@implementation FGMaxUnits

- (instancetype)init {
    if ((self = [super init])) {
        _interstitial = [[FGSimpleUnit alloc] init];
        _rewarded = [[FGSimpleUnit alloc] init];
        _banner = [[FGSimpleUnit alloc] init];
        _mrec = [[FGSimpleUnit alloc] init];
        _appOpen = [[FGSimpleUnit alloc] init];
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGMaxUnits *c = [[self alloc] init];
    id (^unit)(NSDictionary *) = ^id(NSDictionary *o) { return [FGSimpleUnit fromDict:o ctx:ctx]; };
    id (^floorUnit)(NSDictionary *) = ^id(NSDictionary *o) { return [FGMaxFloorUnit fromDict:o ctx:ctx]; };
    c.interstitial = FGJsonChild(d, @"interstitial", c.interstitial, ctx, unit);
    c.rewarded = FGJsonChild(d, @"rewarded", c.rewarded, ctx, unit);
    c.banner = FGJsonChild(d, @"banner", c.banner, ctx, unit);
    c.mrec = FGJsonChild(d, @"mrec", c.mrec, ctx, unit);
    c.appOpen = FGJsonChild(d, @"appOpen", c.appOpen, ctx, unit);
    c.interstitialFloors = FGJsonObjectArray(d, @"interstitialFloors", c.interstitialFloors, ctx, floorUnit);
    c.rewardedFloors = FGJsonObjectArray(d, @"rewardedFloors", c.rewardedFloors, ctx, floorUnit);
    return c;
}

@end

@implementation FGPositionEntry

- (instancetype)init {
    if ((self = [super init])) {
        _enabled = NO;
        _autoLoad = YES;
        _autoReloadAfterClose = YES;
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGPositionEntry *c = [[self alloc] init];
    c.group = FGJsonString(d, @"group", c.group, ctx);
    c.enabled = FGJsonBool(d, @"enabled", c.enabled, ctx);
    c.android = FGJsonString(d, @"android", c.android, ctx);
    c.ios = FGJsonString(d, @"ios", c.ios, ctx);
    c.autoLoad = FGJsonBool(d, @"autoLoad", c.autoLoad, ctx);
    c.autoReloadAfterClose = FGJsonBool(d, @"autoReloadAfterClose", c.autoReloadAfterClose, ctx);
    return c;
}

@end

@implementation FGNativeEntry

- (instancetype)init {
    if ((self = [super init])) {
        _enabled = NO;
        _autoLoad = NO;
        _closeDelaySeconds = 0;
        _reloadAfterClose = NO;
        _closeOnClick = NO;
        _autoNextSeconds = 0;
        _dimCloseButton = NO;
        _reloadSeconds = 0;
        _heightFraction = 0.0f;
        _reloadOnRotate = NO;
        _collapsible = NO;
        _expandOnActive = NO;
        _collapseDelaySeconds = 0;
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGNativeEntry *c = [[self alloc] init];
    c.group = FGJsonString(d, @"group", c.group, ctx);
    c.enabled = FGJsonBool(d, @"enabled", c.enabled, ctx);
    c.autoLoad = FGJsonBool(d, @"autoLoad", c.autoLoad, ctx);
    c.layout = FGJsonString(d, @"layout", c.layout, ctx);
    c.closeDelaySeconds = FGJsonInt(d, @"closeDelaySeconds", c.closeDelaySeconds, ctx);
    c.reloadAfterClose = FGJsonBool(d, @"reloadAfterClose", c.reloadAfterClose, ctx);
    c.closeOnClick = FGJsonBool(d, @"closeOnClick", c.closeOnClick, ctx);
    c.nextIds = FGJsonStringArray(d, @"nextIds", c.nextIds, ctx);
    c.autoNextSeconds = FGJsonInt(d, @"autoNextSeconds", c.autoNextSeconds, ctx);
    c.dimCloseButton = FGJsonBool(d, @"dimCloseButton", c.dimCloseButton, ctx);
    c.position = FGJsonString(d, @"position", c.position, ctx);
    c.reloadSeconds = FGJsonInt(d, @"reloadSeconds", c.reloadSeconds, ctx);
    c.heightFraction = FGJsonFloat(d, @"heightFraction", c.heightFraction, ctx);
    c.reloadOnRotate = FGJsonBool(d, @"reloadOnRotate", c.reloadOnRotate, ctx);
    c.collapsible = FGJsonBool(d, @"collapsible", c.collapsible, ctx);
    c.expandOnActive = FGJsonBool(d, @"expandOnActive", c.expandOnActive, ctx);
    c.collapseDelaySeconds = FGJsonInt(d, @"collapseDelaySeconds", c.collapseDelaySeconds, ctx);
    c.id_ = FGJsonString(d, @"id", c.id_, ctx);
    return c;
}

- (BOOL)UsesHeightFraction { return _heightFraction > 0.0f && _heightFraction <= 1.0f; }

@end

const NSInteger FGNativeCustomEntryMaxIds = 3;
NSString *const FGNativeCustomFormatInline = @"inline";
NSString *const FGNativeCustomFormatFullscreen = @"fullscreen";

@implementation FGNativeCustomEntry

- (instancetype)init {
    if ((self = [super init])) {
        _enabled = NO;
        _reloadSeconds = 0;
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGNativeCustomEntry *c = [[self alloc] init];
    c.group = FGJsonString(d, @"group", c.group, ctx);
    c.enabled = FGJsonBool(d, @"enabled", c.enabled, ctx);
    c.ids = FGJsonStringArray(d, @"ids", c.ids, ctx);
    c.format = FGJsonString(d, @"format", c.format, ctx);
    c.reloadSeconds = FGJsonInt(d, @"reloadSeconds", c.reloadSeconds, ctx);
    return c;
}

- (BOOL)IsFullscreen { return [_format isEqualToString:FGNativeCustomFormatFullscreen]; }

@end

@implementation FGNativeUnits

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGNativeUnits *c = [[self alloc] init];
    id (^entry)(NSDictionary *) = ^id(NSDictionary *o) { return [FGNativeEntry fromDict:o ctx:ctx]; };
    c.fullscreen = FGJsonObjectArray(d, @"fullscreen", c.fullscreen, ctx, entry);
    c.inline_ = FGJsonObjectArray(d, @"inline", c.inline_, ctx, entry);
    c.custom = FGJsonObjectArray(d, @"custom", c.custom, ctx, ^id(NSDictionary *o) {
        return [FGNativeCustomEntry fromDict:o ctx:ctx];
    });
    return c;
}

@end

@implementation FGAdmobUnits

- (instancetype)init {
    if ((self = [super init])) {
        _rewarded = [[FGSimpleUnit alloc] init];
        _banner = [[FGSimpleUnit alloc] init];
        _mrec = [[FGSimpleUnit alloc] init];
        _native = [[FGNativeUnits alloc] init];
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGAdmobUnits *c = [[self alloc] init];
    id (^unit)(NSDictionary *) = ^id(NSDictionary *o) { return [FGSimpleUnit fromDict:o ctx:ctx]; };
    id (^pos)(NSDictionary *) = ^id(NSDictionary *o) { return [FGPositionEntry fromDict:o ctx:ctx]; };
    c.rewarded = FGJsonChild(d, @"rewarded", c.rewarded, ctx, unit);
    c.banner = FGJsonChild(d, @"banner", c.banner, ctx, unit);
    c.mrec = FGJsonChild(d, @"mrec", c.mrec, ctx, unit);
    c.interstitial = FGJsonObjectArray(d, @"interstitial", c.interstitial, ctx, pos);
    c.appOpen = FGJsonObjectArray(d, @"appOpen", c.appOpen, ctx, pos);
    c.native = FGJsonChild(d, @"native", c.native, ctx, ^id(NSDictionary *o) {
        return [FGNativeUnits fromDict:o ctx:ctx];
    });
    return c;
}

@end

// ── Kết quả phân giải ────────────────────────────────────────────────────────

@implementation FGResolvedUnit

- (instancetype)initWithProvider:(FGAdProvider)provider format:(FGAdFormat)format group:(NSString *)group {
    if ((self = [super init])) {
        _Provider = provider;
        _Format = format;
        _Group = [group copy];
        _AdUnitId = nil;
        _IsFallback = NO;
        _NativeEntry = nil;
    }
    return self;
}

- (BOOL)IsValid { return _AdUnitId.length > 0; }

- (NSString *)description {
    return [NSString stringWithFormat:@"%@/%@ group='%@' unit='%@'%@",
            FGAdProviderName(_Provider), FGAdFormatName(_Format), _Group ?: @"", _AdUnitId ?: @"",
            _IsFallback ? @" (fallback)" : @""];
}

@end

@implementation FGMaxResolvedFloor

- (instancetype)initWithFloor:(NSString *)floor adUnitId:(NSString *)adUnitId {
    if ((self = [super init])) {
        _Floor = [floor copy];
        _AdUnitId = [adUnitId copy];
    }
    return self;
}

- (NSString *)description { return [NSString stringWithFormat:@"%@:%@", _Floor, _AdUnitId]; }

@end

// ── FGAdsRuntimeConfig ───────────────────────────────────────────────────────

@implementation FGAdsRuntimeConfig {
    NSMutableArray<NSNumber *> *_providers;
    // @(format) → (group → entry) / thứ tự entry đang bật. Chỉ inter/appOpen AdMob và 2 loại native.
    NSMutableDictionary<NSNumber *, NSDictionary<NSString *, FGPositionEntry *> *> *_admobPositions;
    NSMutableDictionary<NSNumber *, NSArray<FGPositionEntry *> *> *_admobPositionOrder;
    NSMutableDictionary<NSNumber *, NSDictionary<NSString *, FGNativeEntry *> *> *_nativePositions;
    NSMutableDictionary<NSNumber *, NSArray<FGNativeEntry *> *> *_nativePositionOrder;
}

- (instancetype)initWithRaw:(FGAdsConfig *)raw {
    return [self initWithRaw:raw testAds:FGTestAdUnits.Enabled];
}

- (instancetype)initWithRaw:(FGAdsConfig *)raw testAds:(BOOL)testAds {
    if ((self = [super init])) {
        _Raw = raw ?: [[FGAdsConfig alloc] init];
        _providers = [NSMutableArray array];
        _admobPositions = [NSMutableDictionary dictionary];
        _admobPositionOrder = [NSMutableDictionary dictionary];
        _nativePositions = [NSMutableDictionary dictionary];
        _nativePositionOrder = [NSMutableDictionary dictionary];

        // TRƯỚC mọi Index*: mọi đường hạ nguồn (kể cả native đi thẳng qua NativeEntries) chắc chắn thấy id test.
        if (testAds) [FGTestAdUnits Apply:_Raw];

        for (id name in [FGAdsRuntimeConfig PlatformProviderNames:_Raw.providers]) {
            FGAdProvider p = [FGAdsRuntimeConfig ParseProvider:FGJsonItem(name)];
            if (p != FGAdProviderUnknown && ![_providers containsObject:@(p)]) [_providers addObject:@(p)];
        }

        [self indexAdmob:FGAdFormatInterstitial entries:_Raw.admob.interstitial];
        [self indexAdmob:FGAdFormatAppOpen entries:_Raw.admob.appOpen];
        [self indexNative:FGAdFormatNativeFullscreen entries:_Raw.admob.native.fullscreen];
        [self indexNative:FGAdFormatNativeInline entries:_Raw.admob.native.inline_];
    }
    return self;
}

- (NSArray<NSNumber *> *)Providers { return [_providers copy]; }

// ─── Provider ───

- (NSMutableArray<NSNumber *> *)ProvidersFor:(NSString *)countryCode {
    if (![self IsMaxOnlyCountry:countryCode]) return [_providers mutableCopy];

    NSMutableArray<NSNumber *> *filtered = [NSMutableArray array];
    for (NSNumber *p in _providers)
        if (p.integerValue == FGAdProviderMax) [filtered addObject:p];
    return filtered;
}

- (BOOL)IsMaxOnlyCountry:(NSString *)countryCode {
    if (countryCode.length == 0) return NO;
    NSArray *list = _Raw.maxOnlyCountries;
    if (list == nil) return NO;
    for (id item in list) {
        NSString *c = FGJsonItem(item);
        if (c != nil && [c caseInsensitiveCompare:countryCode] == NSOrderedSame) return YES;
    }
    return NO;
}

// ─── Format behavior ───

- (FGFormatBehavior *)BehaviorOf:(FGAdFormat)format {
    FGFormatSet *f = _Raw.formats ?: [[FGFormatSet alloc] init];
    switch (format) {
        case FGAdFormatInterstitial:     return f.interstitial;
        case FGAdFormatRewarded:         return f.rewarded;
        case FGAdFormatBanner:           return f.banner;
        case FGAdFormatMRec:             return f.mrec;
        case FGAdFormatAppOpen:          return f.appOpen;
        case FGAdFormatNativeFullscreen:
        case FGAdFormatNativeInline:     return f.native;
    }
    return nil;
}

- (BOOL)IsFormatEnabled:(FGAdFormat)format {
    FGFormatBehavior *b = [self BehaviorOf:format];
    return _Raw.enabled && (b != nil && b.enabled);
}

- (FGFullscreenFormat *)FullscreenOf:(FGAdFormat)format {
    FGFormatSet *f = _Raw.formats;
    if (f == nil) return nil;
    switch (format) {
        case FGAdFormatInterstitial: return f.interstitial;
        case FGAdFormatRewarded:     return f.rewarded;
        case FGAdFormatAppOpen:      return f.appOpen;
        default:                     return nil;
    }
}

- (BOOL)AdaptiveBanner { return _Raw.formats.banner.adaptive; }

- (NSString *)BannerPosition { return _Raw.formats.banner.position; }

- (BOOL)AutoLoad:(FGAdFormat)format group:(NSString *)group {
    FGFormatBehavior *b = [self BehaviorOf:format];
    if (b != nil && !b.autoLoad) return NO;

    if (format == FGAdFormatNativeFullscreen || format == FGAdFormatNativeInline) {
        if (group.length == 0) return NO;
        NSDictionary<NSString *, FGNativeEntry *> *nmap = _nativePositions[@(format)];
        if (nmap == nil) return NO;
        FGNativeEntry *e = nmap[group];
        return e != nil && e.autoLoad;
    }

    if (group.length == 0) return YES;
    NSDictionary<NSString *, FGPositionEntry *> *map = _admobPositions[@(format)];
    if (map == nil) return YES;
    FGPositionEntry *entry = map[group];
    if (entry == nil) return YES;
    return entry.autoLoad;
}

- (BOOL)AutoReloadAfterClose:(FGAdFormat)format adUnitId:(NSString *)adUnitId {
    FGFullscreenFormat *fs = [self FullscreenOf:format];
    if (fs != nil && !fs.autoReloadAfterClose) return NO;

    if (adUnitId.length == 0) return YES;
    NSArray<FGPositionEntry *> *order = _admobPositionOrder[@(format)];
    if (order == nil) return YES;

    BOOL matched = NO;
    for (FGPositionEntry *e in order) {
        if (![[FGAdsRuntimeConfig Pick:e] isEqualToString:adUnitId]) continue;
        if (e.autoReloadAfterClose) return YES;
        matched = YES;
    }
    return !matched;
}

// ─── Resolve ───

- (FGResolvedUnit *)Resolve:(FGAdProvider)provider format:(FGAdFormat)format group:(NSString *)group {
    FGResolvedUnit *result = [[FGResolvedUnit alloc] initWithProvider:provider format:format group:group];

    if (provider == FGAdProviderMax) {
        result.AdUnitId = [FGAdsRuntimeConfig Pick:[self maxUnitOf:format]];
        // SỬA (QD3a): Unity chỉ trả unit PHẲNG → khai interstitialFloors/rewardedFloors mà để trống
        // max.interstitial/max.rewarded thì orchestrator coi MAX không có unit, MAX inter/reward chết hẳn
        // (⚠️Q1, U:Config/FGAdsConfig.cs:749-753 + U:Ads/Core/FGAdsOrchestrator.cs:389-390). Trả tầng đầu
        // để orchestrator không chặn; provider MAX vẫn tự chạy waterfall theo MaxFloorsOf.
        if (result.AdUnitId.length == 0) {
            NSArray<FGMaxResolvedFloor *> *floors = [self MaxFloorsOf:format];
            if (floors.count > 0) result.AdUnitId = floors[0].AdUnitId;
        }
        return result;
    }

    if (provider == FGAdProviderNative) {
        BOOL nativeFallback = NO;
        FGNativeEntry *entry = [self resolveNative:format group:group fallback:&nativeFallback];
        result.NativeEntry = entry;
        result.IsFallback = nativeFallback;
        result.AdUnitId = entry.id_;
        if (nativeFallback && entry != nil && entry.group.length > 0) result.Group = entry.group;
        return result;
    }

    // AdMob (kể cả Unknown — y C#). Ba format không chia group thì trả unit thẳng — group bị bỏ qua như MAX.
    switch (format) {
        case FGAdFormatRewarded: result.AdUnitId = [FGAdsRuntimeConfig Pick:_Raw.admob.rewarded]; return result;
        case FGAdFormatBanner:   result.AdUnitId = [FGAdsRuntimeConfig Pick:_Raw.admob.banner]; return result;
        case FGAdFormatMRec:     result.AdUnitId = [FGAdsRuntimeConfig Pick:_Raw.admob.mrec]; return result;
        default: break;
    }

    BOOL fallback = NO;
    FGPositionEntry *posEntry = [self resolveAdmobPosition:format group:group fallback:&fallback];
    result.IsFallback = fallback;
    if (posEntry != nil) {
        result.AdUnitId = [FGAdsRuntimeConfig Pick:posEntry];
        if (fallback && posEntry.group.length > 0) result.Group = posEntry.group;
    }
    return result;
}

- (FGSimpleUnit *)maxUnitOf:(FGAdFormat)format {
    FGMaxUnits *m = _Raw.max ?: [[FGMaxUnits alloc] init];
    switch (format) {
        case FGAdFormatInterstitial: return m.interstitial;
        case FGAdFormatRewarded:     return m.rewarded;
        case FGAdFormatBanner:       return m.banner;
        case FGAdFormatMRec:         return m.mrec;
        case FGAdFormatAppOpen:      return m.appOpen;
        default:                     return nil;
    }
}

- (NSMutableArray<FGMaxResolvedFloor *> *)MaxFloorsOf:(FGAdFormat)format {
    NSMutableArray<FGMaxResolvedFloor *> *list = [NSMutableArray array];
    NSArray *arr = [self maxFloorArrayOf:format];
    if (arr == nil) return list;

    for (id item in arr) {
        FGMaxFloorUnit *f = FGJsonItem(item);
        if (f == nil) continue;
        NSString *unitId = [FGAdsRuntimeConfig Pick:f];
        if (FGIsBlank(unitId)) continue;
        NSString *floorName = f.floor;
        [list addObject:[[FGMaxResolvedFloor alloc] initWithFloor:(FGIsBlank(floorName) ? FGMaxFloors.All : FGTrim(floorName))
                                                         adUnitId:FGTrim(unitId)]];
    }
    return list;
}

- (NSArray *)maxFloorArrayOf:(FGAdFormat)format {
    FGMaxUnits *m = _Raw.max ?: [[FGMaxUnits alloc] init];
    switch (format) {
        case FGAdFormatInterstitial: return m.interstitialFloors;
        case FGAdFormatRewarded:     return m.rewardedFloors;
        default:                     return nil;
    }
}

- (NSString *)FirstGroupOf:(FGAdFormat)format {
    NSArray<FGPositionEntry *> *order = _admobPositionOrder[@(format)];
    return order.count > 0 ? order[0].group : nil;
}

- (FGPositionEntry *)resolveAdmobPosition:(FGAdFormat)format group:(NSString *)group fallback:(BOOL *)fallback {
    *fallback = NO;
    NSArray<FGPositionEntry *> *order = _admobPositionOrder[@(format)];
    if (order.count == 0) return nil;

    if (group.length > 0) {
        FGPositionEntry *hit = _admobPositions[@(format)][group];
        if (hit != nil) return hit;
    }
    *fallback = YES;
    return order[0];
}

- (FGNativeEntry *)resolveNative:(FGAdFormat)format group:(NSString *)group fallback:(BOOL *)fallback {
    *fallback = NO;
    NSArray<FGNativeEntry *> *order = _nativePositionOrder[@(format)];
    if (order.count == 0) return nil;

    if (group.length > 0) {
        FGNativeEntry *hit = _nativePositions[@(format)][group];
        if (hit != nil) return hit;
    }
    *fallback = YES;
    return order[0];
}

- (NSArray<FGPositionEntry *> *)AdmobEntries:(FGAdFormat)format {
    return _admobPositionOrder[@(format)] ?: @[];
}

- (NSArray<FGNativeEntry *> *)NativeEntries:(FGAdFormat)format {
    return _nativePositionOrder[@(format)] ?: @[];
}

// ─── Index ───

- (void)indexAdmob:(FGAdFormat)format entries:(NSArray *)entries {
    NSMutableDictionary<NSString *, FGPositionEntry *> *map = [NSMutableDictionary dictionary];
    NSMutableArray<FGPositionEntry *> *order = [NSMutableArray array];

    for (id item in entries) {
        FGPositionEntry *e = FGJsonItem(item);
        if (e == nil || !e.enabled) continue;
        [order addObject:e];
        NSString *g = e.group;
        if (g.length == 0) continue;
        // Trùng group đã bị validator chặn; giữ entry ĐẦU để hành vi ổn định.
        if (map[g] == nil) map[g] = e;
    }

    _admobPositions[@(format)] = [map copy];
    _admobPositionOrder[@(format)] = [order copy];
}

- (void)indexNative:(FGAdFormat)format entries:(NSArray *)entries {
    NSMutableDictionary<NSString *, FGNativeEntry *> *map = [NSMutableDictionary dictionary];
    NSMutableArray<FGNativeEntry *> *order = [NSMutableArray array];

    for (id item in entries) {
        FGNativeEntry *e = FGJsonItem(item);
        if (e == nil || !e.enabled) continue;
        [order addObject:e];
        NSString *g = e.group;
        if (g.length == 0) continue;
        if (map[g] == nil) map[g] = e;
    }

    _nativePositions[@(format)] = [map copy];
    _nativePositionOrder[@(format)] = [order copy];
}

// ─── Static ───

+ (NSArray<NSString *> *)PlatformProviderNames:(FGProviderList *)list {
    if (list == nil) return @[];
    return list.ios ?: @[]; // port iOS: nhánh `ios` (C#: UNITY_IOS && !UNITY_EDITOR)
}

+ (FGAdProvider)ParseProvider:(NSString *)name {
    if (FGIsBlank(name)) return FGAdProviderUnknown;
    NSString *n = [FGTrim(name) lowercaseString];
    if ([n isEqualToString:@"max"] || [n isEqualToString:@"applovin"] || [n isEqualToString:@"applovin_max"])
        return FGAdProviderMax;
    if ([n isEqualToString:@"admob"] || [n isEqualToString:@"google_admob"])
        return FGAdProviderAdMob;
    if ([n isEqualToString:@"native"] || [n isEqualToString:@"nativeadvance"])
        return FGAdProviderNative;
    return FGAdProviderUnknown;
}

+ (NSString *)Pick:(id<FGPlatformPickable>)v {
    if (v == nil) return nil;
    return v.ios;
}

@end
