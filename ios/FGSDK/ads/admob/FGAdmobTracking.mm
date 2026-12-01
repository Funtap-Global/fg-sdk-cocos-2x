//
//  FGAdmobTracking.mm — mirror KA/ads/admob/FGAdmobTracking.kt (U:Ads/Providers/Admob/FGAdmobAdsProvider.cs:188-288).
//
#import "FGAdmobTracking.h"
#import "../../FGSDKIOS.h"
#import "../../event/FGEvent.h"
#import "../../event/FGEventTypes.h"
#import "../../util/FGConstValue.h"

// C# null trong Dictionary<string, object> → NSNull (NSDictionary không chứa nil được).
static inline id FGAdmobOrNull(id _Nullable v) { return v ?: (id)NSNull.null; }

@implementation FGAdmobTracking

+ (NSString *)Network { return @"google_admob"; }

+ (double)Revenue:(int64_t)valueMicros {
    // C# `long / float`: long → float rồi chia float — cố ý không chia double.
    return (double)((float)valueMicros / 1000000.0f);
}

+ (NSMutableDictionary<NSString *, id> *)AdRequestParams:(NSString *)playMode
                                                   level:(double)level
                                                adUnitId:(NSString *)adUnitId
                                                adFormat:(NSString *)adFormat
                                                location:(NSString *)location
                                                 success:(BOOL)success
                                                  reason:(NSString *)reason
                                                   value:(double)value
                                            requestCount:(NSInteger)requestCount {
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionaryWithCapacity:12];
    d[@"play_mode"] = FGAdmobOrNull(playMode);
    d[@"level"] = @(level);
    d[@"ad_platform"] = FGConstValue.admob_sdk;
    d[@"ad_network"] = self.Network;
    d[FGConstValue.AdFormat] = adFormat;
    d[@"location"] = FGAdmobOrNull(location);
    d[@"success"] = success ? @"true" : @"false";
    d[@"reason"] = reason != nil ? [reason lowercaseString] : @"unknown";
    d[@"value"] = @(value);
    d[@"request_count"] = @((int)requestCount);
    d[@"unit_id"] = FGAdmobOrNull(adUnitId);
    d[FGConstValue.AdUnitId] = FGAdmobOrNull(adUnitId);
    return d;
}

+ (NSMutableDictionary<NSString *, id> *)AdDisplayParams:(NSString *)playMode
                                                   level:(double)level
                                                adUnitId:(NSString *)adUnitId
                                                adFormat:(NSString *)adFormat
                                                location:(NSString *)location
                                                 success:(BOOL)success
                                                  reason:(NSString *)reason
                                                   value:(double)value {
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionaryWithCapacity:10];
    d[@"play_mode"] = FGAdmobOrNull(playMode);
    d[@"level"] = @(level);
    d[@"ad_platform"] = FGConstValue.admob_sdk;
    d[@"ad_network"] = self.Network;
    d[FGConstValue.AdFormat] = adFormat;
    d[@"location"] = FGAdmobOrNull(location);
    d[@"success"] = success ? @"true" : @"false";
    d[@"reason"] = reason != nil ? [reason lowercaseString] : @"unknown";
    d[@"value"] = @(value);
    d[FGConstValue.AdUnitId] = FGAdmobOrNull(adUnitId);
    return d;
}

+ (NSMutableDictionary<NSString *, id> *)AdCompletedParams:(NSString *)playMode
                                                     level:(double)level
                                                  adUnitId:(NSString *)adUnitId
                                                  adFormat:(NSString *)adFormat
                                                  location:(NSString *)location
                                                   success:(BOOL)success
                                                     value:(double)value {
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionaryWithCapacity:9];
    d[@"play_mode"] = FGAdmobOrNull(playMode);
    d[@"level"] = @(level);
    d[@"ad_platform"] = FGConstValue.admob_sdk;
    d[@"ad_network"] = self.Network;
    d[FGConstValue.AdFormat] = adFormat;
    d[@"location"] = FGAdmobOrNull(location);
    d[@"success"] = success ? @"true" : @"false";
    d[@"value"] = @(value);
    d[FGConstValue.AdUnitId] = FGAdmobOrNull(adUnitId);
    return d;
}

+ (NSMutableDictionary<NSString *, id> *)ImpressionParams:(NSString *)adUnitId
                                                 adFormat:(NSString *)adFormat
                                                  revenue:(double)revenue
                                                 currency:(NSString *)currency {
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionaryWithCapacity:12];
    d[FGConstValue.AdFormat] = adFormat;
    d[@"ad_platform"] = FGConstValue.admob_sdk;
    d[@"ad_network"] = self.Network;
    d[@"value"] = @(revenue);
    d[@"currency"] = FGAdmobOrNull(currency);
    d[@"ad_unit_name"] = FGAdmobOrNull(adUnitId);
    d[FGConstValue.AdUnitId] = FGAdmobOrNull(adUnitId);
    return d;
}

+ (void)LogFirebase:(NSString *)eventName params:(FGParams)param {
    [FGSDKIOS LogEvent:eventName parameters:param provider:ProviderTypeFirebase];
}

/**
 * LỆCH nhỏ (giữ cách port sẵn có, như Android): đi router tracking tới AppsFlyer thay vì gọi SDK AppsFlyer thẳng — `ads/`
 * không phụ thuộc SDK AppsFlyer; event bị buffer nếu tracking chưa ready (Unity gửi ngay). Router không mirror `af_*`
 * sang AppLovin nên không sinh event thừa.
 */
+ (void)SendAppsFlyer:(NSString *)afEventName {
    [FGSDKIOS LogEvent:afEventName provider:ProviderTypeAppsFlyer];
}

+ (void)LogAdRevenue:(NSString *)adUnitId afAdType:(NSString *)afAdType currency:(NSString *)currency revenue:(double)revenue {
    // Hook do AppsFlyer service gán lúc init; rỗng = AppsFlyer chưa init → bỏ qua.
    if (FGEvent::Tracking::LogAdRevenue)
        FGEvent::Tracking::LogAdRevenue(self.Network, YES, currency ?: @"", revenue, afAdType, adUnitId ?: @"");
}

@end
