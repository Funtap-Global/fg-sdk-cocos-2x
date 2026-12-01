//
//  FGPlayerprefHelper.mm — U:Public/Utils/FGPlayerprefHelper.cs (mirror KA/util/FGPlayerprefHelper.kt).
//  Khác nền tảng (vô hại): Unity chỉ chắc chắn xuống đĩa khi Save()/pause/quit; NSUserDefaults tự đồng bộ.
//
#import "FGPlayerprefHelper.h"

static inline NSUserDefaults *FGPrefs(void) { return NSUserDefaults.standardUserDefaults; }

@implementation FGPlayerprefHelper

// Unity ghi SetInt 2 lần cùng key ($"{name}" == name) — kết quả như 1 lần.
+ (void)SetBool:(NSString *)name value:(BOOL)value {
    [self SetInt:name value:(value ? 1 : 0)];
}

+ (BOOL)GetBool:(NSString *)name defaultValue:(BOOL)defaultValue {
    return [self GetInt:name defaultValue:(defaultValue ? 1 : 0)] == 1;
}

+ (void)SetInt:(NSString *)name value:(NSInteger)value {
    [FGPrefs() setInteger:value forKey:name];
}

+ (NSInteger)GetInt:(NSString *)name defaultValue:(NSInteger)defaultValue {
    id v = [FGPrefs() objectForKey:name];
    return [v isKindOfClass:NSNumber.class] ? [(NSNumber *)v integerValue] : defaultValue;
}

+ (void)SetFloat:(NSString *)name value:(float)value {
    [FGPrefs() setFloat:value forKey:name];
}

+ (float)GetFloat:(NSString *)name defaultValue:(float)defaultValue {
    id v = [FGPrefs() objectForKey:name];
    return [v isKindOfClass:NSNumber.class] ? [(NSNumber *)v floatValue] : defaultValue;
}

+ (void)SetString:(NSString *)name value:(NSString *)value {
    [FGPrefs() setObject:(value ?: @"") forKey:name];
}

+ (NSString *)GetString:(NSString *)name defaultValue:(NSString *)defaultValue {
    id v = [FGPrefs() objectForKey:name];
    return [v isKindOfClass:NSString.class] ? (NSString *)v : defaultValue;
}

+ (BOOL)HasKey:(NSString *)name {
    return [FGPrefs() objectForKey:name] != nil;
}

+ (void)DeleteKey:(NSString *)name {
    [FGPrefs() removeObjectForKey:name];
}

+ (void)ResetData:(NSString *)key {
    if ([self HasKey:key]) [self DeleteKey:key];
}

@end
