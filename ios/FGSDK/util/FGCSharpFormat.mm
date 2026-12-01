//
//  FGCSharpFormat.mm — mirror KA/util/FGCSharpFormat.kt.
//
#import "FGCSharpFormat.h"
#include <cmath>

@implementation FGCSharpFormat

+ (BOOL)IsBool:(id)v {
    // @YES/@NO, numberWithBool: và true/false của NSJSONSerialization đều là 2 singleton CFBoolean.
    return v != nil && (v == (__bridge id)kCFBooleanTrue || v == (__bridge id)kCFBooleanFalse);
}

+ (BOOL)IsFloatNumber:(id)v {
    if (![v isKindOfClass:NSNumber.class] || [self IsBool:v]) return NO;
    const char *t = [(NSNumber *)v objCType];
    return t != NULL && (t[0] == 'f' || t[0] == 'd');
}

+ (NSString *)ToString:(id)v {
    if (v == nil || v == (id)NSNull.null) return nil;
    if ([v isKindOfClass:NSString.class]) return (NSString *)v;
    if ([v isKindOfClass:NSNumber.class]) {
        NSNumber *n = (NSNumber *)v;
        if ([self IsBool:n]) return n.boolValue ? @"True" : @"False";
        const char *t = n.objCType;
        if (t != NULL && t[0] == 'f') return [self FormatG:n.doubleValue precision:7];
        if (t != NULL && t[0] == 'd') return [self FormatDouble:n.doubleValue];
        if (t != NULL && t[0] == 'Q') return [NSString stringWithFormat:@"%llu", n.unsignedLongLongValue];
        return [NSString stringWithFormat:@"%lld", n.longLongValue];
    }
    return [v description];
}

+ (NSString *)FormatDouble:(double)d {
    return [self FormatG:d precision:15];
}

+ (NSString *)FormatG:(double)d precision:(int)precision {
    if (std::isnan(d)) return @"NaN";
    if (std::isinf(d)) return d > 0 ? @"Infinity" : @"-Infinity";
    // Mono in -0.0 ra "0" (printf ra "-0").
    if (d == 0) return @"0";
    // printf "%.NG" (stringWithFormat: không theo locale → luôn dấu chấm) trùng "G" của C#: làm tròn half-even trên giá
    // trị nhị phân chính xác, bỏ 0 thừa, mũ khoa học khi exp < -4 hoặc ≥ precision, mũ tối thiểu 2 chữ số ("1E-05").
    return [NSString stringWithFormat:@"%.*G", precision, d];
}

@end
