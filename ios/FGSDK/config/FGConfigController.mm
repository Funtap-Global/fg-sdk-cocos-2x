//
//  FGConfigController.mm — mirror KA/config/FGConfigController.kt (U:Config/FGConfigController.cs).
//  Android assets → iOS [NSBundle mainBundle] resource (pod resources chép config vào app bundle).
//
#import "FGConfigController.h"
#import "FGConfigJson.h"
#import "../util/FGBuildFlags.h"

static NSString *const kFGConfigTag = @"FGConfig";

// Kotlin @Volatile + @Synchronized → static + @synchronized(class).
static FGMainConfig *sCached = nil;
static BOOL sLoaded = NO;
static FGConfigValidationResult *sValidation = nil;
static FGMainConfigV1 *sMainConfigV1 = nil;

@implementation FGConfigParsed

- (instancetype)initWithConfig:(FGMainConfig *)config v1:(FGMainConfigV1 *)v1 rawVersion:(NSInteger)rawVersion {
    if ((self = [super init])) {
        _config = config;
        _v1 = v1;
        _rawVersion = rawVersion;
    }
    return self;
}

@end

@implementation FGConfigController

+ (NSString *)FileName { return @"fg_main_config"; }
+ (NSString *)PLATFORM { return FGConfigV1Mapper.PLATFORM_IOS; }

+ (FGConfigValidationResult *)Validation {
    @synchronized (self) { return sValidation; }
}

+ (BOOL)HasBlockingIssue { return self.Validation.HasBlocking; }

+ (FGMainConfigV1 *)MainConfigV1 {
    @synchronized (self) { return sMainConfigV1; }
}

+ (BOOL)IsV1 { return self.MainConfigV1 != nil; }

+ (void)InvalidateCache {
    @synchronized (self) {
        sCached = nil;
        sLoaded = NO;
        sValidation = nil;
        sMainConfigV1 = nil;
    }
}

+ (FGMainConfig *)MainConfig {
    @synchronized (self) {
        if (sLoaded) return sCached;
        // Khác Android: mainBundle luôn có → chốt cache ngay (Android chờ appContext).
        sLoaded = YES;

        NSString *json = [self readJson];
        if (json.length == 0) return nil;

        FGConfigParsed *parsed = [self Parse:json];
        if (parsed == nil) return nil; // lỗi chi tiết đã log trong Parse

        sMainConfigV1 = parsed.v1;
        if (parsed.v1 != nil && !FGBuildFlags.DISABLE_SDK_DEBUGGER)
            NSLog(@"[%@] [FGSDK][Config] %@.json là schema v1 (configVersion=%ld, có khối android/ios) — "
                  "SDK 4.1.0 chuẩn là v2 (configVersion=2, camelCase). Đã tự map v1 → v2 để chạy tiếp; "
                  "hãy nâng config lên v2 (web tool: bundle configVersion 4) vì đường v1 sẽ bị bỏ.",
                  kFGConfigTag, self.FileName, (long)parsed.rawVersion);

        sValidation = [FGConfigValidator ValidateMain:parsed.config];
        [self logValidation:sValidation];

        sCached = parsed.config;
        return sCached;
    }
}

+ (BOOL)Exists {
    return [[NSBundle mainBundle] pathForResource:self.FileName ofType:@"json"] != nil;
}

+ (FGConfigParsed *)Parse:(NSString *)json {
    return [self Parse:json platform:self.PLATFORM];
}

+ (FGConfigParsed *)Parse:(NSString *)json platform:(NSString *)platform {
    NSString *err = nil;
    NSDictionary *root = FGJsonRootObject(json, &err);
    if (root == nil) {
        // JsonUtility/Gson ném khi JSON sai cú pháp — dấu phẩy thừa là ca hay gặp nhất.
        [self logParseError:err];
        return nil;
    }

    FGJsonContext *ctx = [[FGJsonContext alloc] init];
    FGMainConfig *v2 = [FGMainConfig fromDict:root ctx:ctx];
    if (ctx.error != nil) {
        [self logParseError:ctx.error];
        return nil;
    }

    if (v2.configVersion == FGConfigValidator.ExpectedVersion || ![self looksLikeV1:root])
        return [[FGConfigParsed alloc] initWithConfig:v2 v1:nil rawVersion:v2.configVersion];

    FGJsonContext *ctx1 = [[FGJsonContext alloc] init];
    FGMainConfigV1 *v1 = [FGMainConfigV1 fromDict:root ctx:ctx1];
    if (ctx1.error != nil) {
        [self logParseError:ctx1.error];
        return nil;
    }
    return [[FGConfigParsed alloc] initWithConfig:[FGConfigV1Mapper ToMain:v1 platform:platform]
                                               v1:v1
                                       rawVersion:v2.configVersion];
}

// ── private ──

+ (BOOL)looksLikeV1:(NSDictionary *)root {
    return [root[@"android"] isKindOfClass:[NSDictionary class]] || [root[@"ios"] isKindOfClass:[NSDictionary class]];
}

+ (NSString *)readJson {
    NSString *path = [[NSBundle mainBundle] pathForResource:self.FileName ofType:@"json"];
    if (path == nil) return nil; // ≙ FileNotFoundException → im lặng (FGSDKIOS log "MainConfig null")
    NSError *err = nil;
    NSString *json = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&err];
    if (json == nil) NSLog(@"[%@] đọc %@.json lỗi: %@", kFGConfigTag, self.FileName, err);
    return json;
}

+ (void)logParseError:(NSString *)message {
    if (FGBuildFlags.DISABLE_SDK_DEBUGGER) return;
    NSLog(@"[%@] [FGSDK][Config] %@.json không parse được: %@", kFGConfigTag, self.FileName, message);
}

+ (void)logValidation:(FGConfigValidationResult *)v {
    if (FGBuildFlags.DISABLE_SDK_DEBUGGER) return;
    if (v == nil || v.Issues.count == 0) return;

    // NSLog không có mức log — Blocking/Warning đã nằm trong từng dòng "[Level]".
    NSLog(@"[%@] [FGSDK][Config] %@.json:\n%@", kFGConfigTag, self.FileName, [v Format]);
}

@end
