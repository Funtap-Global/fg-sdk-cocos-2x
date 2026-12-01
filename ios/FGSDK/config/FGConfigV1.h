//
//  FGConfigV1.h — mirror KA/config/FGConfigV1.kt.
//  LỆCH CÓ CHỦ Ý (QD2): Unity 4.1.0 không đọc v1 nữa (thiếu fg_ads_config.json = không ads, main v1 parse ra toàn
//  default — ⚠️Q23 / ⚠️8). Game Cocos đang chạy config v1 nên port vẫn đọc v1 rồi MAP sang model v2 + log cảnh báo.
//  Đây là schema fg_main_config.json của Unity 3.2.6 (FGConfigModels cũ), đổi tên hậu tố V1. Property = key JSON
//  verbatim. Chỉ FGConfigController / FGAdsConfigController dùng; module khác chỉ thấy model v2.
//  `facebook_configs` không còn property (Facebook đã gỡ khỏi SDK 2026-10-08) — bỏ qua, không map sang v2.
//
#pragma once
#import <Foundation/Foundation.h>
#import "FGMainConfig.h"
#import "FGAdsConfig.h"

#if !defined(__OBJC__)
#error "FGConfigV1.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@class FGJsonContext;
@class FGPlatformConfigV1, FGCustomAdsMediationConfigV1, FGAdsAdUnitConfigV1, FGPlatformAdUnitV1;
@class FGBackfillConfigV1, FGBackfillRuleV1, FGAppsflyerConfigV1, FGPrivacyConfigV1;

/// v1 top-level. Mảng: phần tử NSString | NSNull.
@interface FGMainConfigV1 : NSObject
@property (nonatomic, copy, nullable) NSArray<NSString *> *enabled_packages;
@property (nonatomic, copy, nullable) NSArray<NSString *> *maxOnlyCountries;
@property (nonatomic, strong, nullable) FGPlatformConfigV1 *android;
@property (nonatomic, strong, nullable) FGPlatformConfigV1 *ios;
@property (nonatomic, copy, nullable) NSArray<NSString *> *listDevice;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// v1 android / ios.
@interface FGPlatformConfigV1 : NSObject
@property (nonatomic, assign) NSInteger MediationType;                              // 0
@property (nonatomic, copy, nullable) NSString *base_api_domain;
@property (nonatomic, copy, nullable) NSString *app_key;
@property (nonatomic, copy, nullable) NSString *game_code;
@property (nonatomic, copy, nullable) NSArray<NSString *> *enabled_packages;
@property (nonatomic, strong, nullable) FGCustomAdsMediationConfigV1 *main_ads_config; // nil
@property (nonatomic, strong, nullable) FGAppsflyerConfigV1 *appsflyer_configs;
@property (nonatomic, strong, nullable) FGPrivacyConfigV1 *privacy_configs;
@property (nonatomic, copy, nullable) NSString *package_name;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// v1 main_ads_config.
@interface FGCustomAdsMediationConfigV1 : NSObject
@property (nonatomic, assign) NSInteger primaryProvider;                            // 0
@property (nonatomic, copy, nullable) NSString *max_sdk_key;
@property (nonatomic, copy, nullable) NSString *google_admob_app_id;
@property (nonatomic, strong, nullable) FGAdsAdUnitConfigV1 *primaryAdUnitConfig;   // new
@property (nonatomic, strong, nullable) FGBackfillConfigV1 *backfillConfig;         // new
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// v1 primaryAdUnitConfig — 5 slot (đều new).
@interface FGAdsAdUnitConfigV1 : NSObject
@property (nonatomic, strong, nullable) FGPlatformAdUnitV1 *Interstitial;
@property (nonatomic, strong, nullable) FGPlatformAdUnitV1 *Rewarded;
@property (nonatomic, strong, nullable) FGPlatformAdUnitV1 *Banner;
@property (nonatomic, strong, nullable) FGPlatformAdUnitV1 *AppOpen;
@property (nonatomic, strong, nullable) FGPlatformAdUnitV1 *MRec;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

@interface FGPlatformAdUnitV1 : NSObject
@property (nonatomic, copy, nullable) NSString *AdUnitID;                           // nil
@property (nonatomic, assign) BOOL IsAutoLoad;                                      // YES
@property (nonatomic, assign) BOOL EnableAds;                                       // YES
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// v1 backfillConfig — 5 slot (đều new).
@interface FGBackfillConfigV1 : NSObject
@property (nonatomic, strong, nullable) FGBackfillRuleV1 *Interstitial;
@property (nonatomic, strong, nullable) FGBackfillRuleV1 *Rewarded;
@property (nonatomic, strong, nullable) FGBackfillRuleV1 *Banner;
@property (nonatomic, strong, nullable) FGBackfillRuleV1 *AppOpen;
@property (nonatomic, strong, nullable) FGBackfillRuleV1 *MRec;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

@interface FGBackfillRuleV1 : NSObject
@property (nonatomic, assign) BOOL Enable;                                          // NO
@property (nonatomic, copy, nullable) NSString *AdUnitID;                           // @""
@property (nonatomic, assign) BOOL IsAutoLoad;                                      // YES
/// v1 FGBackfillAdType: Interstitial=0, MRec=1, Banner=2, Rewarded=3, AppOpen=4.
@property (nonatomic, assign) NSInteger AdType;                                     // 0
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

@interface FGAppsflyerConfigV1 : NSObject
@property (nonatomic, copy, nullable) NSString *DevKey;
@property (nonatomic, copy, nullable) NSString *AppId;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

@interface FGPrivacyConfigV1 : NSObject
@property (nonatomic, copy, nullable) NSString *privacy_policy_url;
@property (nonatomic, copy, nullable) NSString *terms_of_service_url;
@property (nonatomic, copy, nullable) NSString *users_tracking_usage_description;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/**
 * Map v1 → v2 (bảng delta 3 §7.2 + delta 1 §1.3). `platform` = nền tảng đang chạy ("ios" ở port này): field chung
 * của v2 lấy từ khối v1 của nền tảng đó — đúng khối port iOS cũ đang đọc (mainPlatform = ios).
 */
@interface FGConfigV1Mapper : NSObject

@property (class, nonatomic, readonly) NSString *PLATFORM_ANDROID; // "android"
@property (class, nonatomic, readonly) NSString *PLATFORM_IOS;     // "ios"
/// Tên group gán cho entry AdMob inter/appOpen dựng từ v1 (v1 không có group) — để AutoLoad đọc được cờ entry.
@property (class, nonatomic, readonly) NSString *V1_GROUP;         // "default"

/// fg_main_config v1 → FGMainConfig v2. configVersion gán = 2 (đã chuẩn hoá) để validator kiểm nội dung.
+ (FGMainConfig *)ToMain:(FGMainConfigV1 *)v1 platform:(NSString *)platform;

/**
 * Phần ads của main v1 → FGAdsConfig v2 (dùng khi thiếu fg_ads_config.json). Chỉ điền nền tảng `platform`.
 * MediationType 0 → ["max"], 1 → ["admob"], 2 → ["max","admob"] (primaryProvider=1 → ["admob","max"]).
 * Backfill KHÁC format (AdType ≠ slot) không biểu diễn được ở v2 → bỏ, thêm tên slot vào `droppedCrossFormat`.
 */
+ (FGAdsConfig *)ToAds:(FGMainConfigV1 *)v1
              platform:(NSString *)platform
    droppedCrossFormat:(nullable NSMutableArray<NSString *> *)droppedCrossFormat;

@end

NS_ASSUME_NONNULL_END
