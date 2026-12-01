//
//  FGBuildFlags.mm — mirror KA/util/FGBuildFlags.kt (QD12). Android đọc meta-data manifest; iOS đọc Info.plist
//  của main bundle (luôn có ngay từ lúc app chạy → cache vô điều kiện, không cần nhánh "chưa có context").
//
#import "FGBuildFlags.h"

static BOOL sTestAds = NO;
static BOOL sDisableSdkDebugger = NO;

// Plist Boolean ra NSNumber (CFBoolean); chấp nhận thêm chuỗi "true" (khai qua build setting) và số khác 0.
static BOOL FGBuildFlagParse(id v) {
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v boolValue];
    if ([v isKindOfClass:[NSString class]]) {
        NSString *s = [(NSString *)v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [s caseInsensitiveCompare:@"true"] == NSOrderedSame;
    }
    return NO;
}

static void FGBuildFlagsLoad(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
        sTestAds = FGBuildFlagParse(info[FGBuildFlags.KEY_FG_TEST_ADS]);
        sDisableSdkDebugger = FGBuildFlagParse(info[FGBuildFlags.KEY_DISABLE_SDK_DEBUGGER]);
    });
}

@implementation FGBuildFlags

+ (NSString *)KEY_FG_TEST_ADS { return @"FG_TEST_ADS"; }
+ (NSString *)KEY_DISABLE_SDK_DEBUGGER { return @"DISABLE_SDK_DEBUGGER"; }

+ (BOOL)FG_TEST_ADS {
    FGBuildFlagsLoad();
    return sTestAds;
}

+ (BOOL)DISABLE_SDK_DEBUGGER {
    FGBuildFlagsLoad();
    return sDisableSdkDebugger;
}

@end
