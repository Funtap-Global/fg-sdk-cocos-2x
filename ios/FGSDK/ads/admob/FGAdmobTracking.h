//
//  FGAdmobTracking.h — tracking AdMob verbatim, mirror KA/ads/admob/FGAdmobTracking.kt
//  (U:Ads/Providers/Admob/FGAdmobAdsProvider.cs:188-288 — `LogAdRequest` / `LogAdDisplay` / `LogAdCompleted` / `LogRevenue`).
//  Tên event, key, kiểu y Unity: `level`/`value` double, `request_count` số nguyên, `success` chuỗi "true"/"false",
//  `reason` lowercase (nil → "unknown"). C# null → NSNull (Firebase bỏ key như `kvp.Value != null`). Event `ad_*` CHỈ
//  Firebase; không có `ad_click` (QD5a). Thay FGAdEventLogger cho AdMob (logger đó để riêng MAX).
//  Không phụ thuộc GMA — provider truyền micros đã đổi sẵn.
//
#pragma once
#import <Foundation/Foundation.h>
#import "../../util/FGSDKDefines.h"

NS_ASSUME_NONNULL_BEGIN

@interface FGAdmobTracking : NSObject

/// `ad_network` / AF monetization network của AdMob.
@property (class, nonatomic, readonly) NSString *Network; // "google_admob"

/// U:249 — Quirk Unity 4.1.0 (giữ 100%, Q1): `adValue.Value / 1000000f` chia FLOAT rồi nới sang double.
+ (double)Revenue:(int64_t)valueMicros;

/// U:188-207.
+ (NSMutableDictionary<NSString *, id> *)AdRequestParams:(nullable NSString *)playMode
                                                   level:(double)level
                                                adUnitId:(nullable NSString *)adUnitId
                                                adFormat:(NSString *)adFormat
                                                location:(nullable NSString *)location
                                                 success:(BOOL)success
                                                  reason:(nullable NSString *)reason
                                                   value:(double)value
                                            requestCount:(NSInteger)requestCount;

/// U:209-226.
+ (NSMutableDictionary<NSString *, id> *)AdDisplayParams:(nullable NSString *)playMode
                                                   level:(double)level
                                                adUnitId:(nullable NSString *)adUnitId
                                                adFormat:(NSString *)adFormat
                                                location:(nullable NSString *)location
                                                 success:(BOOL)success
                                                  reason:(nullable NSString *)reason
                                                   value:(double)value;

/// U:228-243 — không có `reason`.
+ (NSMutableDictionary<NSString *, id> *)AdCompletedParams:(nullable NSString *)playMode
                                                     level:(double)level
                                                  adUnitId:(nullable NSString *)adUnitId
                                                  adFormat:(NSString *)adFormat
                                                  location:(nullable NSString *)location
                                                   success:(BOOL)success
                                                     value:(double)value;

/// U:253-262 — dict `ad_impression`, dùng tiếp (thêm `location` + params) cho `ad_revenue_sdk`.
+ (NSMutableDictionary<NSString *, id> *)ImpressionParams:(nullable NSString *)adUnitId
                                                 adFormat:(NSString *)adFormat
                                                  revenue:(double)revenue
                                                 currency:(nullable NSString *)currency;

/// `FGSDK.Instance.LogEvent(name, param, ProviderType.Firebase)`.
+ (void)LogFirebase:(NSString *)eventName params:(FGParams)param;

/// U:267-268 `AppsFlyer.sendEvent(afEventName, null)` — qua router tracking (xem .mm).
+ (void)SendAppsFlyer:(NSString *)afEventName;

/// U:270-277 `AppsFlyer.logAdRevenue(AFAdRevenueData("google_admob", GoogleAdMob, currency, revenue), {ad_type, ad_unit})`.
+ (void)LogAdRevenue:(nullable NSString *)adUnitId
            afAdType:(NSString *)afAdType
            currency:(nullable NSString *)currency
             revenue:(double)revenue;

@end

NS_ASSUME_NONNULL_END
