//
//  FGConfigV1.mm — mirror KA/config/FGConfigV1.kt (LỆCH CÓ CHỦ Ý QD2: đọc + map config v1).
//
#import "FGConfigV1.h"
#import "FGConfigJson.h"
#import "FGConfigValidator.h"

// ── Model v1 ─────────────────────────────────────────────────────────────────

@implementation FGMainConfigV1

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGMainConfigV1 *c = [[self alloc] init];
    c.enabled_packages = FGJsonStringArray(d, @"enabled_packages", c.enabled_packages, ctx);
    c.maxOnlyCountries = FGJsonStringArray(d, @"maxOnlyCountries", c.maxOnlyCountries, ctx);
    c.android = FGJsonChild(d, @"android", c.android, ctx, ^id(NSDictionary *o) {
        return [FGPlatformConfigV1 fromDict:o ctx:ctx];
    });
    c.ios = FGJsonChild(d, @"ios", c.ios, ctx, ^id(NSDictionary *o) {
        return [FGPlatformConfigV1 fromDict:o ctx:ctx];
    });
    c.listDevice = FGJsonStringArray(d, @"listDevice", c.listDevice, ctx);
    return c;
}

@end

@implementation FGPlatformConfigV1

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGPlatformConfigV1 *c = [[self alloc] init];
    c.MediationType = FGJsonInt(d, @"MediationType", c.MediationType, ctx);
    c.base_api_domain = FGJsonString(d, @"base_api_domain", c.base_api_domain, ctx);
    c.app_key = FGJsonString(d, @"app_key", c.app_key, ctx);
    c.game_code = FGJsonString(d, @"game_code", c.game_code, ctx);
    c.enabled_packages = FGJsonStringArray(d, @"enabled_packages", c.enabled_packages, ctx);
    c.main_ads_config = FGJsonChild(d, @"main_ads_config", c.main_ads_config, ctx, ^id(NSDictionary *o) {
        return [FGCustomAdsMediationConfigV1 fromDict:o ctx:ctx];
    });
    c.appsflyer_configs = FGJsonChild(d, @"appsflyer_configs", c.appsflyer_configs, ctx, ^id(NSDictionary *o) {
        return [FGAppsflyerConfigV1 fromDict:o ctx:ctx];
    });
    c.privacy_configs = FGJsonChild(d, @"privacy_configs", c.privacy_configs, ctx, ^id(NSDictionary *o) {
        return [FGPrivacyConfigV1 fromDict:o ctx:ctx];
    });
    c.package_name = FGJsonString(d, @"package_name", c.package_name, ctx);
    return c;
}

@end

@implementation FGCustomAdsMediationConfigV1

- (instancetype)init {
    if ((self = [super init])) {
        _primaryAdUnitConfig = [[FGAdsAdUnitConfigV1 alloc] init];
        _backfillConfig = [[FGBackfillConfigV1 alloc] init];
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGCustomAdsMediationConfigV1 *c = [[self alloc] init];
    c.primaryProvider = FGJsonInt(d, @"primaryProvider", c.primaryProvider, ctx);
    c.max_sdk_key = FGJsonString(d, @"max_sdk_key", c.max_sdk_key, ctx);
    c.google_admob_app_id = FGJsonString(d, @"google_admob_app_id", c.google_admob_app_id, ctx);
    c.primaryAdUnitConfig = FGJsonChild(d, @"primaryAdUnitConfig", c.primaryAdUnitConfig, ctx, ^id(NSDictionary *o) {
        return [FGAdsAdUnitConfigV1 fromDict:o ctx:ctx];
    });
    c.backfillConfig = FGJsonChild(d, @"backfillConfig", c.backfillConfig, ctx, ^id(NSDictionary *o) {
        return [FGBackfillConfigV1 fromDict:o ctx:ctx];
    });
    return c;
}

@end

@implementation FGAdsAdUnitConfigV1

- (instancetype)init {
    if ((self = [super init])) {
        _Interstitial = [[FGPlatformAdUnitV1 alloc] init];
        _Rewarded = [[FGPlatformAdUnitV1 alloc] init];
        _Banner = [[FGPlatformAdUnitV1 alloc] init];
        _AppOpen = [[FGPlatformAdUnitV1 alloc] init];
        _MRec = [[FGPlatformAdUnitV1 alloc] init];
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGAdsAdUnitConfigV1 *c = [[self alloc] init];
    id (^unit)(NSDictionary *) = ^id(NSDictionary *o) { return [FGPlatformAdUnitV1 fromDict:o ctx:ctx]; };
    c.Interstitial = FGJsonChild(d, @"Interstitial", c.Interstitial, ctx, unit);
    c.Rewarded = FGJsonChild(d, @"Rewarded", c.Rewarded, ctx, unit);
    c.Banner = FGJsonChild(d, @"Banner", c.Banner, ctx, unit);
    c.AppOpen = FGJsonChild(d, @"AppOpen", c.AppOpen, ctx, unit);
    c.MRec = FGJsonChild(d, @"MRec", c.MRec, ctx, unit);
    return c;
}

@end

@implementation FGPlatformAdUnitV1

- (instancetype)init {
    if ((self = [super init])) {
        _IsAutoLoad = YES;
        _EnableAds = YES;
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGPlatformAdUnitV1 *c = [[self alloc] init];
    c.AdUnitID = FGJsonString(d, @"AdUnitID", c.AdUnitID, ctx);
    c.IsAutoLoad = FGJsonBool(d, @"IsAutoLoad", c.IsAutoLoad, ctx);
    c.EnableAds = FGJsonBool(d, @"EnableAds", c.EnableAds, ctx);
    return c;
}

@end

@implementation FGBackfillConfigV1

- (instancetype)init {
    if ((self = [super init])) {
        _Interstitial = [[FGBackfillRuleV1 alloc] init];
        _Rewarded = [[FGBackfillRuleV1 alloc] init];
        _Banner = [[FGBackfillRuleV1 alloc] init];
        _AppOpen = [[FGBackfillRuleV1 alloc] init];
        _MRec = [[FGBackfillRuleV1 alloc] init];
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGBackfillConfigV1 *c = [[self alloc] init];
    id (^rule)(NSDictionary *) = ^id(NSDictionary *o) { return [FGBackfillRuleV1 fromDict:o ctx:ctx]; };
    c.Interstitial = FGJsonChild(d, @"Interstitial", c.Interstitial, ctx, rule);
    c.Rewarded = FGJsonChild(d, @"Rewarded", c.Rewarded, ctx, rule);
    c.Banner = FGJsonChild(d, @"Banner", c.Banner, ctx, rule);
    c.AppOpen = FGJsonChild(d, @"AppOpen", c.AppOpen, ctx, rule);
    c.MRec = FGJsonChild(d, @"MRec", c.MRec, ctx, rule);
    return c;
}

@end

@implementation FGBackfillRuleV1

- (instancetype)init {
    if ((self = [super init])) {
        _Enable = NO;
        _AdUnitID = @"";
        _IsAutoLoad = YES;
        _AdType = 0;
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGBackfillRuleV1 *c = [[self alloc] init];
    c.Enable = FGJsonBool(d, @"Enable", c.Enable, ctx);
    c.AdUnitID = FGJsonString(d, @"AdUnitID", c.AdUnitID, ctx);
    c.IsAutoLoad = FGJsonBool(d, @"IsAutoLoad", c.IsAutoLoad, ctx);
    c.AdType = FGJsonInt(d, @"AdType", c.AdType, ctx);
    return c;
}

@end

@implementation FGAppsflyerConfigV1

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGAppsflyerConfigV1 *c = [[self alloc] init];
    c.DevKey = FGJsonString(d, @"DevKey", c.DevKey, ctx);
    c.AppId = FGJsonString(d, @"AppId", c.AppId, ctx);
    return c;
}

@end

@implementation FGPrivacyConfigV1

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGPrivacyConfigV1 *c = [[self alloc] init];
    c.privacy_policy_url = FGJsonString(d, @"privacy_policy_url", c.privacy_policy_url, ctx);
    c.terms_of_service_url = FGJsonString(d, @"terms_of_service_url", c.terms_of_service_url, ctx);
    c.users_tracking_usage_description =
        FGJsonString(d, @"users_tracking_usage_description", c.users_tracking_usage_description, ctx);
    return c;
}

@end

// ── Mapper ───────────────────────────────────────────────────────────────────

// v1 MediationType / primaryProvider / AdType (enum đã bỏ ở 4.x — giữ số verbatim 3.2.6 ở đây).
static const NSInteger MEDIATION_ADMOB = 1;
static const NSInteger MEDIATION_CUSTOM = 2;
static const NSInteger PRIMARY_ADMOB = 1;
static const NSInteger BF_INTERSTITIAL = 0;
static const NSInteger BF_MREC = 1;
static const NSInteger BF_BANNER = 2;
static const NSInteger BF_REWARDED = 3;
static const NSInteger BF_APPOPEN = 4;

static BOOL FGV1IsIos(NSString *platform) { return [platform isEqualToString:@"ios"]; }

static FGPlatformConfigV1 *FGV1PlatformOf(FGMainConfigV1 *v1, NSString *platform) {
    return FGV1IsIos(platform) ? v1.ios : v1.android;
}

static void FGV1SetUnit(FGSimpleUnit *u, NSString *platform, NSString *unitId) {
    if (FGV1IsIos(platform)) u.ios = unitId; else u.android = unitId;
}

static void FGV1SetString(FGPlatformString *u, NSString *platform, NSString *v) {
    if (FGV1IsIos(platform)) u.ios = v; else u.android = v;
}

static FGPositionEntry *FGV1Entry(NSString *platform, BOOL enabled, NSString *unitId, BOOL autoLoad) {
    FGPositionEntry *e = [[FGPositionEntry alloc] init];
    e.group = FGConfigV1Mapper.V1_GROUP;
    e.enabled = enabled;
    e.autoLoad = autoLoad;
    if (FGV1IsIos(platform)) e.ios = unitId; else e.android = unitId;
    return e;
}

static void FGV1ApplyFormat(FGFormatBehavior *target, FGPlatformAdUnitV1 *unit) {
    FGPlatformAdUnitV1 *u = unit ?: [[FGPlatformAdUnitV1 alloc] init];
    target.enabled = u.EnableAds;
    target.autoLoad = u.IsAutoLoad;
}

/// Rule backfill cùng format, hoặc nil. Rule bật mà KHÁC format → ghi tên slot vào `dropped`.
static FGBackfillRuleV1 *FGV1SameFormat(NSString *slot, FGBackfillRuleV1 *rule, NSInteger own,
                                        NSMutableArray<NSString *> *dropped) {
    if (rule == nil) return nil;
    if (rule.AdType != own) {
        if (rule.Enable) [dropped addObject:slot]; // rule tắt (hoặc slot vắng = default) thì không có gì để bỏ
        return nil;
    }
    return rule;
}

@implementation FGConfigV1Mapper

+ (NSString *)PLATFORM_ANDROID { return @"android"; }
+ (NSString *)PLATFORM_IOS { return @"ios"; }
+ (NSString *)V1_GROUP { return @"default"; }

+ (FGMainConfig *)ToMain:(FGMainConfigV1 *)v1 platform:(NSString *)platform {
    FGPlatformConfigV1 *pc = FGV1PlatformOf(v1, platform);
    FGMainConfig *c = [[FGMainConfig alloc] init];
    c.configVersion = FGConfigValidator.ExpectedVersion;
    c.testDevices = v1.listDevice;

    FGAppConfig *app = [[FGAppConfig alloc] init];
    app.baseApiDomain = pc.base_api_domain;
    app.appKey = pc.app_key;
    app.gameCode = pc.game_code;
    FGPlatformString *pkg = [[FGPlatformString alloc] init];
    pkg.android = v1.android.package_name;
    pkg.ios = v1.ios.package_name;
    app.packageName = pkg;
    c.app = app;

    FGPrivacyConfig *privacy = [[FGPrivacyConfig alloc] init];
    privacy.privacyPolicyUrl = pc.privacy_configs.privacy_policy_url;
    privacy.termsOfServiceUrl = pc.privacy_configs.terms_of_service_url;
    privacy.trackingUsageDescription = pc.privacy_configs.users_tracking_usage_description;
    c.privacy = privacy;

    FGAppsflyerConfig *af = [[FGAppsflyerConfig alloc] init];
    af.devKey = pc.appsflyer_configs.DevKey;
    // iosAppId là app id App Store → lấy ở khối ios của v1.
    af.iosAppId = v1.ios.appsflyer_configs.AppId;
    c.appsflyer = af;

    return c;
}

+ (FGAdsConfig *)ToAds:(FGMainConfigV1 *)v1
              platform:(NSString *)platform
    droppedCrossFormat:(NSMutableArray<NSString *> *)droppedCrossFormat {
    FGPlatformConfigV1 *pc = FGV1PlatformOf(v1, platform);
    FGAdsConfig *cfg = [[FGAdsConfig alloc] init];
    cfg.configVersion = FGConfigValidator.ExpectedVersion;
    cfg.enabled = YES;
    cfg.maxOnlyCountries = v1.maxOnlyCountries;
    if (pc == nil) return cfg;

    FGCustomAdsMediationConfigV1 *m = pc.main_ads_config;
    NSArray<NSString *> *names;
    if (pc.MediationType == MEDIATION_ADMOB) names = @[ @"admob" ];
    else if (pc.MediationType == MEDIATION_CUSTOM)
        names = (m != nil && m.primaryProvider == PRIMARY_ADMOB) ? @[ @"admob", @"max" ] : @[ @"max", @"admob" ];
    else names = @[ @"max" ]; // MEDIATION_MAX + số lạ (v1 FGAdsNetworkTypeFrom mặc định Max)
    if (FGV1IsIos(platform)) cfg.providers.ios = names; else cfg.providers.android = names;

    cfg.maxSdkKey = m.max_sdk_key ?: @"";
    FGPlatformString *appId = [[FGPlatformString alloc] init];
    FGV1SetString(appId, platform, m.google_admob_app_id);
    cfg.admobAppId = appId;

    FGAdsAdUnitConfigV1 *pu = m.primaryAdUnitConfig ?: [[FGAdsAdUnitConfigV1 alloc] init];
    FGFormatSet *f = cfg.formats;
    FGV1ApplyFormat(f.interstitial, pu.Interstitial);
    FGV1ApplyFormat(f.rewarded, pu.Rewarded);
    FGV1ApplyFormat(f.appOpen, pu.AppOpen);
    FGV1ApplyFormat(f.banner, pu.Banner);
    FGV1ApplyFormat(f.mrec, pu.MRec);

    FGMaxUnits *max = cfg.max;
    FGAdmobUnits *admob = cfg.admob;
    if (pc.MediationType == MEDIATION_ADMOB) {
        FGV1SetUnit(admob.rewarded, platform, pu.Rewarded.AdUnitID);
        FGV1SetUnit(admob.banner, platform, pu.Banner.AdUnitID);
        FGV1SetUnit(admob.mrec, platform, pu.MRec.AdUnitID);
        FGPlatformAdUnitV1 *iu = pu.Interstitial;
        FGPlatformAdUnitV1 *au = pu.AppOpen;
        admob.interstitial = @[ FGV1Entry(platform, iu ? iu.EnableAds : YES, iu.AdUnitID, iu ? iu.IsAutoLoad : YES) ];
        admob.appOpen = @[ FGV1Entry(platform, au ? au.EnableAds : YES, au.AdUnitID, au ? au.IsAutoLoad : YES) ];
        return cfg;
    }

    FGV1SetUnit(max.interstitial, platform, pu.Interstitial.AdUnitID);
    FGV1SetUnit(max.rewarded, platform, pu.Rewarded.AdUnitID);
    FGV1SetUnit(max.banner, platform, pu.Banner.AdUnitID);
    FGV1SetUnit(max.mrec, platform, pu.MRec.AdUnitID);
    FGV1SetUnit(max.appOpen, platform, pu.AppOpen.AdUnitID);

    if (pc.MediationType != MEDIATION_CUSTOM) return cfg;

    FGBackfillConfigV1 *bf = m.backfillConfig ?: [[FGBackfillConfigV1 alloc] init];
    FGBackfillRuleV1 *r;
    if ((r = FGV1SameFormat(@"Interstitial", bf.Interstitial, BF_INTERSTITIAL, droppedCrossFormat)))
        admob.interstitial = @[ FGV1Entry(platform, r.Enable, r.AdUnitID, r.IsAutoLoad) ];
    if ((r = FGV1SameFormat(@"AppOpen", bf.AppOpen, BF_APPOPEN, droppedCrossFormat)))
        admob.appOpen = @[ FGV1Entry(platform, r.Enable, r.AdUnitID, r.IsAutoLoad) ];
    // rewarded/banner/mrec v2 không có cờ enabled riêng cho AdMob: backfill tắt = không điền id.
    if ((r = FGV1SameFormat(@"Rewarded", bf.Rewarded, BF_REWARDED, droppedCrossFormat)) && r.Enable)
        FGV1SetUnit(admob.rewarded, platform, r.AdUnitID);
    if ((r = FGV1SameFormat(@"Banner", bf.Banner, BF_BANNER, droppedCrossFormat)) && r.Enable)
        FGV1SetUnit(admob.banner, platform, r.AdUnitID);
    if ((r = FGV1SameFormat(@"MRec", bf.MRec, BF_MREC, droppedCrossFormat)) && r.Enable)
        FGV1SetUnit(admob.mrec, platform, r.AdUnitID);
    return cfg;
}

@end
