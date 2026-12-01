//
//  FGConfigJson.mm — xem FGConfigJson.h. Luật ép kiểu bám TypeAdapter mặc định của Gson (Android dùng Gson,
//  JsonUtility của Unity không có trên native) để cùng một file JSON cho cùng kết quả ở 2 nền tảng.
//
#import "FGConfigJson.h"

@implementation FGJsonContext {
    NSString *_error;
}

- (NSString *)error { return _error; }

- (void)failKey:(NSString *)key expected:(NSString *)expected actual:(id)actual {
    if (_error != nil) return; // Gson dừng ở lỗi đầu tiên
    NSString *got = actual == nil ? @"nil" : NSStringFromClass([actual class]);
    _error = [NSString stringWithFormat:@"'%@': cần %@ nhưng là %@", key, expected, got];
}

@end

// NSJSONSerialization trả bool là NSNumber (CFBoolean) — phải tách khỏi số vì Gson không ép bool ↔ số.
static BOOL FGJsonIsBool(id v) {
    return [v isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID();
}

// Gson ép chuỗi số ("4", " 4.0") khi field là số.
static BOOL FGJsonParseDouble(NSString *s, double *out) {
    NSScanner *sc = [NSScanner scannerWithString:s];
    double v = 0;
    if (![sc scanDouble:&v] || !sc.isAtEnd) return NO;
    *out = v;
    return YES;
}

NSString *FGJsonString(NSDictionary *d, NSString *key, NSString *current, FGJsonContext *ctx) {
    id v = d[key];
    if (v == nil) return current;
    if (v == (id)[NSNull null]) return nil;
    if ([v isKindOfClass:[NSString class]]) return (NSString *)v;
    if (FGJsonIsBool(v)) return [(NSNumber *)v boolValue] ? @"true" : @"false";
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v stringValue];
    [ctx failKey:key expected:@"string" actual:v];
    return current;
}

NSInteger FGJsonInt(NSDictionary *d, NSString *key, NSInteger current, FGJsonContext *ctx) {
    id v = d[key];
    if (v == nil || v == (id)[NSNull null]) return current; // Gson: null không gán vào primitive
    double dv = 0;
    if (FGJsonIsBool(v)) {
        [ctx failKey:key expected:@"int" actual:v];
        return current;
    }
    if ([v isKindOfClass:[NSNumber class]]) {
        dv = [(NSNumber *)v doubleValue];
    } else if (![v isKindOfClass:[NSString class]] || !FGJsonParseDouble((NSString *)v, &dv)) {
        [ctx failKey:key expected:@"int" actual:v];
        return current;
    }
    // Gson nextInt(): phải nằm trong int32 và không có phần lẻ (4.0 được, 4.5 ném).
    if (!(dv >= (double)INT32_MIN && dv <= (double)INT32_MAX) || dv != (double)(int32_t)dv) {
        [ctx failKey:key expected:@"int" actual:v];
        return current;
    }
    return (NSInteger)(int32_t)dv;
}

BOOL FGJsonBool(NSDictionary *d, NSString *key, BOOL current, FGJsonContext *ctx) {
    id v = d[key];
    if (v == nil || v == (id)[NSNull null]) return current;
    if (FGJsonIsBool(v)) return [(NSNumber *)v boolValue];
    // Gson: chuỗi → Boolean.parseBoolean (chỉ "true" không phân biệt hoa thường là true).
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v caseInsensitiveCompare:@"true"] == NSOrderedSame;
    [ctx failKey:key expected:@"bool" actual:v];
    return current;
}

float FGJsonFloat(NSDictionary *d, NSString *key, float current, FGJsonContext *ctx) {
    id v = d[key];
    if (v == nil || v == (id)[NSNull null]) return current;
    if (FGJsonIsBool(v)) {
        [ctx failKey:key expected:@"float" actual:v];
        return current;
    }
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v floatValue];
    double dv = 0;
    if ([v isKindOfClass:[NSString class]] && FGJsonParseDouble((NSString *)v, &dv)) return (float)dv;
    [ctx failKey:key expected:@"float" actual:v];
    return current;
}

id FGJsonChild(NSDictionary *d, NSString *key, id current, FGJsonContext *ctx, id (^make)(NSDictionary *obj)) {
    id v = d[key];
    if (v == nil) return current;
    if (v == (id)[NSNull null]) return nil;
    if ([v isKindOfClass:[NSDictionary class]]) return make((NSDictionary *)v);
    [ctx failKey:key expected:@"object" actual:v];
    return current;
}

NSArray *FGJsonStringArray(NSDictionary *d, NSString *key, NSArray *current, FGJsonContext *ctx) {
    id v = d[key];
    if (v == nil) return current;
    if (v == (id)[NSNull null]) return nil;
    if (![v isKindOfClass:[NSArray class]]) {
        [ctx failKey:key expected:@"array" actual:v];
        return current;
    }
    NSArray *src = (NSArray *)v;
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:src.count];
    for (id e in src) {
        if (e == (id)[NSNull null]) [out addObject:[NSNull null]];
        else if ([e isKindOfClass:[NSString class]]) [out addObject:e];
        else if (FGJsonIsBool(e)) [out addObject:[(NSNumber *)e boolValue] ? @"true" : @"false"];
        else if ([e isKindOfClass:[NSNumber class]]) [out addObject:[(NSNumber *)e stringValue]];
        else {
            [ctx failKey:key expected:@"string[]" actual:e];
            return current;
        }
    }
    return [out copy];
}

NSArray *FGJsonObjectArray(NSDictionary *d, NSString *key, NSArray *current, FGJsonContext *ctx,
                           id (^make)(NSDictionary *obj)) {
    id v = d[key];
    if (v == nil) return current;
    if (v == (id)[NSNull null]) return nil;
    if (![v isKindOfClass:[NSArray class]]) {
        [ctx failKey:key expected:@"array" actual:v];
        return current;
    }
    NSArray *src = (NSArray *)v;
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:src.count];
    for (id e in src) {
        if (e == (id)[NSNull null]) {
            [out addObject:[NSNull null]];
        } else if ([e isKindOfClass:[NSDictionary class]]) {
            id item = make((NSDictionary *)e);
            [out addObject:item ?: (id)[NSNull null]];
        } else {
            [ctx failKey:key expected:@"object[]" actual:e];
            return current;
        }
    }
    return [out copy];
}

NSDictionary *FGJsonRootObject(NSString *json, NSString *__autoreleasing *error) {
    NSString *s = json;
    if (s.length > 0 && [s characterAtIndex:0] == 0xFEFF) s = [s substringFromIndex:1];
    NSData *data = [s dataUsingEncoding:NSUTF8StringEncoding];
    if (data == nil) {
        if (error) *error = @"không mã hoá được UTF-8";
        return nil;
    }
    NSError *e = nil;
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&e];
    if (root == nil) {
        if (error) *error = e.userInfo[NSDebugDescriptionErrorKey] ?: (e.localizedDescription ?: @"JSON sai cú pháp");
        return nil;
    }
    if (![root isKindOfClass:[NSDictionary class]]) {
        if (error) *error = @"gốc JSON không phải object";
        return nil;
    }
    return (NSDictionary *)root;
}
