//
//  FGLogHelper.h — U:Public/Utils/FGLogHelper.cs (mirror KA/util/FGLogHelper.kt): log chung của SDK, dòng in verbatim
//  `GlobalSDK | [FG SDK] [LOG|Tracking|WARNING|ERROR] …` (đúng chuỗi Unity in ra console Xcode).
//  Tắt sạch khi Info.plist `DISABLE_SDK_DEBUGGER` = YES (QD12 ⇔ `#if DISABLE_SDK_DEBUGGER` + `[Conditional]`).
//  ObjC không xoá được lời gọi lúc compile → chỗ log cần dựng chuỗi dùng macro FG_LOG/FG_WARN/FG_ERR (không format khi tắt).
//
//  Khác nền tảng: Unity đẩy Debug.Log qua FGMainThreadDispatcher vì API log Unity không thread-safe; NSLog thread-safe
//  nên ghi thẳng (như bản Android ghi Logcat thẳng).
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGLogHelper : NSObject

/// = !FGBuildFlags.DISABLE_SDK_DEBUGGER.
@property (class, nonatomic, readonly) BOOL Enabled;

+ (void)Log:(NSString *)message;
+ (void)TrackingLog:(NSString *)message;
+ (void)Warning:(NSString *)message;
+ (void)Error:(NSString *)message;
/// NSException / NSError / bất kỳ object (in description). nil → bỏ qua (U:FGLogHelper.cs:73).
+ (void)Exception:(nullable id)ex;

@end

NS_ASSUME_NONNULL_END

// Overload "lambda" của Kotlin: tắt log thì không dựng chuỗi.
#define FG_LOG(fmt, ...)   do { if (FGLogHelper.Enabled) [FGLogHelper Log:[NSString stringWithFormat:(fmt), ##__VA_ARGS__]]; } while (0)
#define FG_TLOG(fmt, ...)  do { if (FGLogHelper.Enabled) [FGLogHelper TrackingLog:[NSString stringWithFormat:(fmt), ##__VA_ARGS__]]; } while (0)
#define FG_WARN(fmt, ...)  do { if (FGLogHelper.Enabled) [FGLogHelper Warning:[NSString stringWithFormat:(fmt), ##__VA_ARGS__]]; } while (0)
#define FG_ERR(fmt, ...)   do { if (FGLogHelper.Enabled) [FGLogHelper Error:[NSString stringWithFormat:(fmt), ##__VA_ARGS__]]; } while (0)

/// "true"/"false" như Kotlin `Boolean.toString()` (bản Android in cùng chữ).
#define FG_BOOLSTR(b) ((b) ? @"true" : @"false")
