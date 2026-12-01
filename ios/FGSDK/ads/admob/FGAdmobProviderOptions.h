//
//  FGAdmobProviderOptions.h — U:Ads/Providers/Admob/FGAdmobProviderOptions.cs (4.1.0), mirror
//  KA/ads/admob/FGAdmobProviderOptions.kt: những gì AdMob provider cần ngoài ad unit id. Cố ý KHÔNG chứa ad unit nào:
//  provider nhận id qua tham số mỗi lời gọi (một format có thể có nhiều unit theo group).
//  Dựng ở FGAdsController (BuildAdmobOptions).
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Hỏi lại config theo AD UNIT ID vừa đóng (cờ nằm ở tầng entry nên mỗi group tự tắt được).
typedef BOOL (^FGAdmobAutoReloadPredicate)(NSString *adUnitId);

@interface FGAdmobProviderOptions : NSObject

/// `admobAppId.ios` — provider không dùng (GMA đọc `GADApplicationIdentifier` trong Info.plist), giữ cho đủ hợp đồng.
@property (nonatomic, copy, nullable) NSString *AppId;

// Backoff gắn với TỪNG ad unit: một unit no-fill không kéo backoff của unit khác cùng format.
@property (nonatomic, assign) NSInteger RetryBaseSeconds;  // 4
@property (nonatomic, assign) NSInteger RetryMaxSeconds;   // 64
@property (nonatomic, assign) NSInteger RetryMaxAttempts;  // 6

// Tự nạp lại sau khi ad full màn đóng / show lỗi. Mặc định luôn YES.
@property (nonatomic, copy) FGAdmobAutoReloadPredicate AutoReloadInterstitial;
@property (nonatomic, copy) FGAdmobAutoReloadPredicate AutoReloadRewarded;
@property (nonatomic, copy) FGAdmobAutoReloadPredicate AutoReloadAppOpen;

@property (nonatomic, assign) BOOL AdaptiveBanner;         // YES
@property (nonatomic, copy) NSString *BannerPosition;      // "bottom"
/// Không đọc config: vị trí tạm giữa lúc tạo view và lời gọi Show/Update đầu tiên.
@property (nonatomic, copy) NSString *MRecPosition;        // "center"

/// YES khi AdMob không đứng đầu `providers`: KHÔNG bắn ApplovinInitComplete / SetReady(Ads), vẫn bắn OnInitialized.
@property (nonatomic, assign) BOOL IsBackfill;             // NO

@end

NS_ASSUME_NONNULL_END
