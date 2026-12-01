//
//  FGMaxAdsProvider.h — port từng dòng U:Ads/Providers/Max/FGMaxAdsProvider.cs (4.1.0), mirror 1:1
//  KA/ads/max/FGMaxAdsProvider.kt. `MaxSdk`/`MaxSdkCallbacks` của Unity ⇔ @protocol IFGMaxSdk (bản thật FGMaxSdkIOS trên
//  AppLovinSDK 13.6.0). Thứ tự câu lệnh, log, tên event/param, thời điểm reset state giữ y C#.
//
//  Điểm chính 4.1.0:
//   - Waterfall tầng giá sàn inter/rewarded: `Load*` là điểm vào duy nhất (index về 0); fail tầng trên → xuống tầng dưới
//     NGAY, rơi hết tầng mới retry 8 lần 2·2ⁿ giây (retry lại từ tầng đầu). Show tầng CAO nhất đang có hàng.
//   - Bỏ qua `adUnitId` orchestrator đưa xuống (id lấy từ FGMaxAdUnits); không tự nạp sẵn; không tự hiện banner.
//   - `play_mode`/`level` của event = state DÙNG CHUNG cả provider (mọi Show* ghi đè) và được ghi THẲNG vào dict params
//     game truyền (Q24). `location` mặc định "first", về nil ở các nhánh C# reset.
//   - Event Firebase có `floor` (tầng của chính adUnitId event) + `ad_unit_id`; `reason` thành công = "success".
//   - `userIdentifier = FGIdentity.UserId` trước init; tắt log MAX khi Info.plist `DISABLE_SDK_DEBUGGER`; First eCPM;
//     AF `ad_type` AppOpen = "AppOpen"; KHÔNG Firebase `ad_click` (QD5a).
//
//  Quirk Unity 4.1.0 (giữ 100%): Q5, Q11, Q12, Q14, Q15, Q22, Q24, callback inter/rewarded single-slot (§16-2).
//
#pragma once
#import <Foundation/Foundation.h>
#import "../IFGAdsProvider.h"

NS_ASSUME_NONNULL_BEGIN

@class FGMaxAdUnits;

@interface FGMaxAdsProvider : NSObject <IFGAdsProvider, IFGCountryCodeSource>

/// Country geo-detect của MAX (`ALSdkConfiguration.countryCode` ⇔ Unity `MaxSdk.CountryCode`). nil tới khi init xong.
@property (nonatomic, copy, readonly, nullable) NSString *CountryCode;

- (instancetype)initWithUnits:(FGMaxAdUnits *)units NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
