//
//  FGAdsConfigController.mm — mirror KA/config/FGAdsConfigController.kt (U:Config/FGAdsConfigController.cs).
//
#import "FGAdsConfigController.h"
#import "FGConfigController.h"
#import "FGConfigJson.h"
#import "FGTestAdUnits.h"
#import "../util/FGBuildFlags.h"

static NSString *const kFGConfigTag = @"FGConfig";

// Kotlin @Volatile + @Synchronized → static + @synchronized(class).
static FGAdsRuntimeConfig *sCached = nil;
static BOOL sLoaded = NO;
static FGConfigValidationResult *sValidation = nil;
static BOOL sIsDerivedFromV1 = NO;

@implementation FGAdsConfigLoadResult

- (instancetype)initWithConfig:(FGAdsRuntimeConfig *)config
                    validation:(FGConfigValidationResult *)validation
                 derivedFromV1:(BOOL)derivedFromV1 {
    if ((self = [super init])) {
        _config = config;
        _validation = validation;
        _derivedFromV1 = derivedFromV1;
    }
    return self;
}

@end

@implementation FGAdsConfigController

+ (NSString *)FileName { return @"fg_ads_config"; }

+ (FGConfigValidationResult *)Validation {
    @synchronized (self) { return sValidation; }
}

+ (BOOL)HasBlockingIssue { return self.Validation.HasBlocking; }

+ (BOOL)IsDerivedFromV1 {
    @synchronized (self) { return sIsDerivedFromV1; }
}

+ (void)InvalidateCache {
    @synchronized (self) {
        sCached = nil;
        sLoaded = NO;
        sValidation = nil;
        sIsDerivedFromV1 = NO;
    }
}

+ (FGAdsRuntimeConfig *)Config {
    @synchronized (self) {
        if (sLoaded) return sCached;
        sLoaded = YES;

        NSString *json = [self readJson];

        FGMainConfigV1 *mainV1 = nil;
        if (json.length == 0) {
            (void)FGConfigController.MainConfig; // nạp main (nếu chưa) để biết nó có phải v1 không (QD2)
            mainV1 = FGConfigController.MainConfigV1;
        }

        FGAdsConfigLoadResult *r = [self Load:json mainV1:mainV1];
        sValidation = r.validation;
        sIsDerivedFromV1 = r.derivedFromV1;
        sCached = r.config;
        return sCached;
    }
}

+ (FGAdsConfig *)Raw { return self.Config.Raw; }

+ (BOOL)Exists {
    return [[NSBundle mainBundle] pathForResource:self.FileName ofType:@"json"] != nil;
}

+ (FGAdsConfigLoadResult *)Load:(NSString *)json mainV1:(FGMainConfigV1 *)mainV1 {
    return [self Load:json mainV1:mainV1 platform:FGConfigController.PLATFORM testAds:FGTestAdUnits.Enabled];
}

+ (FGAdsConfigLoadResult *)Load:(NSString *)json
                         mainV1:(FGMainConfigV1 *)mainV1
                       platform:(NSString *)platform
                        testAds:(BOOL)testAds {
    if (json.length == 0) {
        if (mainV1 == nil) return [[FGAdsConfigLoadResult alloc] initWithConfig:nil validation:nil derivedFromV1:NO];

        NSMutableArray<NSString *> *dropped = [NSMutableArray array];
        FGAdsConfig *raw = [FGConfigV1Mapper ToAds:mainV1 platform:platform droppedCrossFormat:dropped];
        if (!FGBuildFlags.DISABLE_SDK_DEBUGGER) {
            NSLog(@"[%@] [FGSDK][Config] Thiếu %@.json và fg_main_config.json là v1 — dựng config ads từ "
                  "main_ads_config (v1) để chạy tiếp. SDK 4.1.0 đọc ads từ %@.json (configVersion=2); "
                  "hãy thêm file này.", kFGConfigTag, self.FileName, self.FileName);
            if (dropped.count > 0)
                NSLog(@"[%@] [FGSDK][Config] backfillConfig khác format (AdType ≠ slot) không còn biểu diễn được ở v2 — "
                      "bỏ backfill các slot: %@", kFGConfigTag, [dropped componentsJoinedByString:@","]);
        }
        FGConfigValidationResult *validation = [FGConfigValidator ValidateAds:raw];
        [self logValidation:validation];
        return [[FGAdsConfigLoadResult alloc] initWithConfig:[[FGAdsRuntimeConfig alloc] initWithRaw:raw testAds:testAds]
                                                  validation:validation
                                               derivedFromV1:YES];
    }

    FGAdsConfig *raw = nil;
    NSString *err = nil;
    NSDictionary *root = FGJsonRootObject(json, &err);
    if (root != nil) {
        FGJsonContext *ctx = [[FGJsonContext alloc] init];
        raw = [FGAdsConfig fromDict:root ctx:ctx];
        if (ctx.error != nil) {
            raw = nil; // ≙ Gson ném JsonSyntaxException → không có config
            err = ctx.error;
        }
    }
    // JsonUtility ném khi JSON sai cú pháp (dấu phẩy thừa là ca hay gặp nhất).
    if (raw == nil && !FGBuildFlags.DISABLE_SDK_DEBUGGER)
        NSLog(@"[%@] [FGSDK][Config] %@.json không parse được: %@", kFGConfigTag, self.FileName, err);

    FGConfigValidationResult *validation = [FGConfigValidator ValidateAds:raw];
    [self logValidation:validation];

    FGAdsRuntimeConfig *config = raw != nil ? [[FGAdsRuntimeConfig alloc] initWithRaw:raw testAds:testAds] : nil;
    return [[FGAdsConfigLoadResult alloc] initWithConfig:config validation:validation derivedFromV1:NO];
}

// ── private ──

+ (NSString *)readJson {
    NSString *path = [[NSBundle mainBundle] pathForResource:self.FileName ofType:@"json"];
    if (path == nil) return nil;
    return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

+ (void)logValidation:(FGConfigValidationResult *)v {
    if (FGBuildFlags.DISABLE_SDK_DEBUGGER) return;
    if (v == nil || v.Issues.count == 0) return;

    NSString *text = [NSString stringWithFormat:@"[FGSDK][Config] %@.json:\n%@", self.FileName, [v Format]];
    if (v.HasBlocking) NSLog(@"[%@] %@\n→ Ads sẽ KHÔNG init cho tới khi sửa xong các dòng [Blocking].", kFGConfigTag, text);
    else NSLog(@"[%@] %@", kFGConfigTag, text);
}

@end
