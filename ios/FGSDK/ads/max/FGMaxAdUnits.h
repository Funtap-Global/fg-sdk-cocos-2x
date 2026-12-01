//
//  FGMaxAdUnits.h — U:Ads/Providers/Max/FGMaxAdUnits.cs (4.1.0), mirror KA/ads/max/FGMaxAdUnits.kt: ad unit MAX đã
//  phân giải theo nền tảng (FGAdsController BuildMaxUnits đổ vào). Hình dạng riêng của MAX, không phải schema JSON:
//  provider MAX không cần biết file config.
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Một tầng giá sàn đã phân giải: tên tầng (đi vào param `floor`) + ad unit id.
@interface FGMaxFloor : NSObject
@property (nonatomic, copy) NSString *Name; // "all"
@property (nonatomic, copy) NSString *Id;   // ""
- (instancetype)initWithName:(NSString *)name Id:(NSString *)adUnitId NS_DESIGNATED_INITIALIZER;
- (instancetype)init; // Name = "all", Id = ""
@end

/// Một ad unit của MAX.
@interface FGMaxAdUnit : NSObject
/// Unit "phẳng"; format có tầng thì là id của tầng đầu (chỉ để log). Đường chạy thật đọc Floors.
@property (nonatomic, copy) NSString *Id;   // ""
@property (nonatomic, assign) BOOL Enabled; // NO
/// Cao → thấp = thứ tự thử load. Luôn ≥1 phần tử khi có id (không chia tầng → một tầng "all").
@property (nonatomic, strong, readonly) NSMutableArray<FGMaxFloor *> *Floors;
/// 0 khi unit không có id hợp lệ.
@property (nonatomic, readonly) NSInteger FloorCount;
/// Chỉ dùng cho log.
@property (nonatomic, readonly) BOOL IsTiered;
- (nullable FGMaxFloor *)FloorAt:(NSInteger)index;
/// Tên tầng của id, hoặc nil nếu id không thuộc unit này (để nơi gọi phân biệt với "all").
- (nullable NSString *)FloorNameOf:(nullable NSString *)adUnitId;
@end

/**
 * Không có IsAutoLoad: nạp sẵn do orchestrator điều khiển một chỗ cho mọi provider.
 * `SdkKey` = `maxSdkKey` của config (Unity bake vào AppLovinSettings; native truyền lúc initialize).
 */
@interface FGMaxAdUnits : NSObject
@property (nonatomic, copy, nullable) NSString *SdkKey;   // ""
/// formats.banner.adaptive — MAX phải biết trước khi tạo banner.
@property (nonatomic, assign) BOOL AdaptiveBanner;         // YES
/// formats.banner.position — "top" | "bottom".
@property (nonatomic, copy) NSString *BannerPosition;      // "bottom"
@property (nonatomic, strong) FGMaxAdUnit *Interstitial;
@property (nonatomic, strong) FGMaxAdUnit *Rewarded;
@property (nonatomic, strong) FGMaxAdUnit *Banner;
@property (nonatomic, strong) FGMaxAdUnit *AppOpen;
@property (nonatomic, strong) FGMaxAdUnit *MRec;
/// Tên tầng của một ad unit id bất kỳ, hoặc "all" nếu id không thuộc format có chia tầng.
- (NSString *)FloorOf:(nullable NSString *)adUnitId;
@end

NS_ASSUME_NONNULL_END
