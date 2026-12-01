//
//  FGMaxError.mm — mirror KA/ads/max/FGMaxError.kt, nhánh iOS của C#.
//  Mã lấy theo `MaxSdkBase.ErrorCode` (U:Assets/MaxSdk/Scripts/MaxSdkBase.cs:320-400) thay vì `MAErrorCode`: header
//  AppLovinSDK 13.6.0 không có -26 / -27 / -4205.
//
#import "FGMaxError.h"
#import "FGMaxSdk.h"

static const NSInteger kUnspecified = -1;
static const NSInteger kNoFill = 204;
static const NSInteger kAdLoadFailed = -5001;
static const NSInteger kAdDisplayFailed = -4205;
static const NSInteger kNetworkError = -1000;
static const NSInteger kNetworkTimeout = -1001;
static const NSInteger kNoNetwork = -1009;
static const NSInteger kFullscreenAdAlreadyShowing = -23;
static const NSInteger kFullscreenAdNotReady = -24;
static const NSInteger kFullscreenAdInvalidViewController = -25; // #if UNITY_IOS
static const NSInteger kFullscreenAdAlreadyLoading = -26;
static const NSInteger kFullscreenAdLoadWhileShowing = -27;
static const NSInteger kInvalidAdUnitId = -5603;

@implementation FGMaxError

+ (NSString *)ClassifyAdError:(FGMaxErrorInfo *)errorInfo {
    if (errorInfo == nil) return @"unknown";
    switch (errorInfo.Code) {
        case kNoFill:
            return @"no_fill";
        case kNetworkTimeout:
            return @"timeout";
        case kNetworkError:
        case kNoNetwork:
            return @"network";
        case kInvalidAdUnitId:
        case kFullscreenAdInvalidViewController:
            return @"config";
        default:
            return @"unknown";
    }
}

+ (NSString *)ClassifyDisplayError:(FGMaxErrorInfo *)errorInfo {
    if (errorInfo == nil) return @"unknown";
    switch (errorInfo.Code) {
        case kFullscreenAdNotReady:
            return @"not_ready";
        case kFullscreenAdAlreadyShowing:
            return @"already_used";
        case kAdDisplayFailed:
            return @"render_error";
        case kNetworkError:
        case kNetworkTimeout:
        case kNoNetwork:
            return @"network";
        case kFullscreenAdInvalidViewController:
        case kFullscreenAdLoadWhileShowing:
            return @"invalid_state";
        default:
            return @"unknown";
    }
}

+ (NSString *)CodeName:(FGMaxErrorInfo *)errorInfo {
    if (errorInfo == nil) return @"";
    switch (errorInfo.Code) {
        case kUnspecified: return @"Unspecified";
        case kNoFill: return @"NoFill";
        case kAdLoadFailed: return @"AdLoadFailed";
        case kAdDisplayFailed: return @"AdDisplayFailed";
        case kNetworkError: return @"NetworkError";
        case kNetworkTimeout: return @"NetworkTimeout";
        case kNoNetwork: return @"NoNetwork";
        case kFullscreenAdAlreadyShowing: return @"FullscreenAdAlreadyShowing";
        case kFullscreenAdNotReady: return @"FullscreenAdNotReady";
        case kFullscreenAdInvalidViewController: return @"FullscreenAdInvalidViewController";
        case kFullscreenAdAlreadyLoading: return @"FullscreenAdAlreadyLoading";
        case kFullscreenAdLoadWhileShowing: return @"FullscreenAdLoadWhileShowing";
        case kInvalidAdUnitId: return @"InvalidAdUnitId";
        default: return [NSString stringWithFormat:@"%ld", (long)errorInfo.Code];
    }
}

@end
