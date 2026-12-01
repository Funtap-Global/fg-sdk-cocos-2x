//
//  FGAdmobError.mm — mirror KA/ads/admob/FGAdmobError.kt (spec §8).
//
#import "FGAdmobError.h"

@implementation FGAdmobError

// U:…/FGAdmobAdsProvider.cs:175-184 — map theo SỐ (GADErrorCode iOS đánh số khác — GIỮ, quirk ghi ở header).
+ (NSString *)mapToReason:(NSInteger)code {
    switch (code) {
        case 3:  return @"no_fill";
        case 2:  return @"network";
        case 1:  return @"config";
        default: return @"unknown";
    }
}

@end
