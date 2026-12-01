//
//  FGAdsConfigController.h — mirror KA/config/FGAdsConfigController.kt (U:Config/FGAdsConfigController.cs): nạp
//  `fg_ads_config.json` từ [NSBundle mainBundle], LUÔN validate (ValidateAds), giữ kết quả ở Validation /
//  HasBlockingIssue, trả FGAdsRuntimeConfig đã index hoá (nil khi thiếu file / JSON hỏng).
//  Tầng ads PHẢI không init khi HasBlockingIssue (U:Ads/Internal/FGAdsController.cs:55-60).
//
//  LỆCH CÓ CHỦ Ý (QD2): thiếu fg_ads_config.json mà fg_main_config.json là v1 → dựng ads config tương đương từ phần
//  ads của main v1 (FGConfigV1Mapper ToAds, khối `ios`) + log, thay vì "không có ads" như Unity 4.1.0.
//
#pragma once
#import <Foundation/Foundation.h>
#import "FGAdsConfig.h"
#import "FGConfigValidator.h"
#import "FGConfigV1.h"

#if !defined(__OBJC__)
#error "FGAdsConfigController.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

/// Kotlin `FGAdsConfigController.LoadResult` — kết quả nạp thuần.
@interface FGAdsConfigLoadResult : NSObject
@property (nonatomic, strong, readonly, nullable) FGAdsRuntimeConfig *config;
@property (nonatomic, strong, readonly, nullable) FGConfigValidationResult *validation;
@property (nonatomic, readonly) BOOL derivedFromV1;
- (instancetype)initWithConfig:(nullable FGAdsRuntimeConfig *)config
                    validation:(nullable FGConfigValidationResult *)validation
                 derivedFromV1:(BOOL)derivedFromV1 NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

@interface FGAdsConfigController : NSObject

@property (class, nonatomic, readonly) NSString *FileName; // "fg_ads_config"

/// Config đã index hoá, hoặc nil nếu không có file (và main không phải v1) / không parse được. Cache.
@property (class, nonatomic, readonly, nullable) FGAdsRuntimeConfig *Config;
/// Bản thô (cho tool/migrate). Không index hoá.
@property (class, nonatomic, readonly, nullable) FGAdsConfig *Raw;
/// Kết quả validate của lần load gần nhất. nil nếu chưa load / không có nguồn config ads nào.
@property (class, nonatomic, readonly, nullable) FGConfigValidationResult *Validation;
/// YES khi config có lỗi chặn → tầng ads KHÔNG init.
@property (class, nonatomic, readonly) BOOL HasBlockingIssue;
/// YES khi config ads được dựng từ main v1 (QD2), không phải từ fg_ads_config.json.
@property (class, nonatomic, readonly) BOOL IsDerivedFromV1;

+ (void)InvalidateCache;
+ (BOOL)Exists;

/// `json` = nội dung fg_ads_config.json (nil/rỗng = không có file); `mainV1` = main v1 thô nếu main là v1.
/// Bản ngắn: platform = FGConfigController.PLATFORM, testAds = FGTestAdUnits.Enabled.
+ (FGAdsConfigLoadResult *)Load:(nullable NSString *)json mainV1:(nullable FGMainConfigV1 *)mainV1;
+ (FGAdsConfigLoadResult *)Load:(nullable NSString *)json
                         mainV1:(nullable FGMainConfigV1 *)mainV1
                       platform:(NSString *)platform
                        testAds:(BOOL)testAds;

@end

NS_ASSUME_NONNULL_END
