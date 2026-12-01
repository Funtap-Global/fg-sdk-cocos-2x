//
//  FGAdsController.h — U:Ads/Internal/FGAdsController.cs (4.1.0), mirror KA/ads/FGAdsController.kt: bootstrap ads.
//  Ads phụ thuộc THỜI ĐIỂM consent (ConsentInitComplete), không phụ thuộc kết quả consent và không phụ thuộc tracking.
//  Mọi nhánh không dựng được waterfall đều `SetReady(Ads)` để SDK không phải chờ timeout 20s.
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGAdsController.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGAdsController : NSObject

/// FGSDKIOS initSDK gọi 1 lần (⇔ Awake): subscribe ConsentInitComplete.
+ (void)register;

/// ⇔ C# `Initialize()` — chạy 1 lần/phiên (guard `_initialized`). (Chữ hoa: KHÁC selector `+initialize` của runtime.)
+ (void)Initialize;

@end

NS_ASSUME_NONNULL_END
