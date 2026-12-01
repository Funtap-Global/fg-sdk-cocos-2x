//
//  FGTestAdUnits.h — mirror KA/config/FGTestAdUnits.kt (U:Config/FGTestAdUnits.cs): thay TOÀN BỘ ad unit AdMob
//  (kể cả native) bằng test id công khai của Google khi cờ build FG_TEST_ADS bật (QD12: Info.plist Boolean
//  `FG_TEST_ADS`, ⇔ `#if FG_TEST_ADS`). App id và MAX KHÔNG bị đụng. Chỉ thay chỗ ĐANG có id; entry
//  `enabled=false` vẫn bị thay.
//  Quirk Unity 4.1.0 (giữ 100%, ⚠️Q18): `nextIds` của native KHÔNG bị thay (U:Config/FGTestAdUnits.cs:120-128).
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGTestAdUnits.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@class FGAdsConfig;

@interface FGTestAdUnits : NSObject

/// Có đang chạy bằng id test hay không (= FGBuildFlags.FG_TEST_ADS).
@property (class, nonatomic, readonly) BOOL Enabled;

/// Ghi đè id TẠI CHỖ lên object đã parse (không ghi file). Gọi ở init FGAdsRuntimeConfig, TRƯỚC khi index.
+ (void)Apply:(nullable FGAdsConfig *)raw;

@end

NS_ASSUME_NONNULL_END
