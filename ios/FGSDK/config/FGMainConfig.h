//
//  FGMainConfig.h — mirror KA/config/FGMainConfig.kt (U:Config/FGMainConfig.cs): schema `fg_main_config.json` v2
//  (configVersion = 2). Key JSON camelCase verbatim, default = initializer C#; luật null/thiếu key/sai kiểu như Gson
//  (FGConfigJson.h). Không còn khối android/ios song sinh: chỉ packageName tách theo nền tảng. `enabledPackages` BỎ
//  ở 4.0.0 — server cũ còn gửi thì bỏ qua im lặng. FGPlatformString khai ở FGAdsConfig.h (C# cũng khai ở FGAdsConfig.cs).
//  Khối `facebook` (web tool vẫn sinh) không còn property: Facebook đã gỡ khỏi SDK (2026-10-08) — key không đọc tới
//  nên bỏ qua im lặng, kể cả khi sai kiểu.
//
#pragma once
#import <Foundation/Foundation.h>
#import "FGAdsConfig.h"

#if !defined(__OBJC__)
#error "FGMainConfig.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@class FGJsonContext;
@class FGAppConfig, FGPrivacyConfig, FGAppsflyerConfig;

@interface FGMainConfig : NSObject
/// Phải = FGConfigValidator.ExpectedVersion (2). File v1 được FGConfigController map sang model này (QD2).
@property (nonatomic, assign) NSInteger configVersion;                              // 0
@property (nonatomic, copy, nullable) NSArray<NSString *> *testDevices;             // nil; NSString | NSNull
@property (nonatomic, strong, nullable) FGAppConfig *app;                           // new
@property (nonatomic, strong, nullable) FGPrivacyConfig *privacy;                   // new
@property (nonatomic, strong, nullable) FGAppsflyerConfig *appsflyer;               // new
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

@interface FGAppConfig : NSObject
@property (nonatomic, copy, nullable) NSString *baseApiDomain;
@property (nonatomic, copy, nullable) NSString *appKey;
@property (nonatomic, copy, nullable) NSString *gameCode;
@property (nonatomic, strong, nullable) FGPlatformString *packageName;              // new
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

@interface FGPrivacyConfig : NSObject
@property (nonatomic, copy, nullable) NSString *privacyPolicyUrl;
@property (nonatomic, copy, nullable) NSString *termsOfServiceUrl;
@property (nonatomic, copy, nullable) NSString *trackingUsageDescription;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

@interface FGAppsflyerConfig : NSObject
@property (nonatomic, copy, nullable) NSString *devKey;
@property (nonatomic, copy, nullable) NSString *iosAppId;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

NS_ASSUME_NONNULL_END
