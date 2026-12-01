//
//  FGAttribution.h — U:Public/Common/FGAttribution.cs (mirror KA/identity/FGAttribution.kt): nguồn user (organic /
//  campaign UA) từ conversion data AppsFlyer, lưu PlayerPrefs (NSUserDefaults standard, key verbatim không prefix).
//  Provider AppsFlyer gọi `Resolve` trong onConversionDataSuccess (U:…/FGAppsFlyerTrackingService.cs:404) — PHẢI gọi
//  trên main thread (Unity nhận callback AF qua UnitySendMessage).
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// U:Public/Common/FGAttribution.cs:6-11 — số verbatim (bridge gửi int, wrapper map sang chuỗi).
typedef NS_ENUM(NSInteger, FGUserSource) {
    FGUserSourceUnknown  = 0,
    FGUserSourceOrganic  = 1,
    FGUserSourceCampaign = 2,
};

/// Kotlin `FGUserSource.from(v)` — số ngoài 0..2 → Unknown.
static inline FGUserSource FGUserSourceFrom(NSInteger v) {
    switch (v) {
        case 1:  return FGUserSourceOrganic;
        case 2:  return FGUserSourceCampaign;
        default: return FGUserSourceUnknown;
    }
}

/// Tên enum C# (log).
static inline NSString *FGUserSourceName(FGUserSource s) {
    switch (s) {
        case FGUserSourceOrganic:  return @"Organic";
        case FGUserSourceCampaign: return @"Campaign";
        default:                   return @"Unknown";
    }
}

@interface FGAttribution : NSObject

@property (class, nonatomic, readonly) FGUserSource Source;
@property (class, nonatomic, readonly) NSString *MediaSource; // mặc định ""
@property (class, nonatomic, readonly) NSString *Campaign;    // mặc định ""

/**
 * Quirk Unity 4.1.0 (giữ 100%, ⚠️6): `af_status` rỗng/lạ → Unknown, không ghi gì; lần mở sau chỉ được nâng
 * Unknown → Campaign (không hạ xuống Organic); `isFirstLaunch` = YES luôn ghi đè (kể cả Campaign → Organic);
 * FGPublicEvent::Attribution::OnUserSourceResolved chỉ bắn khi có ghi → phiên sau thường không bắn, game đọc getter.
 */
+ (void)Resolve:(nullable NSString *)afStatus
  isFirstLaunch:(BOOL)isFirstLaunch
    mediaSource:(nullable NSString *)mediaSource
       campaign:(nullable NSString *)campaign;

/**
 * Helper cho provider AppsFlyer — port `ReadBool` (U:…/FGAppsFlyerTrackingService.cs:417-425) để đọc `is_first_launch`
 * từ conversion data native: CFBoolean dùng thẳng; khác → chuỗi kiểu `bool.TryParse` ("true"/"false", bỏ hoa thường +
 * khoảng trắng); NSNumber số (1/0) → NO như Unity (JSON số không TryParse được); thiếu / NSNull → NO.
 */
+ (BOOL)ReadBool:(nullable NSDictionary *)data key:(NSString *)key;

@end

NS_ASSUME_NONNULL_END
