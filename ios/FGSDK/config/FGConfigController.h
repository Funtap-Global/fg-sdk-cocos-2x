//
//  FGConfigController.h — mirror KA/config/FGConfigController.kt (U:Config/FGConfigController.cs): nạp
//  `fg_main_config.json` từ [NSBundle mainBundle] (Unity: Resources), validate bằng ValidateMain, cache. JSON sai cú
//  pháp → nil. Có lỗi Blocking vẫn TRẢ config (chỉ log) — runtime Unity không dùng HasBlockingIssue.
//
//  LỆCH CÓ CHỦ Ý (QD2): file v1 (configVersion ≠ 2 và có khối `android`/`ios`) được parse theo schema 3.2.6 rồi map
//  sang model v2 (FGConfigV1Mapper, lấy khối `ios`) + log cảnh báo. Bản v1 thô giữ ở MainConfigV1 để
//  FGAdsConfigController dựng ads khi thiếu fg_ads_config.json. File không phải v1 mà configVersion ≠ 2 → giữ y
//  Unity: trả model v2 + Blocking configVersion.
//  Bỏ `mainPlatform` cũ: mọi chỗ đọc đã sang MainConfig.app / .appsflyer.
//
#pragma once
#import <Foundation/Foundation.h>
#import "FGMainConfig.h"
#import "FGConfigValidator.h"
#import "FGConfigV1.h"

#if !defined(__OBJC__)
#error "FGConfigController.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

/// Kotlin `FGConfigController.Parsed`: model v2 (đã map nếu là v1) + bản v1 thô (nếu có) + configVersion gốc.
@interface FGConfigParsed : NSObject
@property (nonatomic, strong, readonly) FGMainConfig *config;
@property (nonatomic, strong, readonly, nullable) FGMainConfigV1 *v1;
@property (nonatomic, readonly) NSInteger rawVersion;
- (instancetype)initWithConfig:(FGMainConfig *)config v1:(nullable FGMainConfigV1 *)v1 rawVersion:(NSInteger)rawVersion NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

@interface FGConfigController : NSObject

@property (class, nonatomic, readonly) NSString *FileName; // "fg_main_config"
/// Nền tảng của port này — chọn khối v1 và giá trị FGPlatformString.
@property (class, nonatomic, readonly) NSString *PLATFORM; // "ios"

/// Config đã nạp, hoặc nil nếu file không có trong bundle / không parse được. Cache sau lần đọc đầu.
@property (class, nonatomic, readonly, nullable) FGMainConfig *MainConfig;
/// Kết quả validate của lần load gần nhất. nil nếu chưa load được file.
@property (class, nonatomic, readonly, nullable) FGConfigValidationResult *Validation;
@property (class, nonatomic, readonly) BOOL HasBlockingIssue;
/// Bản v1 thô khi fg_main_config.json là schema cũ (QD2); nil khi file là v2 / chưa load.
@property (class, nonatomic, readonly, nullable) FGMainConfigV1 *MainConfigV1;
/// YES khi MainConfig được map từ file v1 (QD2).
@property (class, nonatomic, readonly) BOOL IsV1;

/// Bỏ cache để lần truy cập sau đọc lại.
+ (void)InvalidateCache;
+ (BOOL)Exists;

/// Parse thuần. nil khi JSON sai cú pháp / gốc không phải object / sai kiểu không ép được (≙ Gson ném).
/// `configVersion == 2` → v2. Khác 2 mà có khối `android`/`ios` (dấu hiệu schema 3.2.6) → v1 rồi map (QD2).
+ (nullable FGConfigParsed *)Parse:(NSString *)json;
+ (nullable FGConfigParsed *)Parse:(NSString *)json platform:(NSString *)platform;

@end

NS_ASSUME_NONNULL_END
