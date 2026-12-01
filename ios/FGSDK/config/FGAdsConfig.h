//
//  FGAdsConfig.h — mirror KA/config/FGAdsConfig.kt (U:Config/FGAdsConfig.cs): schema `fg_ads_config.json`
//  (configVersion = 2) + bản đã index hoá FGAdsRuntimeConfig.
//
//  Property = key JSON verbatim, default = initializer C#; luật null/thiếu key/sai kiểu như Gson (FGConfigJson.h).
//  Object con nullable (JSON `null` tường minh → nil) nhưng mặc định có instance; mảng mặc định nil.
//  ⚠️ Hai key trùng từ khoá C/ObjC đổi tên property: `inline` → `inline_`, `id` → `id_` (key JSON giữ nguyên).
//  ⚠️ Mảng giữ JSON null bằng NSNull — bóc qua FGJsonItem() (FGConfigJson.h).
//  Nền tảng iOS: Pick / PlatformProviderNames lấy nhánh `ios` (C#: UNITY_IOS && !UNITY_EDITOR).
//
#pragma once
#import <Foundation/Foundation.h>
#import "FGConfigEnum.h"

#if !defined(__OBJC__)
#error "FGAdsConfig.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@class FGJsonContext;
@class FGProviderList, FGPlatformString, FGAdsBehavior, FGFormatSet, FGMaxUnits, FGAdmobUnits;
@class FGFormatBehavior, FGFullscreenFormat, FGBannerFormat, FGSimpleUnit, FGMaxFloorUnit;
@class FGPositionEntry, FGNativeEntry, FGNativeCustomEntry, FGNativeUnits;

/// Model có cặp giá trị android/ios — đầu vào của FGAdsRuntimeConfig.Pick (C# có 4 overload).
@protocol FGPlatformPickable <NSObject>
@property (nonatomic, copy, nullable) NSString *android;
@property (nonatomic, copy, nullable) NSString *ios;
@end

@interface FGAdsConfig : NSObject
@property (nonatomic, assign) NSInteger configVersion;                              // 0
/// Cổng tắt toàn bộ ads. Khác với việc tắt từng format.
@property (nonatomic, assign) BOOL enabled;                                         // YES
/// LỌC `providers` (không thay) ở các nước này — xem ProvidersFor. Phần tử: NSString | NSNull.
@property (nonatomic, copy, nullable) NSArray<NSString *> *maxOnlyCountries;        // nil
@property (nonatomic, strong, nullable) FGProviderList *providers;                  // new
/// MỘT key cho cả 2 nền tảng (AppLovin cấp theo account).
@property (nonatomic, copy, nullable) NSString *maxSdkKey;                          // @""
@property (nonatomic, strong, nullable) FGPlatformString *admobAppId;               // new
@property (nonatomic, strong, nullable) FGAdsBehavior *behavior;                    // new
@property (nonatomic, strong, nullable) FGFormatSet *formats;                       // new
@property (nonatomic, strong, nullable) FGMaxUnits *max;                            // new
@property (nonatomic, strong, nullable) FGAdmobUnits *admob;                        // new
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Danh sách provider CÓ THỨ TỰ theo nền tảng: "max" | "admob" | "native" (alias xem ParseProvider).
@interface FGProviderList : NSObject
@property (nonatomic, copy, nullable) NSArray<NSString *> *android;                 // NSString | NSNull
@property (nonatomic, copy, nullable) NSArray<NSString *> *ios;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Một giá trị khác nhau giữa 2 nền tảng. Rỗng = không cấu hình.
@interface FGPlatformString : NSObject <FGPlatformPickable>
@property (nonatomic, copy, nullable) NSString *android;
@property (nonatomic, copy, nullable) NSString *ios;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Chỉ AdMob đọc (U:Ads/Internal/FGAdsController.cs:212-219). `autoLoadOnReady` đã BỎ ở 4.0.0.
@interface FGAdsBehavior : NSObject
@property (nonatomic, assign) NSInteger retryBaseSeconds;                           // 4
@property (nonatomic, assign) NSInteger retryMaxSeconds;                            // 64
@property (nonatomic, assign) NSInteger retryMaxAttempts;                           // 6
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Hành vi chung mọi format, không chứa id — tắt ở đây là tắt ở MỌI provider.
@interface FGFormatBehavior : NSObject
@property (nonatomic, assign) BOOL enabled;                                         // NO
/// Công tắc TỔNG nạp sẵn của format; AND với cờ từng entry. Thiếu key = "không có ý kiến".
@property (nonatomic, assign) BOOL autoLoad;                                        // YES
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// interstitial / rewarded / appOpen.
@interface FGFullscreenFormat : FGFormatBehavior
/// Chỉ AdMob đọc — MAX luôn nạp lại sau OnAdHidden.
@property (nonatomic, assign) BOOL autoReloadAfterClose;                            // YES
@end

@interface FGBannerFormat : FGFormatBehavior
@property (nonatomic, assign) BOOL adaptive;                                        // NO
/// "top" | "bottom". nil → controller dùng "bottom" (U:Ads/Internal/FGAdsController.cs:152,229).
@property (nonatomic, copy, nullable) NSString *position;                           // nil
@end

@interface FGFormatSet : NSObject
@property (nonatomic, strong, nullable) FGFullscreenFormat *interstitial;
@property (nonatomic, strong, nullable) FGFullscreenFormat *rewarded;
@property (nonatomic, strong, nullable) FGFullscreenFormat *appOpen;
@property (nonatomic, strong, nullable) FGBannerFormat *banner;
@property (nonatomic, strong, nullable) FGFormatBehavior *mrec;
@property (nonatomic, strong, nullable) FGFormatBehavior *native;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Một ad unit cho cả format (MAX tự waterfall bên trong; AdMob rewarded/banner/mrec).
@interface FGSimpleUnit : NSObject <FGPlatformPickable>
@property (nonatomic, copy, nullable) NSString *android;
@property (nonatomic, copy, nullable) NSString *ios;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Tên tầng khi format KHÔNG chia tầng — cả provider lẫn tracking đọc.
@interface FGMaxFloors : NSObject
@property (class, nonatomic, readonly) NSString *All; // "all"
@end

/// Một tầng giá sàn MAX (chỉ interstitial / rewarded). Thứ tự trong mảng = thứ tự load (cao → thấp).
@interface FGMaxFloorUnit : NSObject <FGPlatformPickable>
/// Tên tầng — đi thẳng vào param tracking `floor`.
@property (nonatomic, copy, nullable) NSString *floor;
@property (nonatomic, copy, nullable) NSString *android;
@property (nonatomic, copy, nullable) NSString *ios;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

@interface FGMaxUnits : NSObject
@property (nonatomic, strong, nullable) FGSimpleUnit *interstitial;
@property (nonatomic, strong, nullable) FGSimpleUnit *rewarded;
@property (nonatomic, strong, nullable) FGSimpleUnit *banner;
@property (nonatomic, strong, nullable) FGSimpleUnit *mrec;
@property (nonatomic, strong, nullable) FGSimpleUnit *appOpen;
@property (nonatomic, copy, nullable) NSArray<FGMaxFloorUnit *> *interstitialFloors; // FGMaxFloorUnit | NSNull
@property (nonatomic, copy, nullable) NSArray<FGMaxFloorUnit *> *rewardedFloors;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Một ad unit AdMob mang MỘT tên group (inter / appOpen). `group` duy nhất trong một format.
@interface FGPositionEntry : NSObject <FGPlatformPickable>
@property (nonatomic, copy, nullable) NSString *group;
@property (nonatomic, assign) BOOL enabled;                                         // NO
@property (nonatomic, copy, nullable) NSString *android;
@property (nonatomic, copy, nullable) NSString *ios;
/// AND với formats.X.autoLoad.
@property (nonatomic, assign) BOOL autoLoad;                                        // YES
/// AND với formats.X.autoReloadAfterClose; nhiều entry chung id thì OR.
@property (nonatomic, assign) BOOL autoReloadAfterClose;                            // YES
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Một vị trí native (fullscreen đọc closeDelaySeconds/reloadAfterClose; inline đọc position/reloadSeconds).
@interface FGNativeEntry : NSObject
@property (nonatomic, copy, nullable) NSString *group;
@property (nonatomic, assign) BOOL enabled;                                         // NO
/// Default NO — khác hai họ kia (U:Config/FGAdsConfig.cs:339-353).
@property (nonatomic, assign) BOOL autoLoad;                                        // NO
@property (nonatomic, copy, nullable) NSString *layout;
@property (nonatomic, assign) NSInteger closeDelaySeconds;
@property (nonatomic, assign) BOOL reloadAfterClose;
@property (nonatomic, assign) BOOL closeOnClick;
@property (nonatomic, copy, nullable) NSArray<NSString *> *nextIds;                 // NSString | NSNull
@property (nonatomic, assign) NSInteger autoNextSeconds;
@property (nonatomic, assign) BOOL dimCloseButton;
/// Chỉ inline. "top" | "bottom" | "center".
@property (nonatomic, copy, nullable) NSString *position;
@property (nonatomic, assign) NSInteger reloadSeconds;
/// (0, 1] ⇒ heightMode fraction; trống ⇒ wrap.
@property (nonatomic, assign) float heightFraction;
@property (nonatomic, assign) BOOL reloadOnRotate;
@property (nonatomic, assign) BOOL collapsible;
@property (nonatomic, assign) BOOL expandOnActive;
@property (nonatomic, assign) NSInteger collapseDelaySeconds;
/// Key JSON `id` (AdMob only — native không có iOS nên chỉ một id). Đổi tên vì `id` là kiểu ObjC.
@property (nonatomic, copy, nullable) NSString *id_;
@property (nonatomic, readonly) BOOL UsesHeightFraction;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Một group native custom (port Kotlin Phase 29, không có ở Unity): app Android tự gắn ad vào layout (FGSDK.GetNativeAds).
/// iOS không có native — chỉ parse + validate + FG_TEST_ADS cho khớp Kotlin / C#.
@interface FGNativeCustomEntry : NSObject
@property (nonatomic, copy, nullable) NSString *group;
@property (nonatomic, assign) BOOL enabled;                                         // NO
/// Phần tử i = ad thứ i của group (tối đa FGNativeCustomEntryMaxIds, thừa thì bỏ).
@property (nonatomic, copy, nullable) NSArray<NSString *> *ids;                     // NSString | NSNull
/// "inline" | "fullscreen", trống = inline, so khớp chính xác.
@property (nonatomic, copy, nullable) NSString *format;
@property (nonatomic, assign) NSInteger reloadSeconds;                              // 0
@property (nonatomic, readonly) BOOL IsFullscreen;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

FOUNDATION_EXPORT const NSInteger FGNativeCustomEntryMaxIds;
FOUNDATION_EXPORT NSString *const FGNativeCustomFormatInline;
FOUNDATION_EXPORT NSString *const FGNativeCustomFormatFullscreen;

@interface FGNativeUnits : NSObject
@property (nonatomic, copy, nullable) NSArray<FGNativeEntry *> *fullscreen;         // FGNativeEntry | NSNull
/// Key JSON `inline` — đổi tên vì `inline` là từ khoá C/C++.
@property (nonatomic, copy, nullable) NSArray<FGNativeEntry *> *inline_;
/// Native app tự gắn vào layout (Android Kotlin, FGSDK.GetNativeAds) — port, không có ở Unity.
@property (nonatomic, copy, nullable) NSArray<FGNativeCustomEntry *> *custom;       // FGNativeCustomEntry | NSNull
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

/// Chỉ inter / appOpen / native chia group; rewarded / banner / mrec mỗi format một unit.
@interface FGAdmobUnits : NSObject
@property (nonatomic, strong, nullable) FGSimpleUnit *rewarded;
@property (nonatomic, strong, nullable) FGSimpleUnit *banner;
@property (nonatomic, strong, nullable) FGSimpleUnit *mrec;
@property (nonatomic, copy, nullable) NSArray<FGPositionEntry *> *interstitial;     // FGPositionEntry | NSNull
@property (nonatomic, copy, nullable) NSArray<FGPositionEntry *> *appOpen;
@property (nonatomic, strong, nullable) FGNativeUnits *native;
+ (instancetype)fromDict:(NSDictionary *)dict ctx:(FGJsonContext *)ctx;
@end

// ──────────────────────────────────────────────────────────────────────────

/// U:Config/FGAdsConfig.cs:479-485 — số thứ tự verbatim C#.
typedef NS_ENUM(NSInteger, FGAdProvider) {
    FGAdProviderUnknown = 0,
    FGAdProviderMax     = 1,
    FGAdProviderAdMob   = 2,
    FGAdProviderNative  = 3,
};

/// Kotlin `FGAdProvider.from(v)` — ngoài range → Unknown.
static inline FGAdProvider FGAdProviderFrom(NSInteger v) {
    switch (v) {
        case 1:  return FGAdProviderMax;
        case 2:  return FGAdProviderAdMob;
        case 3:  return FGAdProviderNative;
        default: return FGAdProviderUnknown;
    }
}

/// Tên enum C# (`provider.ToString()`).
static inline NSString *FGAdProviderName(FGAdProvider p) {
    switch (p) {
        case FGAdProviderUnknown: return @"Unknown";
        case FGAdProviderMax:     return @"Max";
        case FGAdProviderAdMob:   return @"AdMob";
        case FGAdProviderNative:  return @"Native";
    }
    return [NSString stringWithFormat:@"%ld", (long)p];
}

/// Kết quả phân giải (format, group) → ad unit. Tầng ads nhận cái này, không đọc config nữa.
@interface FGResolvedUnit : NSObject
@property (nonatomic, assign) FGAdProvider Provider;
@property (nonatomic, assign) FGAdFormat Format;
/// Group game truyền vào (đã khớp), hoặc group của entry fallback.
@property (nonatomic, copy, nullable) NSString *Group;
@property (nonatomic, copy, nullable) NSString *AdUnitId;
/// YES khi group truyền vào không khớp entry nào và đã rơi về entry đầu tiên.
@property (nonatomic, assign) BOOL IsFallback;
/// Chỉ có giá trị với native.
@property (nonatomic, strong, nullable) FGNativeEntry *NativeEntry;
/// = AdUnitId không rỗng.
@property (nonatomic, readonly) BOOL IsValid;
- (instancetype)initWithProvider:(FGAdProvider)provider
                          format:(FGAdFormat)format
                           group:(nullable NSString *)group NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
// -description = toString C#: "Max/Interstitial group='g' unit='id' (fallback)".
@end

/// Một tầng MAX đã phân giải theo nền tảng.
@interface FGMaxResolvedFloor : NSObject
@property (nonatomic, copy, readonly) NSString *Floor;
@property (nonatomic, copy, readonly) NSString *AdUnitId;
- (instancetype)initWithFloor:(NSString *)floor adUnitId:(NSString *)adUnitId NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
// -description = toString C#: "floor:id".
@end

/**
 * U:Config/FGAdsConfig.cs:531-1000 — bản đã index hoá của FGAdsConfig: chọn sẵn giá trị theo nền tảng (**ios**),
 * đổ mảng entry vào map, lọc providers theo country. Port nguyên văn thuật toán (= KA FGAdsRuntimeConfig).
 * `testAds` mặc định = cờ build FG_TEST_ADS (QD12, ⇔ `#if FG_TEST_ADS`).
 */
@interface FGAdsRuntimeConfig : NSObject

@property (nonatomic, strong, readonly) FGAdsConfig *Raw;

/// Thứ tự thử provider của NỀN TẢNG hiện tại, chưa lọc country. Phần tử = @(FGAdProvider).
@property (nonatomic, copy, readonly) NSArray<NSNumber *> *Providers;

- (instancetype)initWithRaw:(nullable FGAdsConfig *)raw;
- (instancetype)initWithRaw:(nullable FGAdsConfig *)raw testAds:(BOOL)testAds NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

// ─── Provider ───
/// Bản sao Providers sau khi lọc country. Max-only → chỉ giữ Max (có thể rỗng — nơi gọi tự log). cc nil/rỗng → không lọc.
- (NSMutableArray<NSNumber *> *)ProvidersFor:(nullable NSString *)countryCode;
- (BOOL)IsMaxOnlyCountry:(nullable NSString *)countryCode;

// ─── Format behavior ───
- (nullable FGFormatBehavior *)BehaviorOf:(FGAdFormat)format;
- (BOOL)IsFormatEnabled:(FGAdFormat)format;
/// Khối full màn của format, hoặc nil nếu không phải inter / rewarded / appOpen.
- (nullable FGFullscreenFormat *)FullscreenOf:(FGAdFormat)format;
@property (nonatomic, readonly) BOOL AdaptiveBanner;
/// Vị trí banner chung mọi provider; nil nếu không khai (nơi gọi dùng "bottom").
@property (nonatomic, readonly, nullable) NSString *BannerPosition;
/// Có nạp sẵn group này không — cờ format AND cờ entry (tra theo group).
- (BOOL)AutoLoad:(FGAdFormat)format group:(nullable NSString *)group;
/// Có nạp lại `adUnitId` sau khi ad full màn đóng không — cờ format AND (OR các entry trùng id).
- (BOOL)AutoReloadAfterClose:(FGAdFormat)format adUnitId:(nullable NSString *)adUnitId;

// ─── Resolve ───
/// (provider, format, group) → ad unit. Group không khớp → entry đầu, IsFallback = YES. Max bỏ qua group.
- (FGResolvedUnit *)Resolve:(FGAdProvider)provider format:(FGAdFormat)format group:(nullable NSString *)group;
/// Tầng MAX theo thứ tự khai (chỉ inter/rewarded). Tầng thiếu id ở nền tảng hiện tại bị LOẠI; tên rỗng → "all".
- (NSMutableArray<FGMaxResolvedFloor *> *)MaxFloorsOf:(FGAdFormat)format;
/// Group ĐẦU TIÊN đang bật của inter / appOpen AdMob, hoặc nil. (Runtime Unity 4.1.0 không gọi.)
- (nullable NSString *)FirstGroupOf:(FGAdFormat)format;
/// Mọi group AdMob đang bật của format, theo thứ tự trong file. Rỗng với format không chia group.
- (NSArray<FGPositionEntry *> *)AdmobEntries:(FGAdFormat)format;
/// Mọi entry native đang bật.
- (NSArray<FGNativeEntry *> *)NativeEntries:(FGAdFormat)format;

// ─── Static ───
/// iOS lấy nhánh `ios` (nil → rỗng). Phần tử: NSString | NSNull.
+ (NSArray<NSString *> *)PlatformProviderNames:(nullable FGProviderList *)list;
/// Trim + lowercase; alias verbatim. Tên lạ → Unknown (validator Block).
+ (FGAdProvider)ParseProvider:(nullable NSString *)name;
/// C# Pick(...) 4 overload — iOS trả `.ios`.
+ (nullable NSString *)Pick:(nullable id<FGPlatformPickable>)v;

@end

NS_ASSUME_NONNULL_END
