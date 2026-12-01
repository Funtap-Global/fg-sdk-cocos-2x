//
//  FGCSharpFormat.h — mirror KA/util/FGCSharpFormat.kt: mô phỏng `object.ToString()` của C# (Mono của Unity,
//  InvariantCulture) cho giá trị trong `Dictionary<string, object>`. Unity ép param sang chuỗi ở AppsFlyer `sendEvent`,
//  AppLovin `Str`, Firebase nhánh "kiểu lạ" + user property — chuỗi ra phải trùng Unity thì event AppLovin/AF mới khớp:
//   - bool (CFBoolean: @YES/@NO, true/false của NSJSONSerialization) → "True"/"False".
//   - số thực → "G" 15 chữ số có nghĩa (float `f` → 7): 5.0 → "5", 0.1+0.2 → "0.3", 1e15 → "1E+15", 1e-5 → "1E-05".
//   - số nguyên → chữ số thập phân.
//  Khác nền tảng: Unity AF dùng culture máy (VN ra "4,5"); port luôn bất biến culture — như bản Android.
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGCSharpFormat : NSObject

/// `v?.ToString()` — nil / NSNull giữ nil.
+ (nullable NSString *)ToString:(nullable id)v;

/// double.ToString() ("G15").
+ (NSString *)FormatDouble:(double)d;

/// Định dạng "G" của .NET Framework/Mono với số chữ số có nghĩa `precision`.
+ (NSString *)FormatG:(double)d precision:(int)precision;

/// NSNumber là bool C# (CFBoolean singleton).
+ (BOOL)IsBool:(nullable id)v;

/// NSNumber mang số thực (objCType `f`/`d`) — ⇔ C# double/float; còn lại là số nguyên.
+ (BOOL)IsFloatNumber:(nullable id)v;

@end

NS_ASSUME_NONNULL_END
