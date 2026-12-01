//
//  FGAppLovinEventService.mm — mirror KA/tracking/applovin/FGAppLovinEventService.kt
//  (U:Analytics/Tracking/Providers/AppLovin/FGAppLovinEventService.cs 4.1.0). Mọi lời gọi ở main thread.
//
#import "FGAppLovinEventService.h"
#import "../../event/FGEvent.h"
#import "../../event/FGPublicEvent.h"
#import "../../util/FGCSharpFormat.h"
#import "../../util/FGConstValue.h"
#import "../../util/FGLogHelper.h"
#import "../../util/FGSDKDefines.h" // FGSDK_HAS_MAX (subspec MAX)
#if FGSDK_HAS_MAX
#import <AppLovinSDK/AppLovinSDK.h>
#endif

static NSString *const EvRewardedOpportunity = @"rewarded_ad_opportunity";
static NSString *const EvAdView = @"ad_view";
static NSString *const EvAdClick = @"ad_click";
static NSString *const EvLevelStart = @"level_start";
static NSString *const EvLevelComplete = @"level_complete";
static NSString *const EvVirtualResource = @"virtual_resource_transaction";
static NSString *const EvTutorialComplete = @"tutorial_complete";
static NSString *const EvUseProp = @"use_prop";
static NSString *const EvGameShopEnter = @"game_shop_enter";
static NSString *const EvAppOpen = @"app_open";

static NSString *const PValue = @"value";
static NSString *const PResourceType = @"resource_type";

static NSString *const BoosterItemType = @"booster";
static NSString *const TutorialSuccessName = @"success";

static BOOL sStarted = NO;
static BOOL sAppOpenSent = NO;
static int sTokInter = 0, sTokRewarded = 0, sTokBanner = 0, sTokAppOpen = 0, sTokMRec = 0, sTokMaxReady = 0;

// ── Đầu ra AppLovin ──────────────────────────────────────────────────────────

/// ⇔ `MaxSdk.IsInitialized()` (plugin Unity iOS: cờ đặt trong completion của initializeWithConfiguration).
/// Không kèm AppLovinSDK → luôn NO ⇒ mọi Track bị bỏ: mirror tắt theo (QD21.4, ⇔ U:…/FGAppLovinEventService.cs:92-96).
static BOOL FGALIsMaxReady() {
#if FGSDK_HAS_MAX
    @try {
        return [[ALSdk shared] isInitialized];
    } @catch (id e) {
        return NO;
    }
#else
    return NO;
#endif
}

/// `orderedKeys` chỉ để in log đúng thứ tự Dictionary của Unity (NSDictionary không giữ thứ tự).
static void FGALTrack(NSString *name, NSDictionary<NSString *, NSString *> *_Nullable data, NSArray<NSString *> *_Nullable orderedKeys) {
    if (!FGALIsMaxReady()) return;

#if FGSDK_HAS_MAX
    @try {
        ALEventService *svc = [ALSdk shared].eventService;
        if (data == nil) [svc trackEvent:name];
        else [svc trackEvent:name parameters:data];
    } @catch (id e) {
        FG_ERR(@"[AppLovin] TrackEvent %@ lỗi: %@", name, [e isKindOfClass:NSException.class] ? ((NSException *)e).reason : e);
        return;
    }
#endif

    if (FGLogHelper.Enabled) {
        NSMutableString *sb = [NSMutableString stringWithFormat:@"[AppLovin] TrackEvent %@", name];
        if (data != nil) {
            NSArray<NSString *> *keys = orderedKeys ?: data.allKeys;
            NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:keys.count];
            for (NSString *k in keys) [parts addObject:[NSString stringWithFormat:@"%@=%@", k, data[k] ?: @""]];
            [sb appendFormat:@" | %@", [parts componentsJoinedByString:@", "]];
        }
        [FGLogHelper TrackingLog:sb];
    }
}

// ── Helper map ───────────────────────────────────────────────────────────────

/// `IFormattable.ToString(null, InvariantCulture)` / `ToString()`; thiếu key hoặc null → "".
static NSString *FGALStr(FGParams _Nullable p, NSString *key) {
    id v = p[key];
    if (v == nil || v == (id)NSNull.null) return @"";
    return [FGCSharpFormat ToString:v] ?: @"";
}

static NSDictionary<NSString *, NSString *> *_Nullable FGALOne(NSString *k, NSString *v) {
    return v.length == 0 ? nil : @{ k: v };
}

static void FGALOnMaxReady() {
    // Mediation chỉ AdMob cũng bắn ApplovinInitComplete nhưng MAX chưa init → không có app_open (y Unity).
    if (sAppOpenSent || !FGALIsMaxReady()) return;
    sAppOpenSent = YES;
    FGEvent::InitEvent::ApplovinInitComplete.remove(sTokMaxReady);
    FGALTrack(EvAppOpen, nil, nil);
}

static void FGALOnAdClicked() { FGALTrack(EvAdClick, nil, nil); }

/// Dev tự gọi (`FGSDKIOS LogShopEnter`) — không event FGSDK nào suy ra được "user mở shop".
static void FGALShopEnter() { FGALTrack(EvGameShopEnter, nil, nil); }

static void FGALTrackResource(FGParams p, BOOL earn) {
    NSString *amount = FGALStr(p, @"amount");
    if (amount.length == 0) return;

    // Cùng 1 event cho nhận lẫn tiêu, phân biệt bằng DẤU: nhận +5, tiêu -5 (amount âm sẵn thì giữ nguyên).
    if (!earn && ![amount hasPrefix:@"-"]) amount = [@"-" stringByAppendingString:amount];

    FGALTrack(EvVirtualResource,
              @{ PValue: amount, PResourceType: [FGAppLovinEventService ResourceType:FGALStr(p, @"name")] },
              @[ PValue, PResourceType ]);
}

@implementation FGAppLovinEventService

+ (void)Start {
    if (sStarted) return;
    sStarted = YES;

    // Nhận FGAdsInfo * nullable — không dùng payload (QD11: payload public event có thể null).
    sTokInter = FGPublicEvent::Interstitial.Clicked.add([](FGAdsInfo *) { FGALOnAdClicked(); });
    sTokRewarded = FGPublicEvent::Rewarded.Clicked.add([](FGAdsInfo *) { FGALOnAdClicked(); });
    sTokBanner = FGPublicEvent::Banner.Clicked.add([](FGAdsInfo *) { FGALOnAdClicked(); });
    sTokAppOpen = FGPublicEvent::AppOpen.Clicked.add([](FGAdsInfo *) { FGALOnAdClicked(); });
    sTokMRec = FGPublicEvent::MRec.Clicked.add([](FGAdsInfo *) { FGALOnAdClicked(); });

    FGEvent::Tracking::LogShopEnter = [] { FGALShopEnter(); };

    // app_open phải đợi MAX init xong (không thì bị nuốt); tracking thường ready sớm hơn ads nên không bắn thẳng ở đây.
    sTokMaxReady = FGEvent::InitEvent::ApplovinInitComplete.add([] { FGALOnMaxReady(); });
    if (FGALIsMaxReady()) FGALOnMaxReady();
}

+ (void)Stop {
    if (!sStarted) return;
    sStarted = NO;

    FGPublicEvent::Interstitial.Clicked.remove(sTokInter);
    FGPublicEvent::Rewarded.Clicked.remove(sTokRewarded);
    FGPublicEvent::Banner.Clicked.remove(sTokBanner);
    FGPublicEvent::AppOpen.Clicked.remove(sTokAppOpen);
    FGPublicEvent::MRec.Clicked.remove(sTokMRec);
    FGEvent::InitEvent::ApplovinInitComplete.remove(sTokMaxReady);
    FGEvent::Tracking::LogShopEnter = nullptr;
}

+ (void)Mirror:(FGTrackingEvent *)e {
    if (e == nil || e.EventName.length == 0) return;
    FGParams p = e.Parameters;
    NSString *name = e.EventName;

    if ([name isEqualToString:@"level_start"]) {
        FGALTrack(EvLevelStart, FGALOne(PValue, FGALStr(p, @"level")), nil);
    } else if ([name isEqualToString:@"level_end"]) {
        // So khớp phân biệt hoa thường: bool → "True" không khớp (y Unity).
        if ([FGALStr(p, @"success") isEqualToString:@"true"])
            FGALTrack(EvLevelComplete, FGALOne(PValue, FGALStr(p, @"level")), nil);
    } else if ([name isEqualToString:@"resource_source"]) {
        FGALTrackResource(p, YES);
    } else if ([name isEqualToString:@"resource_sink"]) {
        FGALTrackResource(p, NO);
        if ([FGALStr(p, @"item_type").lowercaseString isEqualToString:BoosterItemType])
            FGALTrack(EvUseProp, nil, nil);
    } else if ([name isEqualToString:@"tut_action"]) {
        if ([FGALStr(p, @"name").lowercaseString isEqualToString:TutorialSuccessName])
            FGALTrack(EvTutorialComplete, nil, nil);
    } else if ([name isEqualToString:FGConstValue.AdRevenue]) {
        FGALTrack(EvAdView, nil, nil);
        if ([FGALStr(p, FGConstValue.AdFormat) isEqualToString:FGConstValue.Reward])
            FGALTrack(EvRewardedOpportunity, nil, nil);
    } else if ([name isEqualToString:FGConstValue.AdClick]) {
        FGALTrack(EvAdClick, nil, nil);
    }
}

+ (NSString *)ResourceType:(NSString *)raw {
    static NSSet<NSString *> *types;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        types = [NSSet setWithArray:@[ @"COINS", @"GEMS", @"ENERGY", @"HEARTS", @"XP", @"TOKENS", @"KEYS",
                                       @"MATERIALS", @"TICKETS", @"OTHER" ]];
    });
    if (raw.length == 0) return @"OTHER";
    NSString *up = raw.uppercaseString; // ⇔ ToUpperInvariant (không theo locale)
    return [types containsObject:up] ? up : @"OTHER";
}

@end
