//
//  FGAdsState.h — U:Ads/Core/FGAdsState.cs (mirror KA/ads/FGAdsState.kt). Số thứ tự verbatim.
//  `Failed` khai nhưng orchestrator 4.1.0 không dùng.
//
#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, FGAdsState) {
    FGAdsStateNotInitialized = 0,
    FGAdsStateInitializing   = 1,
    FGAdsStateReady          = 2,
    FGAdsStateDisabled       = 3,
    FGAdsStateFailed         = 4,
};
