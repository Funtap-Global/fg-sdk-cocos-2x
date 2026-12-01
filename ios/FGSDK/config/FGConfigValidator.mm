//
//  FGConfigValidator.mm — mirror KA/config/FGConfigValidator.kt (U:Config/FGConfigValidator.cs).
//  Define symbol Unity ⇔ macro iOS (util/FGSDKDefines.h): ADMOB_SDK_ENABLE ⇔ FGSDK_HAS_ADMOB, APPLOVIN_MAX_ENABLE ⇔
//  FGSDK_HAS_MAX (subspec AdMob / MAX của pod FGSDK, Phase 21), APPSFLYER_SDK_ENABLE cùng tên. Câu cảnh báo giữ verbatim
//  tên define Unity. Không còn FACEBOOK_SDK_ENABLE: Facebook đã gỡ khỏi SDK (2026-10-08).
//  Cố tình KHÔNG có bảng layout native (U:Config/FGConfigValidator.cs:77-98): layout do remote config đưa xuống.
//
#import "FGConfigValidator.h"
#import "FGConfigJson.h"
#import "../util/FGSDKDefines.h"

// ── Issue / Result ───────────────────────────────────────────────────────────

@implementation FGConfigIssue

- (instancetype)initWithLevel:(FGConfigIssueLevel)level path:(NSString *)path message:(NSString *)message {
    if ((self = [super init])) {
        _Level = level;
        _Path = [path copy];
        _Message = [message copy];
    }
    return self;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"[%@] %@: %@", FGConfigIssueLevelName(_Level), _Path, _Message];
}

@end

@interface FGConfigValidationResult ()
- (void)Block:(NSString *)path message:(NSString *)message;
- (void)Warn:(NSString *)path message:(NSString *)message;
@end

@implementation FGConfigValidationResult {
    NSMutableArray<FGConfigIssue *> *_issues;
}

- (instancetype)init {
    if ((self = [super init])) {
        _issues = [NSMutableArray array];
    }
    return self;
}

- (NSArray<FGConfigIssue *> *)Issues { return [_issues copy]; }

- (BOOL)HasBlocking {
    for (FGConfigIssue *i in _issues)
        if (i.Level == FGConfigIssueLevelBlocking) return YES;
    return NO;
}

- (NSInteger)WarningCount {
    NSInteger n = 0;
    for (FGConfigIssue *i in _issues)
        if (i.Level == FGConfigIssueLevelWarning) n++;
    return n;
}

- (void)add:(FGConfigIssueLevel)level path:(NSString *)path message:(NSString *)message {
    [_issues addObject:[[FGConfigIssue alloc] initWithLevel:level path:path message:message]];
}

- (void)Block:(NSString *)path message:(NSString *)message { [self add:FGConfigIssueLevelBlocking path:path message:message]; }
- (void)Warn:(NSString *)path message:(NSString *)message { [self add:FGConfigIssueLevelWarning path:path message:message]; }

- (NSString *)Format {
    if (_issues.count == 0) return @"Config hợp lệ.";
    NSMutableString *sb = [NSMutableString string];
    for (FGConfigIssue *i in _issues) [sb appendFormat:@"  %@\n", i.description];
    return sb;
}

@end

// ── Helper (C# private static) ───────────────────────────────────────────────

/// C# string.IsNullOrWhiteSpace — nhắc lại tên cho khớp code nguồn.
static inline BOOL Blank(NSString *s) { return FGIsBlank(s); }

/// `{value}` trong message C# với string có thể null → "".
static inline NSString *OrEmpty(NSString *s) { return s ?: @""; }

static NSString *Show(NSString *value) { return Blank(value) ? @"(rỗng)" : value; }

static NSString *PlatformValue(FGPlatformString *v, NSString *platform) {
    if (v == nil) return nil;
    return [platform isEqualToString:@"ios"] ? v.ios : v.android;
}

static BOOL IsFormatEnabled(FGAdsConfig *cfg, FGAdFormat format) {
    if (!cfg.enabled) return NO;
    FGFormatSet *f = cfg.formats;
    if (f == nil) return NO;
    switch (format) {
        case FGAdFormatInterstitial: return f.interstitial.enabled;
        case FGAdFormatRewarded:     return f.rewarded.enabled;
        case FGAdFormatBanner:       return f.banner.enabled;
        case FGAdFormatMRec:         return f.mrec.enabled;
        case FGAdFormatAppOpen:      return f.appOpen.enabled;
        default:                     return f.native.enabled;
    }
}

static FGFormatBehavior *BehaviorOf(FGAdsConfig *cfg, FGAdFormat format) {
    FGFormatSet *f = cfg.formats;
    if (f == nil) return nil;
    switch (format) {
        case FGAdFormatInterstitial: return f.interstitial;
        case FGAdFormatRewarded:     return f.rewarded;
        case FGAdFormatBanner:       return f.banner;
        case FGAdFormatMRec:         return f.mrec;
        case FGAdFormatAppOpen:      return f.appOpen;
        default:                     return f.native;
    }
}

static FGFullscreenFormat *FullscreenOf(FGAdsConfig *cfg, FGAdFormat format) {
    FGFormatSet *f = cfg.formats;
    if (f == nil) return nil;
    switch (format) {
        case FGAdFormatInterstitial: return f.interstitial;
        case FGAdFormatRewarded:     return f.rewarded;
        case FGAdFormatAppOpen:      return f.appOpen;
        default:                     return nil;
    }
}

static BOOL Contains(NSArray *names, FGAdProvider provider) {
    if (names == nil) return NO;
    for (id n in names)
        if ([FGAdsRuntimeConfig ParseProvider:FGJsonItem(n)] == provider) return YES;
    return NO;
}

static BOOL IsProviderUsed(FGAdsConfig *cfg, FGAdProvider provider) {
    FGProviderList *p = cfg.providers;
    if (p == nil) return NO;
    return Contains(p.android, provider) || Contains(p.ios, provider);
}

// float trong message C# (`{e.heightFraction}`) — "G" 7 chữ số: 1.5 → "1.5", 2 → "2".
static NSString *FloatText(float v) { return [NSString stringWithFormat:@"%.7g", (double)v]; }

@implementation FGConfigValidator

+ (NSInteger)ExpectedVersion { return 2; }

// ──────────────────────────────────────────────────────────────────

+ (FGConfigValidationResult *)ValidateAds:(FGAdsConfig *)cfg {
    FGConfigValidationResult *r = [[FGConfigValidationResult alloc] init];

    if (cfg == nil) {
        [r Block:@"fg_ads_config.json" message:@"Không đọc được file (thiếu, hoặc JSON sai cú pháp)."];
        return r;
    }

    if (cfg.configVersion != self.ExpectedVersion) {
        [r Block:@"configVersion"
         message:[NSString stringWithFormat:@"Cần %ld, đang là %ld. "
                  "Thiếu field này nghĩa là file v1 — dùng menu FGSDK/Config/Migrate v1 → v2.",
                  (long)self.ExpectedVersion, (long)cfg.configVersion]];
        return r; // Sai version thì kiểm tiếp là kiểm nhầm schema.
    }

    [self validateProviders:cfg r:r];
    [self validateBehavior:cfg r:r];
    [self validateMax:cfg r:r];
    [self validateAdmob:cfg r:r];
    [self validateNative:cfg r:r];

    return r;
}

+ (void)validateProviders:(FGAdsConfig *)cfg r:(FGConfigValidationResult *)r {
    // Quirk Unity 4.1.0 (giữ 100%, ⚠️Q8): xét CẢ 2 list — lỗi riêng Android cũng chặn ads iOS.
    [self checkPlatformProviders:cfg r:r platform:@"android" names:cfg.providers.android];
    [self checkPlatformProviders:cfg r:r platform:@"ios" names:cfg.providers.ios];
}

+ (void)checkPlatformProviders:(FGAdsConfig *)cfg
                             r:(FGConfigValidationResult *)r
                      platform:(NSString *)platform
                         names:(NSArray *)names {
    NSString *path = [@"providers." stringByAppendingString:platform];

    if (names == nil || names.count == 0) {
        [r Warn:path message:@"Rỗng — nền tảng này sẽ không có ads."];
        return;
    }

    NSMutableSet<NSNumber *> *seen = [NSMutableSet set];
    for (id item in names) {
        NSString *name = FGJsonItem(item);
        FGAdProvider p = [FGAdsRuntimeConfig ParseProvider:name];

        if (p == FGAdProviderUnknown) {
            // Quirk Unity 4.1.0 (giữ 100%, ⚠️Q9): một tên gõ sai là Block → tắt cả MAX.
            [r Block:path message:[NSString stringWithFormat:@"'%@' không phải provider hợp lệ (max | admob | native).", OrEmpty(name)]];
            continue;
        }

        if ([seen containsObject:@(p)]) [r Warn:path message:[NSString stringWithFormat:@"'%@' khai 2 lần — lần sau bị bỏ qua.", name]];
        else [seen addObject:@(p)];

        if (p == FGAdProviderNative && [platform isEqualToString:@"ios"])
            [r Block:path message:@"native chỉ có AAR Android — khai ở iOS là lỗi cấu hình."];

        // LỆCH CÓ CHỦ Ý (QD21.2): Unity bật define theo CẢ 2 list nên kiểm cả 2; port chọn pod iOS chỉ theo providers.ios
        // ⇒ list Android thiếu thư viện iOS là cấu hình hợp lệ, không cảnh báo nhầm trên máy iOS.
        if ([platform isEqualToString:@"ios"]) [self checkProviderSdkPresent:r path:path provider:p name:name];

        if (p == FGAdProviderMax && Blank(cfg.maxSdkKey))
            [r Block:@"maxSdkKey" message:@"providers có 'max' nhưng thiếu SDK key."];

        if ((p == FGAdProviderAdMob || p == FGAdProviderNative) && Blank(PlatformValue(cfg.admobAppId, platform)))
            [r Block:[@"admobAppId." stringByAppendingString:platform]
             message:[NSString stringWithFormat:@"providers có '%@' nhưng thiếu AdMob app id.", name]];
    }

    NSArray *countries = cfg.maxOnlyCountries;
    if (countries != nil && countries.count > 0 && ![seen containsObject:@(FGAdProviderMax)]) {
        NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:countries.count];
        for (id c in countries) [parts addObject:OrEmpty(FGJsonItem(c))];
        [r Warn:path message:[NSString stringWithFormat:@"Có maxOnlyCountries (%@) nhưng danh sách provider "
                              "không có 'max' — ở các nước đó sẽ không còn provider nào.",
                              [parts componentsJoinedByString:@","]]];
    }
}

/// Provider có trong list nhưng SDK chưa cài (app build không kèm subspec đó): chỉ Warn — FGAdsController bỏ provider.
+ (void)checkProviderSdkPresent:(FGConfigValidationResult *)r
                           path:(NSString *)path
                       provider:(FGAdProvider)provider
                           name:(NSString *)name {
    switch (provider) {
        case FGAdProviderMax:
#if !FGSDK_HAS_MAX
            [r Warn:path message:[NSString stringWithFormat:@"'%@' có trong danh sách nhưng APPLOVIN_MAX_ENABLE đang tắt (chưa cài AppLovin MAX). "
                                  "Provider này sẽ init fail và bị bỏ qua. Lưu ý maxOnlyCountries cần MAX để biết "
                                  "country — thiếu MAX là nó không còn tác dụng.", name]];
#endif
            break;
        case FGAdProviderAdMob:
#if !FGSDK_HAS_ADMOB
            [r Warn:path message:[NSString stringWithFormat:@"'%@' có trong danh sách nhưng ADMOB_SDK_ENABLE đang tắt. "
                                  "Provider này sẽ init fail và bị bỏ qua.", name]];
#endif
            break;
        case FGAdProviderNative:
#if !FGSDK_HAS_ADMOB
            [r Warn:path message:[NSString stringWithFormat:@"'%@' cần plugin GoogleMobileAds nhưng ADMOB_SDK_ENABLE đang tắt.", name]];
#endif
            break;
        default:
            break;
    }
}

+ (void)validateBehavior:(FGAdsConfig *)cfg r:(FGConfigValidationResult *)r {
    FGAdsBehavior *b = cfg.behavior;
    if (b == nil) return;

    if (b.retryBaseSeconds <= 0)
        [r Warn:@"behavior.retryBaseSeconds"
         message:[NSString stringWithFormat:@"%ld <= 0 — retry sẽ quay vòng liên tục.", (long)b.retryBaseSeconds]];

    if (b.retryMaxSeconds < b.retryBaseSeconds)
        [r Warn:@"behavior.retryMaxSeconds"
         message:[NSString stringWithFormat:@"%ld nhỏ hơn retryBaseSeconds (%ld) — backoff bị kẹp ngay từ lần đầu.",
                  (long)b.retryMaxSeconds, (long)b.retryBaseSeconds]];

    if (b.retryMaxAttempts <= 0)
        [r Warn:@"behavior.retryMaxAttempts"
         message:[NSString stringWithFormat:@"%ld <= 0 — load fail một lần là thôi hẳn.", (long)b.retryMaxAttempts]];
}

+ (void)validateMax:(FGAdsConfig *)cfg r:(FGConfigValidationResult *)r {
    FGMaxUnits *max = cfg.max;
    if (max == nil) return;

    // Format có khai tầng thì unit phẳng bị bỏ qua có chủ đích — không cảnh báo "thiếu ad unit" ở đó.
    [self checkMaxFormat:r cfg:cfg format:FGAdFormatInterstitial path:@"max.interstitial" flat:max.interstitial floors:max.interstitialFloors];
    [self checkMaxFormat:r cfg:cfg format:FGAdFormatRewarded path:@"max.rewarded" flat:max.rewarded floors:max.rewardedFloors];

    [self checkEnabledFormatHasUnit:r cfg:cfg format:FGAdFormatBanner path:@"max.banner" unit:max.banner];
    [self checkEnabledFormatHasUnit:r cfg:cfg format:FGAdFormatMRec path:@"max.mrec" unit:max.mrec];
    [self checkEnabledFormatHasUnit:r cfg:cfg format:FGAdFormatAppOpen path:@"max.appOpen" unit:max.appOpen];
}

+ (void)checkMaxFormat:(FGConfigValidationResult *)r
                   cfg:(FGAdsConfig *)cfg
                format:(FGAdFormat)format
                  path:(NSString *)path
                  flat:(FGSimpleUnit *)flat
                floors:(NSArray *)floors {
    if (floors == nil || floors.count == 0) {
        [self checkEnabledFormatHasUnit:r cfg:cfg format:format path:path unit:flat];
        return;
    }
    [self validateMaxFloors:r cfg:cfg format:format path:[path stringByAppendingString:@"Floors"] floors:floors];
}

/// Trùng tên tầng là Blocking: tracking `floor` gộp hai tầng làm một.
+ (void)validateMaxFloors:(FGConfigValidationResult *)r
                      cfg:(FGAdsConfig *)cfg
                   format:(FGAdFormat)format
                     path:(NSString *)path
                   floors:(NSArray *)floors {
    if (!IsProviderUsed(cfg, FGAdProviderMax)) return;

    NSMutableSet<NSString *> *seen = [NSMutableSet set]; // lưu dạng lowercase ⇔ OrdinalIgnoreCase
    NSInteger usable = 0;

    for (NSUInteger i = 0; i < floors.count; i++) {
        FGMaxFloorUnit *f = FGJsonItem(floors[i]);
        NSString *at = [NSString stringWithFormat:@"%@[%lu]", path, (unsigned long)i];

        if (f == nil) {
            [r Warn:at message:@"entry rỗng — bỏ qua."];
            continue;
        }

        NSString *name = FGTrim(f.floor ?: @"");
        NSString *atFloor = [at stringByAppendingString:@".floor"];

        if (name.length == 0)
            [r Warn:atFloor message:[NSString stringWithFormat:@"thiếu tên tầng — tracking sẽ ghi \"%@\", lẫn với format không chia tầng.", FGMaxFloors.All]];
        else if ([name caseInsensitiveCompare:FGMaxFloors.All] == NSOrderedSame && floors.count > 1)
            [r Warn:atFloor message:[NSString stringWithFormat:@"tên \"%@\" dành riêng cho format KHÔNG chia tầng — đặt tên khác (high/medium/low).", FGMaxFloors.All]];
        else if ([seen containsObject:name.lowercaseString])
            [r Block:atFloor message:[NSString stringWithFormat:@"trùng tên tầng '%@' — báo cáo theo tầng sẽ gộp nhầm hai tầng làm một.", name]];
        else
            [seen addObject:name.lowercaseString];

        BOOL hasId = !Blank(f.android) || !Blank(f.ios);
        if (!hasId) [r Warn:at message:@"không có ad unit ở cả hai nền tảng — tầng này bị loại khỏi waterfall."];
        else usable++;
    }

    if (!IsFormatEnabled(cfg, format)) return;

    if (usable == 0) [r Warn:path message:@"khai tầng nhưng không tầng nào có ad unit — format coi như tắt."];
}

+ (void)checkEnabledFormatHasUnit:(FGConfigValidationResult *)r
                              cfg:(FGAdsConfig *)cfg
                           format:(FGAdFormat)format
                             path:(NSString *)path
                             unit:(FGSimpleUnit *)unit {
    if (!IsProviderUsed(cfg, FGAdProviderMax)) return;
    if (!IsFormatEnabled(cfg, format)) return;

    if (unit == nil || (Blank(unit.android) && Blank(unit.ios)))
        [r Warn:path message:@"format đang bật nhưng không có ad unit nào — coi như tắt."];
}

+ (void)validateAdmob:(FGAdsConfig *)cfg r:(FGConfigValidationResult *)r {
    FGAdmobUnits *admob = cfg.admob;
    if (admob == nil) return;

    [self checkSimpleUnit:r cfg:cfg format:FGAdFormatRewarded path:@"admob.rewarded" unit:admob.rewarded];
    [self checkSimpleUnit:r cfg:cfg format:FGAdFormatBanner path:@"admob.banner" unit:admob.banner];
    [self checkSimpleUnit:r cfg:cfg format:FGAdFormatMRec path:@"admob.mrec" unit:admob.mrec];

    [self checkPositionGroup:r cfg:cfg format:FGAdFormatInterstitial path:@"admob.interstitial" entries:admob.interstitial];
    [self checkPositionGroup:r cfg:cfg format:FGAdFormatAppOpen path:@"admob.appOpen" entries:admob.appOpen];
}

+ (void)checkSimpleUnit:(FGConfigValidationResult *)r
                    cfg:(FGAdsConfig *)cfg
                 format:(FGAdFormat)format
                   path:(NSString *)path
                   unit:(FGSimpleUnit *)unit {
    if (!IsProviderUsed(cfg, FGAdProviderAdMob) || !IsFormatEnabled(cfg, format)) return;

    if (unit == nil || (Blank(unit.android) && Blank(unit.ios)))
        [r Warn:path message:@"format đang bật cho AdMob nhưng không có ad unit — AdMob bỏ qua format này."];
}

+ (void)checkPositionGroup:(FGConfigValidationResult *)r
                       cfg:(FGAdsConfig *)cfg
                    format:(FGAdFormat)format
                      path:(NSString *)path
                   entries:(NSArray *)entries {
    BOOL used = IsProviderUsed(cfg, FGAdProviderAdMob) && IsFormatEnabled(cfg, format);

    if (entries == nil || entries.count == 0) {
        if (used) [r Warn:path message:@"format đang bật cho AdMob nhưng không có entry nào."];
        return;
    }

    NSMutableDictionary<NSString *, NSNumber *> *owner = [NSMutableDictionary dictionary];
    BOOL anyEnabled = NO;

    for (NSUInteger i = 0; i < entries.count; i++) {
        FGPositionEntry *e = FGJsonItem(entries[i]);
        NSString *at = [NSString stringWithFormat:@"%@[%lu]", path, (unsigned long)i];
        if (e == nil) {
            [r Warn:at message:@"entry null."];
            continue;
        }

        NSString *name = e.group;
        if (Blank(name)) {
            [r Warn:at message:@"thiếu 'group' — game không gọi tới entry này được (trừ khi nó là entry đầu)."];
        } else {
            NSNumber *first = owner[name];
            if (first != nil)
                [r Block:[at stringByAppendingString:@".group"]
                 message:[NSString stringWithFormat:@"'%@' đã khai ở entry [%ld] — tên group phải duy nhất.", name, (long)first.integerValue]];
            else
                owner[name] = @(i);
        }

        if (e.enabled) {
            anyEnabled = YES;
            if (Blank(e.android) && Blank(e.ios))
                [r Warn:at message:[NSString stringWithFormat:@"enabled=true nhưng id rỗng (group: %@) — coi như tắt group này.", Show(name)]];
        }
    }

    if (used && !anyEnabled)
        [r Warn:path message:@"format đang bật cho AdMob nhưng MỌI group đều enabled=false — "
                              "AdMob sẽ không phục vụ format này."];

    [self checkAutoReloadConflicts:r cfg:cfg format:format path:path entries:entries];
}

+ (void)checkAutoReloadConflicts:(FGConfigValidationResult *)r
                             cfg:(FGAdsConfig *)cfg
                          format:(FGAdFormat)format
                            path:(NSString *)path
                         entries:(NSArray *)entries {
    // 1. Cờ format tắt → mọi cờ entry vô nghĩa (SDK dùng AND).
    FGFormatBehavior *behavior = BehaviorOf(cfg, format);
    FGFullscreenFormat *fullscreen = FullscreenOf(cfg, format);
    if (fullscreen != nil && !fullscreen.autoReloadAfterClose) {
        for (id item in entries) {
            FGPositionEntry *e = FGJsonItem(item);
            if (e != nil && e.enabled && e.autoReloadAfterClose) {
                [r Warn:path message:[NSString stringWithFormat:@"formats.%@ có autoReloadAfterClose=false — cờ này tắt tự "
                                      "nạp lại cho CẢ format, nên cờ autoReloadAfterClose của từng group "
                                      "bị bỏ qua.", FGAdFormatName(format)]];
                break;
            }
        }
    }

    if (behavior != nil && !behavior.autoLoad) {
        for (id item in entries) {
            FGPositionEntry *e = FGJsonItem(item);
            if (e != nil && e.enabled && e.autoLoad) {
                [r Warn:path message:[NSString stringWithFormat:@"formats.%@ có autoLoad=false — cờ này tắt nạp sẵn cho CẢ "
                                      "format, nên cờ autoLoad của từng group bị bỏ qua.", FGAdFormatName(format)]];
                break;
            }
        }
    }

    // 3. Không group nào nạp sẵn: Show đầu tiên nào cũng trượt cho tới khi game tự Load.
    if (behavior != nil && behavior.enabled && behavior.autoLoad) {
        BOOL anyAutoLoad = NO;
        for (id item in entries) {
            FGPositionEntry *e = FGJsonItem(item);
            if (e != nil && e.enabled && e.autoLoad) { anyAutoLoad = YES; break; }
        }

        if (!anyAutoLoad)
            [r Warn:path message:@"không group nào khai autoLoad=true — sẽ không có hàng sẵn lúc Show. "
                                  "Game phải tự gọi Load trước, vì Show không tự kích hoạt load."];
    }

    // 2. Hai group chung một id nhưng khai lệch → SDK OR lại, bên tắt không có tác dụng.
    [self checkSharedUnitDisagreement:r path:path entries:entries ios:NO];
    [self checkSharedUnitDisagreement:r path:path entries:entries ios:YES];
}

+ (void)checkSharedUnitDisagreement:(FGConfigValidationResult *)r
                               path:(NSString *)path
                            entries:(NSArray *)entries
                                ios:(BOOL)ios {
    NSString *platform = ios ? @"ios" : @"android";
    NSMutableDictionary<NSString *, NSNumber *> *wants = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *reported = [NSMutableSet set];

    for (id item in entries) {
        FGPositionEntry *e = FGJsonItem(item);
        if (e == nil || !e.enabled) continue;

        NSString *unitId = ios ? e.ios : e.android;
        if (Blank(unitId)) continue;

        NSNumber *prev = wants[unitId];
        if (prev == nil) { wants[unitId] = @(e.autoReloadAfterClose); continue; }
        if (prev.boolValue == e.autoReloadAfterClose || [reported containsObject:unitId]) continue;
        [reported addObject:unitId];

        [r Warn:[NSString stringWithFormat:@"%@ (%@)", path, platform]
         message:[NSString stringWithFormat:@"nhiều group dùng chung ad unit '%@' nhưng khai autoReloadAfterClose khác nhau — "
                  "SDK nạp lại theo ad unit nên chỉ cần một group bật là unit vẫn được giữ ấm. "
                  "Muốn tách thật thì phải tách ad unit id.", unitId]];
    }
}

+ (void)validateNative:(FGAdsConfig *)cfg r:(FGConfigValidationResult *)r {
    FGNativeUnits *native = cfg.admob.native;
    BOOL used = IsProviderUsed(cfg, FGAdProviderNative);

    if (native == nil) {
        if (used) [r Block:@"admob.native" message:@"providers có 'native' nhưng thiếu hẳn khối admob.native."];
        return;
    }

    // Tên duy nhất TRÊN CẢ BA mảng (custom là phần port thêm, chung không gian tên group, kiểm sau cùng).
    NSMutableDictionary<NSString *, NSString *> *owner = [NSMutableDictionary dictionary];

    [self checkNativeArray:r path:@"admob.native.fullscreen" entries:native.fullscreen isFullscreen:YES owner:owner used:used];
    [self checkNativeArray:r path:@"admob.native.inline" entries:native.inline_ isFullscreen:NO owner:owner used:used];
    [self checkNativeCustom:r path:@"admob.native.custom" entries:native.custom owner:owner];
}

/// Port Kotlin (Phase 29): native app tự gắn vào layout. Mảng tuỳ chọn nên thiếu / rỗng không báo. Thứ tự kiểm và chữ khớp
/// Kotlin + C# từng ký tự (golden 65-67).
+ (void)checkNativeCustom:(FGConfigValidationResult *)r
                     path:(NSString *)path
                  entries:(NSArray *)entries
                    owner:(NSMutableDictionary<NSString *, NSString *> *)owner {
    if (entries == nil || entries.count == 0) return;

    for (NSUInteger i = 0; i < entries.count; i++) {
        FGNativeCustomEntry *e = FGJsonItem(entries[i]);
        NSString *ip = [NSString stringWithFormat:@"%@[%lu]", path, (unsigned long)i];

        if (e == nil) {
            [r Warn:ip message:@"entry null."];
            continue;
        }

        NSString *name = e.group;
        if (Blank(name)) {
            [r Warn:ip message:@"thiếu 'group' — tên group là khoá cho mọi API native, entry này bị bỏ qua."];
        } else {
            NSString *first = owner[name];
            if (first != nil)
                [r Block:[ip stringByAppendingString:@".group"]
                 message:[NSString stringWithFormat:@"'%@' đã khai ở %@ — tên group phải duy nhất.", name, first]];
            else
                owner[name] = ip;
        }

        NSArray *ids = e.ids;
        if (e.enabled) {
            BOOL any = NO;
            for (id v in ids) if (!Blank(FGJsonItem(v))) { any = YES; break; }
            if (!any) {
                [r Warn:[ip stringByAppendingString:@".ids"]
                 message:[NSString stringWithFormat:@"enabled=true nhưng không có id nào (group: %@), coi như tắt group này.", Show(name)]];
            } else {
                for (NSUInteger k = 0; k < ids.count; k++)
                    if (Blank(FGJsonItem(ids[k])))
                        [r Warn:[NSString stringWithFormat:@"%@.ids[%lu]", ip, (unsigned long)k]
                         message:[NSString stringWithFormat:@"rỗng, ad thứ %lu của group này sẽ báo 'disabled' khi nạp.", (unsigned long)(k + 1)]];
            }
        }

        if (ids != nil && (NSInteger)ids.count > FGNativeCustomEntryMaxIds)
            [r Warn:[ip stringByAppendingString:@".ids"]
             message:[NSString stringWithFormat:@"%lu id, tối đa %ld: SDK chỉ dùng %ld id đầu.", (unsigned long)ids.count,
                      (long)FGNativeCustomEntryMaxIds, (long)FGNativeCustomEntryMaxIds]];

        NSString *format = e.format;
        if (format.length > 0 && ![format isEqualToString:FGNativeCustomFormatInline] &&
            ![format isEqualToString:FGNativeCustomFormatFullscreen])
            [r Warn:[ip stringByAppendingString:@".format"]
             message:[NSString stringWithFormat:@"'%@' không hợp lệ (inline hoặc fullscreen), SDK dùng 'inline'.", format]];

        if (e.reloadSeconds < 0)
            [r Block:[ip stringByAppendingString:@".reloadSeconds"]
             message:[NSString stringWithFormat:@"%ld < 0.", (long)e.reloadSeconds]];
    }
}

+ (void)checkNativeArray:(FGConfigValidationResult *)r
                    path:(NSString *)path
                 entries:(NSArray *)entries
            isFullscreen:(BOOL)isFullscreen
                   owner:(NSMutableDictionary<NSString *, NSString *> *)owner
                    used:(BOOL)used {
    if (entries == nil || entries.count == 0) {
        if (used) [r Warn:path message:@"không có entry nào."];
        return;
    }

    for (NSUInteger i = 0; i < entries.count; i++) {
        FGNativeEntry *e = FGJsonItem(entries[i]);
        NSString *ip = [NSString stringWithFormat:@"%@[%lu]", path, (unsigned long)i];

        if (e == nil) {
            [r Warn:ip message:@"entry null."];
            continue;
        }

        NSString *name = e.group;
        if (Blank(name)) {
            [r Warn:ip message:@"thiếu 'group' — tên group là khoá cho mọi API native, entry này bị bỏ qua."];
        } else {
            NSString *first = owner[name];
            if (first != nil)
                [r Block:[ip stringByAppendingString:@".group"]
                 message:[NSString stringWithFormat:@"'%@' đã khai ở %@ — tên group phải duy nhất.", name, first]];
            else
                owner[name] = ip;
        }

        // Chỉ kiểm RỖNG, không kiểm tên layout (hợp đồng giữa config và AAR).
        if (Blank(e.layout))
            [r Block:[ip stringByAppendingString:@".layout"] message:@"rỗng — mỗi entry phải khai tên layout resource của AAR."];

        if (e.enabled && Blank(e.id_))
            [r Warn:ip message:[NSString stringWithFormat:@"enabled=true nhưng id rỗng (group: %@) — coi như tắt vị trí này.", Show(name)]];

        if (isFullscreen) {
            if (e.closeDelaySeconds < 0)
                [r Block:[ip stringByAppendingString:@".closeDelaySeconds"]
                 message:[NSString stringWithFormat:@"%ld < 0.", (long)e.closeDelaySeconds]];
            if (e.reloadSeconds != 0)
                [r Warn:[ip stringByAppendingString:@".reloadSeconds"] message:@"native full màn không dùng field này — bị bỏ qua."];
            if (e.position.length > 0)
                [r Warn:[ip stringByAppendingString:@".position"] message:@"native full màn không dùng field này — bị bỏ qua."];
            if (e.collapsible)
                [r Warn:[ip stringByAppendingString:@".collapsible"] message:@"chỉ dùng cho native inline — bị bỏ qua."];
        } else {
            if (e.reloadSeconds < 0)
                [r Block:[ip stringByAppendingString:@".reloadSeconds"]
                 message:[NSString stringWithFormat:@"%ld < 0.", (long)e.reloadSeconds]];
            if (e.enabled && e.reloadSeconds == 0)
                [r Warn:[ip stringByAppendingString:@".reloadSeconds"] message:@"0 — native inline sẽ không bao giờ tự nạp lại."];
            if (e.reloadAfterClose)
                [r Warn:[ip stringByAppendingString:@".reloadAfterClose"] message:@"native inline không có nút tắt — field này bị bỏ qua."];

            // 0 = "không dùng fraction" chứ không phải giá trị sai.
            if (e.heightFraction != 0.0f && (e.heightFraction < 0.0f || e.heightFraction > 1.0f))
                [r Block:[ip stringByAppendingString:@".heightFraction"]
                 message:[NSString stringWithFormat:@"%@ ngoài khoảng (0, 1].", FloatText(e.heightFraction)]];

            if (!e.collapsible && (e.expandOnActive || e.collapseDelaySeconds != 0))
                [r Warn:[ip stringByAppendingString:@".collapsible"] message:@"false nên 'expandOnActive' và 'collapseDelaySeconds' bị bỏ qua."];

            if (e.collapseDelaySeconds < 0)
                [r Block:[ip stringByAppendingString:@".collapseDelaySeconds"]
                 message:[NSString stringWithFormat:@"%ld < 0.", (long)e.collapseDelaySeconds]];
        }
    }
}

// ──────────────────────────────────────────────────────────────────

+ (FGConfigValidationResult *)ValidateMain:(FGMainConfig *)cfg {
    FGConfigValidationResult *r = [[FGConfigValidationResult alloc] init];

    if (cfg == nil) {
        [r Block:@"fg_main_config.json" message:@"Không đọc được file (thiếu, hoặc JSON sai cú pháp)."];
        return r;
    }

    if (cfg.configVersion != self.ExpectedVersion) {
        [r Block:@"configVersion"
         message:[NSString stringWithFormat:@"Cần %ld, đang là %ld. "
                  "Thiếu field này nghĩa là file v1 — dùng menu FGSDK/Config/Migrate v1 → v2.",
                  (long)self.ExpectedVersion, (long)cfg.configVersion]];
        return r;
    }

    FGAppConfig *app = cfg.app;
    if (app == nil || Blank(app.gameCode))
        [r Warn:@"app.gameCode" message:@"rỗng."];

    if (app != nil && Blank(app.appKey))
        [r Warn:@"app.appKey" message:@"rỗng — các API cần ký sẽ fail."];

    FGPlatformString *pkg = app.packageName;
    if (pkg == nil || (Blank(pkg.android) && Blank(pkg.ios)))
        [r Warn:@"app.packageName" message:@"cả 2 nền tảng đều rỗng."];

    // Symbol quyết định module có được biên dịch không; key rỗng lúc symbol đang bật là LỖI CẤU HÌNH.
    // LỆCH UNITY CÓ CHỦ Ý: Unity còn luật Blocking `facebook.appId` ("FACEBOOK_SDK_ENABLE đang bật nhưng thiếu appId.").
    // Facebook đã gỡ khỏi SDK (2026-10-08) → bỏ luật; khối `facebook` web tool còn sinh bị bỏ qua im lặng.
#if APPSFLYER_SDK_ENABLE
    if (cfg.appsflyer == nil || Blank(cfg.appsflyer.devKey))
        [r Block:@"appsflyer.devKey" message:@"APPSFLYER_SDK_ENABLE đang bật nhưng thiếu devKey."];
#endif

    return r;
}

@end
