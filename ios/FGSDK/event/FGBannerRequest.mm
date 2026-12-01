//
//  FGBannerRequest.mm — mirror KA/event/FGBannerRequest.kt.
//
#import "FGBannerRequest.h"

static FGBannerIntent gIntent = FGBannerIntentNone;
static NSString *gPlacement = @"auto_show";
static NSString *gPlayMode = nil;
static double gLevel = 0.0;
static FGParams gParameters = nil;

@implementation FGBannerRequest

+ (FGBannerIntent)Intent { return gIntent; }
+ (NSString *)Placement { return gPlacement; }
+ (NSString *)PlayMode { return gPlayMode; }
+ (double)Level { return gLevel; }
+ (FGParams)Parameters { return gParameters; }

+ (void)Show:(NSString *)placement
    playMode:(NSString *)playMode
       level:(double)level
  parameters:(FGParams)parameters {
    gIntent = FGBannerIntentShow;
    gPlacement = placement ?: @"";
    gPlayMode = playMode;
    gLevel = level;
    gParameters = parameters;
}

+ (void)Hide {
    gIntent = FGBannerIntentHide;
}

+ (void)Reset {
    gIntent = FGBannerIntentNone;
    gPlacement = @"auto_show";
    gPlayMode = nil;
    gLevel = 0.0;
    gParameters = nil;
}

@end
