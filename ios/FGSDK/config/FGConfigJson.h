//
//  FGConfigJson.h — helper đọc NSJSONSerialization theo ĐÚNG luật Gson mà bản Android đã chốt (KA/config/*.kt):
//   - vắng key            → giữ default (initializer C#)
//   - `null` tường minh   → object con / string / mảng = nil; primitive (int/bool/float) giữ default
//   - sai kiểu ép được    → ép như Gson (số/bool → string; "true" → bool; "4" → int; 4.0 → int)
//   - sai kiểu KHÔNG ép được (object ↔ mảng ↔ primitive, bool ↔ số, 4.5 → int…) → ghi lỗi vào FGJsonContext;
//     nơi gọi BỎ CẢ FILE (≙ Gson ném JsonSyntaxException → config null).
//  MẢNG: phần tử JSON `null` được giữ chỗ bằng NSNull (≙ phần tử null của List<T?> Kotlin) để validator báo
//  đúng index như Android — LUÔN bóc phần tử qua FGJsonItem() trước khi dùng.
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGConfigJson.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

/// Ngữ cảnh một lần parse — giữ lỗi kiểu ĐẦU TIÊN (Gson dừng ở lỗi đầu tiên).
@interface FGJsonContext : NSObject
@property (nonatomic, copy, readonly, nullable) NSString *error;
- (void)failKey:(NSString *)key expected:(NSString *)expected actual:(id _Nullable)actual;
@end

/// Phần tử mảng config: NSNull (JSON null) → nil.
static inline id _Nullable FGJsonItem(id _Nullable item) {
    return (item == nil || item == (id)[NSNull null]) ? nil : item;
}

/// Kotlin `isNullOrBlank()` / C# `string.IsNullOrWhiteSpace`.
static inline BOOL FGIsBlank(NSString *_Nullable s) {
    if (s == nil) return YES;
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0;
}

/// Kotlin `trim()` / C# `Trim()` — nil giữ nil.
static inline NSString *_Nullable FGTrim(NSString *_Nullable s) {
    return s == nil ? nil : [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

FOUNDATION_EXPORT NSString *_Nullable FGJsonString(NSDictionary *d, NSString *key, NSString *_Nullable current, FGJsonContext *ctx);
FOUNDATION_EXPORT NSInteger FGJsonInt(NSDictionary *d, NSString *key, NSInteger current, FGJsonContext *ctx);
FOUNDATION_EXPORT BOOL FGJsonBool(NSDictionary *d, NSString *key, BOOL current, FGJsonContext *ctx);
FOUNDATION_EXPORT float FGJsonFloat(NSDictionary *d, NSString *key, float current, FGJsonContext *ctx);

/// Object con: vắng → `current` (instance default); null → nil; object → make(dict).
FOUNDATION_EXPORT id _Nullable FGJsonChild(NSDictionary *d, NSString *key, id _Nullable current, FGJsonContext *ctx,
                                           id _Nullable (^make)(NSDictionary *obj));

/// Mảng string: vắng → `current`; null → nil; phần tử null → NSNull, số/bool → string.
FOUNDATION_EXPORT NSArray *_Nullable FGJsonStringArray(NSDictionary *d, NSString *key, NSArray *_Nullable current,
                                                       FGJsonContext *ctx);

/// Mảng object: vắng → `current`; null → nil; phần tử null → NSNull, object → make(dict).
FOUNDATION_EXPORT NSArray *_Nullable FGJsonObjectArray(NSDictionary *d, NSString *key, NSArray *_Nullable current,
                                                       FGJsonContext *ctx, id _Nullable (^make)(NSDictionary *obj));

/// Đọc file JSON UTF-8 thành string → NSDictionary gốc. nil + `*error` khi sai cú pháp / gốc không phải object.
/// Bỏ BOM đầu file như Gson JsonReader.
FOUNDATION_EXPORT NSDictionary *_Nullable FGJsonRootObject(NSString *json, NSString *_Nullable __autoreleasing *_Nullable error);

NS_ASSUME_NONNULL_END
