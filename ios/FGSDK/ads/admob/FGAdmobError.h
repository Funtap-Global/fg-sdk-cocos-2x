//
//  FGAdmobError.h — mirror KA/ads/admob/FGAdmobError.kt (spec §8): `MapAdMobErrorToReason(code)` (load & display).
//  Giá trị verbatim: 3→no_fill, 2→network, 1→config, default(gồm 0/-1)→unknown. reason luôn lowercase.
//  Quirk Unity 4.1.0 (giữ 100%, U:Ads/Providers/Admob/FGAdmobAdsProvider.cs:175-184): Unity iOS đưa thẳng `NSError.code`
//  (GADErrorCode) vào cùng hàm map theo SỐ → iOS NoFill(1)→"config", NetworkError(2)→"network", ServerError(3)→"no_fill",
//  lỗi present (GADPresentationErrorCode 15+)→"unknown". Không "sửa" theo nghĩa.
//  (FGAdmobConfig / FGAdmobAdUnit / FGAdmobConfigBuilder phẳng kiểu v1 đã bỏ ở 18.E — thay bằng FGAdmobProviderOptions
//  + adUnitId từ orchestrator.)
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGAdmobError : NSObject

+ (NSString *)mapToReason:(NSInteger)code;

@end

NS_ASSUME_NONNULL_END
