//
//  FGConfigEnum.h — mirror KA/config/FGConfigEnum.kt (U:Config/FGConfigEnum.cs): định dạng quảng cáo.
//  Số thứ tự verbatim C#: 0–4 có từ v1, hai mục native thêm ở cuối. Enum v1 FGAdsNetworkType /
//  FGAdsMediationProvider / FGBackfillAdType đã BỎ ở 4.x (thay bằng `providers` có thứ tự).
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGConfigEnum.h là ObjC++ — chỉ include từ file .mm"
#endif

typedef NS_ENUM(NSInteger, FGAdFormat) {
    FGAdFormatInterstitial     = 0,
    FGAdFormatRewarded         = 1,
    FGAdFormatBanner           = 2,
    FGAdFormatAppOpen          = 3,
    FGAdFormatMRec             = 4,
    FGAdFormatNativeFullscreen = 5, // native full màn — thay inter / appOpen
    FGAdFormatNativeInline     = 6, // native inline — thay banner / mrec
};

/// Kotlin `FGAdFormat.from(v)` — ngoài range fallback Interstitial.
static inline FGAdFormat FGAdFormatFrom(NSInteger v) {
    switch (v) {
        case 1:  return FGAdFormatRewarded;
        case 2:  return FGAdFormatBanner;
        case 3:  return FGAdFormatAppOpen;
        case 4:  return FGAdFormatMRec;
        case 5:  return FGAdFormatNativeFullscreen;
        case 6:  return FGAdFormatNativeInline;
        default: return FGAdFormatInterstitial;
    }
}

/// Tên enum C# (`format.ToString()`) — dùng trong message validator và toString FGResolvedUnit.
static inline NSString *FGAdFormatName(FGAdFormat f) {
    switch (f) {
        case FGAdFormatInterstitial:     return @"Interstitial";
        case FGAdFormatRewarded:         return @"Rewarded";
        case FGAdFormatBanner:           return @"Banner";
        case FGAdFormatAppOpen:          return @"AppOpen";
        case FGAdFormatMRec:             return @"MRec";
        case FGAdFormatNativeFullscreen: return @"NativeFullscreen";
        case FGAdFormatNativeInline:     return @"NativeInline";
    }
    return [NSString stringWithFormat:@"%ld", (long)f]; // C# in số khi giá trị ngoài enum
}
