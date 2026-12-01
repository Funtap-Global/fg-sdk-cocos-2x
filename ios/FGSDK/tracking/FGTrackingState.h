//
//  FGTrackingState.h — U:Analytics/Tracking/Core/FGTrackingState.cs (mirror KA/tracking/FGTrackingState.kt).
//  Disabled/Failed khai báo nhưng Unity không dùng.
//
#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, FGTrackingState) {
    FGTrackingStateNotInitialized = 0,
    FGTrackingStateInitializing   = 1,
    FGTrackingStateReady          = 2,
    FGTrackingStateDisabled       = 3,
    FGTrackingStateFailed         = 4,
};
