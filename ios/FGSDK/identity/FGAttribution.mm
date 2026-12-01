//
//  FGAttribution.mm — U:Public/Common/FGAttribution.cs (mirror KA/identity/FGAttribution.kt).
//
#import "FGAttribution.h"
#import "../event/FGPublicEvent.h"
#import "../util/FGLogHelper.h"
#import "../util/FGPlayerprefHelper.h"

static NSString *const kKeySource      = @"FGUserSource";
static NSString *const kKeyMediaSource = @"FGMediaSource";
static NSString *const kKeyCampaign    = @"FGCampaign";

/// U:FGAttribution.cs:47-58 — so sánh OrdinalIgnoreCase.
static FGUserSource FGParseAfStatus(NSString *afStatus) {
    if (afStatus.length == 0) return FGUserSourceUnknown;
    if ([afStatus caseInsensitiveCompare:@"Non-organic"] == NSOrderedSame) return FGUserSourceCampaign;
    if ([afStatus caseInsensitiveCompare:@"Organic"] == NSOrderedSame) return FGUserSourceOrganic;
    return FGUserSourceUnknown;
}

@implementation FGAttribution

+ (FGUserSource)Source {
    return FGUserSourceFrom([FGPlayerprefHelper GetInt:kKeySource defaultValue:FGUserSourceUnknown]);
}

+ (NSString *)MediaSource { return [FGPlayerprefHelper GetString:kKeyMediaSource defaultValue:@""]; }

+ (NSString *)Campaign { return [FGPlayerprefHelper GetString:kKeyCampaign defaultValue:@""]; }

+ (void)Resolve:(NSString *)afStatus isFirstLaunch:(BOOL)isFirstLaunch
    mediaSource:(NSString *)mediaSource campaign:(NSString *)campaign {
    FGUserSource incoming = FGParseAfStatus(afStatus);
    if (incoming == FGUserSourceUnknown) return;

    if (!isFirstLaunch) {
        if (self.Source != FGUserSourceUnknown) return;
        if (incoming == FGUserSourceOrganic) return;
    }

    [FGPlayerprefHelper SetInt:kKeySource value:incoming];
    [FGPlayerprefHelper SetString:kKeyMediaSource value:(mediaSource ?: @"")];
    [FGPlayerprefHelper SetString:kKeyCampaign value:(campaign ?: @"")];

    FG_LOG(@"[Attribution] source=%@ | media_source=%@ | campaign=%@ | first_launch=%@",
           FGUserSourceName(incoming), mediaSource ?: @"", campaign ?: @"", FG_BOOLSTR(isFirstLaunch));

    FGPublicEvent::Attribution::OnUserSourceResolved.invoke(incoming);
}

+ (BOOL)ReadBool:(NSDictionary *)data key:(NSString *)key {
    id value = data[key];
    if (value == nil || value == (id)NSNull.null) return NO;
    if ([value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) {
        return [(NSNumber *)value boolValue];
    }
    if (![value isKindOfClass:NSString.class]) return NO;
    NSString *s = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [s caseInsensitiveCompare:@"true"] == NSOrderedSame;
}

@end
