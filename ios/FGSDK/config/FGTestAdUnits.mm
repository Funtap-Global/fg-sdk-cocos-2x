//
//  FGTestAdUnits.mm — mirror KA/config/FGTestAdUnits.kt (U:Config/FGTestAdUnits.cs).
//
#import "FGTestAdUnits.h"
#import "FGAdsConfig.h"
#import "FGConfigJson.h"
#import "../util/FGBuildFlags.h"

static NSString *const kFGConfigTag = @"FGConfig";

// Nguồn: developers.google.com/admob/android/test-ads và .../ios/test-ads. Viết thẳng, không lấy hằng của GMA.
static NSString *const AndroidBanner = @"ca-app-pub-3940256099942544/6300978111";
static NSString *const AndroidInterstitial = @"ca-app-pub-3940256099942544/1033173712";
static NSString *const AndroidRewarded = @"ca-app-pub-3940256099942544/5224354917";
static NSString *const AndroidAppOpen = @"ca-app-pub-3940256099942544/9257395921";
static NSString *const AndroidNative = @"ca-app-pub-3940256099942544/2247696110";

static NSString *const IosBanner = @"ca-app-pub-3940256099942544/2934735716";
static NSString *const IosInterstitial = @"ca-app-pub-3940256099942544/4411468910";
static NSString *const IosRewarded = @"ca-app-pub-3940256099942544/1712485313";
static NSString *const IosAppOpen = @"ca-app-pub-3940256099942544/5575463023";
// C# khai IosNative (…/3986624511) nhưng không dùng (native không có iOS) — bỏ để không cảnh báo unused.

// AdMob không có test unit riêng cho MREC — banner unit phục vụ mọi kích thước banner (= AndroidBanner / IosBanner;
// viết lại literal để hằng vẫn là hằng biên dịch).
static NSString *const AndroidMRec = @"ca-app-pub-3940256099942544/6300978111";
static NSString *const IosMRec = @"ca-app-pub-3940256099942544/2934735716";

// Entry `enabled = false` VẪN bị thay id: bỏ qua thì lúc bật entry lên để test là chạy id THẬT.
static void SetUnit(FGSimpleUnit *unit, NSString *android, NSString *ios) {
    if (unit == nil) return;
    if (!FGIsBlank(unit.android)) unit.android = android;
    if (!FGIsBlank(unit.ios)) unit.ios = ios;
}

static void SetEntries(NSArray *entries, NSString *android, NSString *ios) {
    if (entries == nil) return;
    for (id item in entries) {
        FGPositionEntry *e = FGJsonItem(item);
        if (e == nil) continue;
        // Chỉ thay chỗ ĐÃ có id — điền id test vào nền tảng cố tình để trống là dựng placement không có thật.
        if (!FGIsBlank(e.android)) e.android = android;
        if (!FGIsBlank(e.ios)) e.ios = ios;
    }
}

static void SetNative(NSArray *entries, NSString *android) {
    if (entries == nil) return;
    for (id item in entries) {
        FGNativeEntry *e = FGJsonItem(item);
        if (e == nil) continue;
        if (!FGIsBlank(e.id_)) e.id_ = android;
    }
}

/// custom (port Kotlin): thay CẢ 3 id; ô trống giữ trống (ad đó vẫn báo disabled như bản thật).
static void SetNativeCustom(NSArray *entries, NSString *android) {
    if (entries == nil) return;
    for (id item in entries) {
        FGNativeCustomEntry *e = FGJsonItem(item);
        if (e == nil || e.ids == nil) continue;
        NSMutableArray *ids = [NSMutableArray arrayWithCapacity:e.ids.count];
        for (id v in e.ids) [ids addObject:(FGIsBlank(FGJsonItem(v)) ? v : android)];
        e.ids = ids;
    }
}

@implementation FGTestAdUnits

+ (BOOL)Enabled { return FGBuildFlags.FG_TEST_ADS; }

+ (void)Apply:(FGAdsConfig *)raw {
    FGAdmobUnits *admob = raw.admob;
    if (admob == nil) return;

    SetUnit(admob.rewarded, AndroidRewarded, IosRewarded);
    SetUnit(admob.banner, AndroidBanner, IosBanner);
    SetUnit(admob.mrec, AndroidMRec, IosMRec);

    SetEntries(admob.interstitial, AndroidInterstitial, IosInterstitial);
    SetEntries(admob.appOpen, AndroidAppOpen, IosAppOpen);

    // Native chỉ có Android nên chỉ một id.
    SetNative(admob.native.fullscreen, AndroidNative);
    SetNative(admob.native.inline_, AndroidNative);
    SetNativeCustom(admob.native.custom, AndroidNative);

    if (!FGBuildFlags.DISABLE_SDK_DEBUGGER)
        NSLog(@"[%@] [FGSDK] FG_TEST_ADS ĐANG BẬT — mọi ad unit của AdMob (kể cả native) đã bị thay bằng "
              "test id của Google. App id giữ nguyên, MAX giữ nguyên. "
              "TẮT symbol này trước khi build bản phát hành.", kFGConfigTag);
}

@end
