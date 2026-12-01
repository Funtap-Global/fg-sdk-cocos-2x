//
//  FGMainConfig.mm — mirror KA/config/FGMainConfig.kt (U:Config/FGMainConfig.cs).
//
#import "FGMainConfig.h"
#import "FGConfigJson.h"

@implementation FGMainConfig

- (instancetype)init {
    if ((self = [super init])) {
        _configVersion = 0;
        _app = [[FGAppConfig alloc] init];
        _privacy = [[FGPrivacyConfig alloc] init];
        _appsflyer = [[FGAppsflyerConfig alloc] init];
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGMainConfig *c = [[self alloc] init];
    c.configVersion = FGJsonInt(d, @"configVersion", c.configVersion, ctx);
    c.testDevices = FGJsonStringArray(d, @"testDevices", c.testDevices, ctx);
    c.app = FGJsonChild(d, @"app", c.app, ctx, ^id(NSDictionary *o) {
        return [FGAppConfig fromDict:o ctx:ctx];
    });
    c.privacy = FGJsonChild(d, @"privacy", c.privacy, ctx, ^id(NSDictionary *o) {
        return [FGPrivacyConfig fromDict:o ctx:ctx];
    });
    c.appsflyer = FGJsonChild(d, @"appsflyer", c.appsflyer, ctx, ^id(NSDictionary *o) {
        return [FGAppsflyerConfig fromDict:o ctx:ctx];
    });
    return c;
}

@end

@implementation FGAppConfig

- (instancetype)init {
    if ((self = [super init])) {
        _packageName = [[FGPlatformString alloc] init];
    }
    return self;
}

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGAppConfig *c = [[self alloc] init];
    c.baseApiDomain = FGJsonString(d, @"baseApiDomain", c.baseApiDomain, ctx);
    c.appKey = FGJsonString(d, @"appKey", c.appKey, ctx);
    c.gameCode = FGJsonString(d, @"gameCode", c.gameCode, ctx);
    c.packageName = FGJsonChild(d, @"packageName", c.packageName, ctx, ^id(NSDictionary *o) {
        return [FGPlatformString fromDict:o ctx:ctx];
    });
    return c;
}

@end

@implementation FGPrivacyConfig

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGPrivacyConfig *c = [[self alloc] init];
    c.privacyPolicyUrl = FGJsonString(d, @"privacyPolicyUrl", c.privacyPolicyUrl, ctx);
    c.termsOfServiceUrl = FGJsonString(d, @"termsOfServiceUrl", c.termsOfServiceUrl, ctx);
    c.trackingUsageDescription = FGJsonString(d, @"trackingUsageDescription", c.trackingUsageDescription, ctx);
    return c;
}

@end

@implementation FGAppsflyerConfig

+ (instancetype)fromDict:(NSDictionary *)d ctx:(FGJsonContext *)ctx {
    FGAppsflyerConfig *c = [[self alloc] init];
    c.devKey = FGJsonString(d, @"devKey", c.devKey, ctx);
    c.iosAppId = FGJsonString(d, @"iosAppId", c.iosAppId, ctx);
    return c;
}

@end
