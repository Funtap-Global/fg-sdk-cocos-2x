//
//  FGAppsFlyerTrackingService.h — U:Analytics/Tracking/Providers/AppsFlyer/FGAppsFlyerTrackingService.cs 4.1.0 (mirror
//  KA/tracking/appsflyer/FGAppsFlyerTrackingService.kt). Chỉ thư mục appsflyer/ import AppsFlyerLib/PurchaseConnector
//  (import trong .mm). Singleton như Unity (`FGMonoAutoSingleton`).
//  SetUserProperties = no-op (Unity comment hết). FCM uninstall token là nhánh `UNITY_ANDROID` → iOS KHÔNG có (AF iOS đo
//  gỡ cài đặt qua APNs; port iOS không kèm Firebase Messaging).
//
#pragma once
#import <Foundation/Foundation.h>
#import "../IFGTrackingService.h"

#if !defined(__OBJC__)
#error "FGAppsFlyerTrackingService.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGAppsFlyerTrackingService : NSObject <IFGTrackingService>

@property (class, nonatomic, readonly) FGAppsFlyerTrackingService *Instance;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/**
 * U:…:380-415 — log → `FGAttribution Resolve` (PHẢI trên main) → SetUserProperties ĐỦ 5 key (thiếu key → "", giá trị
 * null giữ null → Firebase ghi ""). Tên key lệch nguồn giữ verbatim: adgroup → ad_group, adset → ad_set.
 */
+ (void)HandleConversionData:(nullable NSDictionary *)conversionData;

/// `kv.Value?.ToString() ?? ""` — AppsFlyer nhận mọi giá trị dạng chuỗi (QD4: sửa lệch port giữ kiểu số).
+ (NSDictionary<NSString *, NSString *> *)ToStringParams:(FGParams _Nullable)parameters;

@end

NS_ASSUME_NONNULL_END
