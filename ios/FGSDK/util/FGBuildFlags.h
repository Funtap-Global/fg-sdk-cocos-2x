//
//  FGBuildFlags.h — mirror KA/util/FGBuildFlags.kt: cờ build thay define symbol của Unity (QD12). Tooling (Cocos
//  builder / script 2.x / Flutter) ghi key Boolean vào Info.plist của app lúc build:
//   - `FG_TEST_ADS`          ⇔ `#if FG_TEST_ADS` (FGTestAdUnits thay id AdMob bằng id test)
//   - `DISABLE_SDK_DEBUGGER` ⇔ `#if DISABLE_SDK_DEBUGGER` (tắt log SDK + MAX tắt verbose)
//  Thiếu key = NO. Chấp nhận Boolean, String "true" (không phân biệt hoa thường) và Number ≠ 0 — y bản Android.
//  Đọc Info.plist một lần rồi cache (cờ build không đổi khi chạy).
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGBuildFlags.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGBuildFlags : NSObject

@property (class, nonatomic, readonly) NSString *KEY_FG_TEST_ADS;           // @"FG_TEST_ADS"
@property (class, nonatomic, readonly) NSString *KEY_DISABLE_SDK_DEBUGGER;  // @"DISABLE_SDK_DEBUGGER"

@property (class, nonatomic, readonly) BOOL FG_TEST_ADS;
@property (class, nonatomic, readonly) BOOL DISABLE_SDK_DEBUGGER;

@end

NS_ASSUME_NONNULL_END
