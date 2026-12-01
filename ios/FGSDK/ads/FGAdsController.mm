//
//  FGAdsController.mm — U:Ads/Internal/FGAdsController.cs (4.1.1-beta.3), mirror KA/ads/FGAdsController.kt.
//  Funnel sdk_init_ads: Started lúc init; mọi nhánh không dựng được waterfall → `disabled`/"none" (orchestrator báo phần còn lại).
//
#import "FGAdsController.h"
#import "FGAds.h"
#import "FGAdsOrchestrator.h"
#import "IFGAdsProvider.h"
#import "max/FGMaxAdUnits.h"
#import "max/FGMaxAdsProvider.h"
#import "admob/FGAdmobProviderOptions.h"
#import "admob/FGAdmobAdsProvider.h"
#import "../config/FGAdsConfig.h"
#import "../config/FGAdsConfigController.h"
#import "../event/FGEvent.h"
#import "../init/FGInitFunnel.h"
#import "../init/FGInitStateMachine.h"
#import "../util/FGLogHelper.h"
#import "../util/FGSDKDefines.h" // FGSDK_HAS_MAX / FGSDK_HAS_ADMOB (subspec podspec)

// Kotlin object state → static nội bộ .mm (chỉ chạm trên main).
static BOOL sRegistered = NO;
static BOOL sInitialized = NO;
static FGAdsOrchestrator *sOrchestrator = nil;

/**
 * Format không chia tầng → một tầng "all" mang id phẳng. Đã khai tầng → unit phẳng `max.interstitial/rewarded` bị
 * BỎ QUA hoàn toàn, `Id` = id tầng đầu (chỉ để log), `Enabled` không xét id phẳng (U:…:173-207).
 */
static FGMaxAdUnit *FGAdsCtrlMaxUnit(FGAdsRuntimeConfig *config, FGAdFormat format) {
    NSMutableArray<FGMaxResolvedFloor *> *floors = [config MaxFloorsOf:format];

    if (floors.count == 0) {
        FGResolvedUnit *resolved = [config Resolve:FGAdProviderMax format:format group:nil];
        NSString *uid = resolved.AdUnitId ?: @"";

        FGMaxAdUnit *flat = [FGMaxAdUnit new];
        flat.Id = uid;
        flat.Enabled = [config IsFormatEnabled:format] && resolved != nil && resolved.IsValid;

        if (uid.length > 0) [flat.Floors addObject:[[FGMaxFloor alloc] initWithName:FGMaxFloors.All Id:uid]];

        return flat;
    }

    FGMaxAdUnit *unit = [FGMaxAdUnit new];
    unit.Id = floors[0].AdUnitId;
    unit.Enabled = [config IsFormatEnabled:format];

    for (FGMaxResolvedFloor *f in floors)
        [unit.Floors addObject:[[FGMaxFloor alloc] initWithName:f.Floor Id:f.AdUnitId]];

    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:unit.Floors.count];
    for (FGMaxFloor *x in unit.Floors) [parts addObject:[NSString stringWithFormat:@"%@=%@", x.Name, x.Id]];
    FG_LOG(@"[Ads MAX] %@ floors: %@", FGAdFormatName(format), [parts componentsJoinedByString:@" > "]);

    return unit;
}

/** Phân giải ad unit MAX theo nền tảng một lần lúc dựng provider (MAX một unit / format, không định tuyến group). */
static FGMaxAdUnits *FGAdsCtrlBuildMaxUnits(FGAdsRuntimeConfig *config) {
    FGMaxAdUnits *u = [FGMaxAdUnits new];
    u.SdkKey = config.Raw.maxSdkKey;
    u.AdaptiveBanner = config.AdaptiveBanner;
    u.BannerPosition = config.BannerPosition ?: @"bottom";
    u.Interstitial = FGAdsCtrlMaxUnit(config, FGAdFormatInterstitial);
    u.Rewarded = FGAdsCtrlMaxUnit(config, FGAdFormatRewarded);
    u.Banner = FGAdsCtrlMaxUnit(config, FGAdFormatBanner);
    u.AppOpen = FGAdsCtrlMaxUnit(config, FGAdFormatAppOpen);
    u.MRec = FGAdsCtrlMaxUnit(config, FGAdFormatMRec);
    return u;
}

static FGAdmobProviderOptions *FGAdsCtrlBuildAdmobOptions(FGAdsRuntimeConfig *config, BOOL isBackfill) {
    FGAdsConfig *raw = config.Raw;
    FGAdsBehavior *b = raw.behavior ?: [FGAdsBehavior new];

    FGAdmobProviderOptions *o = [FGAdmobProviderOptions new];
    o.AppId = [FGAdsRuntimeConfig Pick:raw.admobAppId];
    o.RetryBaseSeconds = b.retryBaseSeconds;
    o.RetryMaxSeconds = b.retryMaxSeconds;
    o.RetryMaxAttempts = b.retryMaxAttempts;
    o.IsBackfill = isBackfill;

    // Hỏi lại config lúc ad đóng (cờ nằm ở tầng entry nên mỗi ad unit một câu trả lời).
    o.AutoReloadInterstitial = ^BOOL(NSString *uid) { return [config AutoReloadAfterClose:FGAdFormatInterstitial adUnitId:uid]; };
    o.AutoReloadRewarded = ^BOOL(NSString *uid) { return [config AutoReloadAfterClose:FGAdFormatRewarded adUnitId:uid]; };
    o.AutoReloadAppOpen = ^BOOL(NSString *uid) { return [config AutoReloadAfterClose:FGAdFormatAppOpen adUnitId:uid]; };

    o.AdaptiveBanner = config.AdaptiveBanner;
    o.BannerPosition = config.BannerPosition ?: @"bottom";
    // MRecPosition giữ mặc định "center" (không đọc config — U:…:231-234).
    return o;
}

/**
 * Duyệt `config.Providers` theo thứ tự: Max → MAX(BuildMaxUnits); AdMob → AdMob(BuildAdmobOptions, isBackfill =
 * !isFirst); Native → bỏ qua (không nằm trong waterfall, chỉ nghĩa là bật router native).
 */
static FGAdsProviderList FGAdsCtrlCreateProviders(FGAdsRuntimeConfig *config) {
    FGAdsProviderList list;
    BOOL isFirst = YES;

    for (NSNumber *n in config.Providers) {
        FGAdProvider kind = (FGAdProvider)n.integerValue;
        id<IFGAdsProvider> impl = nil;

        // LỆCH CÓ CHỦ Ý (QD21.5): Unity vẫn dựng provider thiếu SDK rồi nó báo init fail ("MAX SDK not installed." /
        // "AdMob SDK not installed."), orchestrator giữ nó tới timeout 10s. App build không kèm subspec thì bỏ hẳn provider
        // (validator đã cảnh báo câu Unity) để provider sau lên làm chính ngay. `if` hằng thay vì #if: nhánh nào cũng
        // được compile ở mọi tổ hợp subspec (provider MAX/AdMob không đụng symbol SDK, chỉ lớp bọc SDK mới bị #if).
        switch (kind) {
            case FGAdProviderMax:
                if (!FGSDK_HAS_MAX) {
                    FG_WARN(@"[Ads MAX] MAX SDK not installed. — bỏ provider 'max' (app build không kèm pod AppLovinSDK, "
                             "subspec FGSDK/MAX). Đổi providers.ios thì phải pod install + build lại.");
                    continue;
                }
                impl = [[FGMaxAdsProvider alloc] initWithUnits:FGAdsCtrlBuildMaxUnits(config)];
                break;
            case FGAdProviderAdMob:
                if (!FGSDK_HAS_ADMOB) {
                    FG_WARN(@"[Ads Admob] AdMob SDK not installed. — bỏ provider 'admob' (app build không kèm pod "
                             "Google-Mobile-Ads-SDK, subspec FGSDK/AdMob). Đổi providers.ios thì phải pod install + build lại.");
                    continue;
                }
                impl = [[FGAdmobAdsProvider alloc] initWithOptions:FGAdsCtrlBuildAdmobOptions(config, !isFirst)];
                break;
            default:
                continue; // Native (và Unknown — đã bị lọc khi parse)
        }

        if (impl == nil) continue;

        list.emplace_back(kind, impl);
        isFirst = NO;
    }

    return list;
}

@implementation FGAdsController

+ (void)register {
    if (sRegistered) return;
    sRegistered = YES;
    // 4.1.0: ads init theo MỐC consent, không chờ tracking — U:Ads/Internal/FGAdsController.cs:26-29.
    FGEvent::InitEvent::ConsentInitComplete.add([](BOOL) { [FGAdsController Initialize]; });
}

+ (void)Initialize {
    if (sInitialized) return;
    sInitialized = YES;
    [FGInitFunnel Started:FGInitFunnelStepAds];

    FGAdsRuntimeConfig *config = FGAdsConfigController.Config;
    if (config == nil) {
        FG_ERR(@"[Ads] Không có config ads — bỏ qua init.");
        [FGInitFunnel CompleteAds:FGInitFunnel.Disabled adNetwork:@"none"];
        [FGInitStateMachine SetReady:FGInitStateAds];
        return;
    }

    // Config có lỗi chặn thì KHÔNG init — chạy tiếp với id trống chỉ đẩy lỗi xuống native, khó đọc hơn.
    if (FGAdsConfigController.HasBlockingIssue) {
        FG_ERR(@"[Ads] fg_ads_config.json có lỗi chặn — ads KHÔNG init. Xem log validate ở trên.");
        [FGInitFunnel CompleteAds:FGInitFunnel.Disabled adNetwork:@"none"];
        [FGInitStateMachine SetReady:FGInitStateAds];
        return;
    }

    if (!config.Raw.enabled) {
        FG_WARN(@"[Ads] enabled = false trong config — ads tắt hoàn toàn.");
        [FGInitFunnel CompleteAds:FGInitFunnel.Disabled adNetwork:@"none"];
        [FGInitStateMachine SetReady:FGInitStateAds];
        return;
    }

    FGAdsProviderList providers = FGAdsCtrlCreateProviders(config);
    BOOL nativeWanted = [config.Providers containsObject:@(FGAdProviderNative)];

    if (!providers.empty()) {
        sOrchestrator = [[FGAdsOrchestrator alloc] initWithConfig:config providers:providers];
        [sOrchestrator Initialize];
    } else if (nativeWanted) {
        // Chỉ native là cấu hình HỢP LỆ: native không có IFGAdsProvider, không nằm trong waterfall.
        // (iOS: validator đã Block "native" trong providers.ios nên nhánh này chỉ còn về lý thuyết.)
        FG_LOG(@"[Ads] Chỉ có native trong 'providers' — không dựng waterfall inter/banner.");
    } else {
        FG_ERR(@"[Ads] Không dựng được provider nào — kiểm tra 'providers' và define symbol.");
        [FGInitFunnel CompleteAds:FGInitFunnel.Disabled adNetwork:@"none"];
        [FGInitStateMachine SetReady:FGInitStateAds];
        return;
    }

    // Nối FGEvent::Ads::* trong MỌI trường hợp còn tới đây (kể cả native-only, orchestrator nil).
    [FGAds Initialize:sOrchestrator];

    // U:…:97 FGNativeAdsRouter.Initialize(config) — iOS: router không có AAR, `wanted` luôn false (xem FGAds.mm).

    // Không có waterfall thì không ai bắn cờ ready — native init xong là xong.
    if (providers.empty()) {
        // U:…:105-111 — iOS không có native (IsNativeAdsAvailable luôn NO) ⇒ thực tế luôn `fail`/"none".
        BOOL nativeReady = FGEvent::Ads::IsNativeAdsAvailable && FGEvent::Ads::IsNativeAdsAvailable();
        [FGInitFunnel CompleteAds:(nativeReady ? FGInitFunnel.Success : FGInitFunnel.Fail)
                        adNetwork:(nativeReady ? @"native" : @"none")];
        [FGInitStateMachine SetReady:FGInitStateAds];
    }
}

@end
