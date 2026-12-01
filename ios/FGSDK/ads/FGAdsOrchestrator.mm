//
//  FGAdsOrchestrator.mm — U:Ads/Core/FGAdsOrchestrator.cs (4.1.1-beta.3; funnel sdk_init_ads), mirror KA/ads/FGAdsOrchestrator.kt.
//  Log verbatim (C# `{bool}` → "True"/"False", chuỗi null → "").
//
#import "FGAdsOrchestrator.h"
#import "FGAdsQueue.h"
#import "../FGSDKIOS.h"
#import "../event/FGBannerRequest.h"
#import "../event/FGEvent.h"
#import "../init/FGInitFunnel.h"
#import "../init/FGInitStateMachine.h"
#import "../util/FGInternalData.h"
#import "../util/FGInternetChecker.h"
#import "../util/FGLogHelper.h"
#import "../util/FGMainThreadDispatcher.h"

// ─── ProviderEntry (C# private sealed class) ─────────────────────────────────

@interface FGAdsProviderEntry : NSObject
@property (nonatomic, assign) FGAdProvider Kind;
@property (nonatomic, strong) id<IFGAdsProvider> Impl;
@property (nonatomic, assign) BOOL Initialized;
@end

@implementation FGAdsProviderEntry
@end

static NSString *FGOrchKind(FGAdsProviderEntry *e) { return FGAdProviderName(e.Kind); }

/** Group rỗng trong log đọc ra "(group đầu)". */
static NSString *FGOrchShowGroup(NSString *group) { return group.length == 0 ? @"(group đầu)" : group; }

/** C# `bool.ToString()` → "True"/"False" (log verbatim). */
static NSString *FGOrchCsBool(BOOL b) { return b ? @"True" : @"False"; }

@interface FGAdsOrchestrator ()
@property (atomic, readwrite) FGAdsState State;
@end

@implementation FGAdsOrchestrator {
    FGAdsRuntimeConfig *_config;
    NSMutableArray<FGAdsProviderEntry *> *_providers;
    id<IFGCountryCodeSource> _maxProvider; // chỉ MAX biết CountryCode
    FGAdsQueue *_queue;

    // ─── Banner slot ───
    // Bất biến: tối đa MỘT provider đang hiện banner, và đó là _bannerOwner. Mọi lối hiện banner đi qua ShowBannerFor.
    FGAdsProviderEntry *_bannerOwner;
    // Ý muốn Show/Hide gần nhất của game nằm ở FGBannerRequest (ngoài orchestrator) — Unity 4.1.2: lệnh gọi lúc ads
    // chưa init xong vẫn phải được nhớ. Game gọi HideBanner = ý muốn tường minh, thắng auto-show (MAX auto-refresh
    // bắn lại OnBannerLoaded).
    BOOL _autoShowResolved;
    BOOL _bannerAutoShow;
    // Quirk Unity 4.1.0 (giữ 100%, ⚠️Q11): auto-show dùng placement "auto_show", playMode nil, level 0 (U:…:66-69).
}

+ (NSInteger)InitTimeoutSeconds { return 10; }

- (instancetype)initWithConfig:(FGAdsRuntimeConfig *)config providers:(const FGAdsProviderList &)providers {
    if ((self = [super init])) {
        _config = config;
        _providers = [NSMutableArray array];
        _queue = [FGAdsQueue new];
        _State = FGAdsStateNotInitialized;

        id<IFGCountryCodeSource> max = nil;
        for (const auto &kv : providers) {
            id<IFGAdsProvider> impl = kv.second;
            if (impl == nil) continue;
            FGAdsProviderEntry *e = [FGAdsProviderEntry new];
            e.Kind = kv.first;
            e.Impl = impl;
            [_providers addObject:e];
            if ([(id)impl conformsToProtocol:@protocol(IFGCountryCodeSource)]) max = (id<IFGCountryCodeSource>)impl;
        }
        _maxProvider = max;
    }
    return self;
}

/** Country do MAX geo-detect. nil khi không có MAX hoặc MAX chưa init xong. */
- (NSString *)countryCode { return _maxProvider.CountryCode; }

// ─── Init ────────────────────────────────────────────────────────────────────

- (void)Initialize {
    if (self.State != FGAdsStateNotInitialized) return;
    self.State = FGAdsStateInitializing;

    if (_providers.count == 0) {
        FG_ERR(@"[Ads] Không có provider nào — kiểm tra 'providers' trong fg_ads_config.json.");
        self.State = FGAdsStateDisabled;
        [FGInitFunnel CompleteAds:FGInitFunnel.Disabled adNetwork:@"none"];
        [FGInitStateMachine SetReady:FGInitStateAds];
        return;
    }

    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:_providers.count];
    for (FGAdsProviderEntry *e in _providers) [names addObject:FGOrchKind(e)];
    FG_LOG(@"[Ads] Initializing %lu provider: %@", (unsigned long)_providers.count, [names componentsJoinedByString:@" → "]);

    __weak FGAdsOrchestrator *weakSelf = self;
    [FGMainThreadDispatcher postDelayed:(int64_t)FGAdsOrchestrator.InitTimeoutSeconds * 1000
                                 action:^{ [weakSelf initTimeout]; }];

    for (FGAdsProviderEntry *entry in _providers) {
        // Signal provider sống bằng orchestrator → __weak hai phía để không vòng giữ nhau.
        __weak FGAdsProviderEntry *weakEntry = entry;
        [entry.Impl OnInitialized].add([weakSelf, weakEntry] {
            FGAdsProviderEntry *e = weakEntry;
            if (e) [weakSelf onProviderInitialized:e];
        });
        [entry.Impl OnInitializationFailed].add([weakSelf, weakEntry](NSString *err) {
            FGAdsProviderEntry *e = weakEntry;
            if (e) [weakSelf onProviderInitFailed:e error:err];
        });
        [entry.Impl OnBannerLoaded].add([weakSelf, weakEntry] {
            FGAdsProviderEntry *e = weakEntry;
            if (e) [weakSelf onProviderBannerLoaded:e];
        });
        [entry.Impl Initialize:self];
    }
}

/** Cơ chế PHỤC HỒI: mở cờ Ads để OnSDKReady bắn được. State giữ nguyên (Initializing) — request vẫn bị bỏ. */
- (void)initTimeout {
    if (self.State == FGAdsStateReady || self.State == FGAdsStateDisabled) return;

    NSMutableArray<NSString *> *pending = [NSMutableArray array];
    for (FGAdsProviderEntry *p in _providers)
        if (!p.Initialized) [pending addObject:FGOrchKind(p)];
    FG_WARN(@"[Ads] Hết %lds mà chưa provider nào init xong — ép ready. Chưa về: %@",
            (long)FGAdsOrchestrator.InitTimeoutSeconds, [pending componentsJoinedByString:@", "]);
    [FGInitFunnel CompleteAds:FGInitFunnel.Timeout adNetwork:@"none"];
    [FGInitStateMachine SetReady:FGInitStateAds];
}

- (void)onProviderInitialized:(FGAdsProviderEntry *)entry {
    entry.Initialized = YES;
    FG_LOG(@"[Ads] %@ ready.", FGOrchKind(entry));

    // Provider ĐẦU TIÊN xong là mở cổng (provider sau chỉ là backfill) — U:…:139-150.
    if (self.State != FGAdsStateReady) {
        self.State = FGAdsStateReady;
        [_queue Flush];
        // `entry.Kind.ToString().ToLowerInvariant()` → "max" / "admob".
        [FGInitFunnel CompleteAds:FGInitFunnel.Success adNetwork:FGAdProviderName(entry.Kind).lowercaseString];
        [FGInitStateMachine SetReady:FGInitStateAds];
        __weak FGAdsOrchestrator *weakSelf = self;
        FGEvent::Network::OnNetworkRestored.add([weakSelf] { [weakSelf onNetworkRestored]; });
        // Remote có thể fetch xong SAU khi banner đã load — phải tự đánh giá lại auto-show.
        FGEvent::RemoteConfig::OnRemoteConfigFetched.add([weakSelf] { [weakSelf onRemoteConfigFetchedForBanner]; });
    }

    // Nạp sẵn theo TỪNG provider, đúng lúc provider đó xong (provider bỏ qua Load lúc chưa init).
    [self autoLoadFor:entry afterNetworkRestored:NO];
}

/**
 * Nạp sẵn cho MỘT provider theo cờ autoLoad trong config. Thứ tự: Rewarded → (RemoveAds thì dừng) → Interstitial
 * (từng group) → AppOpen (từng group) → Banner → MRec. `afterNetworkRestored`: AdMob bỏ Interstitial + MRec.
 */
- (void)autoLoadFor:(FGAdsProviderEntry *)entry afterNetworkRestored:(BOOL)afterNetworkRestored {
    if (_config == nil) return;
    if (!FGInternetChecker.IsConnected) return;

    // Quirk Unity 4.1.0 (giữ 100%, ⚠️Q3): MAX chưa init thì CountryCode nil → không lọc max-only; AdMob về trước
    // MAX vẫn được nạp sẵn ở nước max-only (comment Unity giả định MAX luôn về trước, U:…:189-195).
    if (![[self activeProviders] containsObject:entry]) {
        FG_LOG(@"[Ads] Bỏ nạp sẵn %@ — bị lọc theo country '%@'.", FGOrchKind(entry), [self countryCode] ?: @"");
        return;
    }

    FG_LOG(@"[Ads] autoLoad | %@ — nạp sẵn theo cờ autoLoad trong config%@", FGOrchKind(entry),
           afterNetworkRestored ? @" (mạng vừa có lại)." : @".");

    [self loadFormatFor:entry format:FGAdFormatRewarded group:nil loaded:nil];

    if (FGInternalData.IsRemoveAds) return;

    // AdMob không nạp lại inter/MRec khi mạng có lại: inter group show-1-lần sinh request rác, MRec AdMob tính
    // impression ngay lúc load (U:…:204-217).
    BOOL skipAdmobCostly = afterNetworkRestored && entry.Kind == FGAdProviderAdMob;

    if (!skipAdmobCostly) [self loadGroupsFor:entry format:FGAdFormatInterstitial];

    [self loadGroupsFor:entry format:FGAdFormatAppOpen];
    [self loadFormatFor:entry format:FGAdFormatBanner group:nil loaded:nil];

    if (!skipAdmobCostly) [self loadFormatFor:entry format:FGAdFormatMRec group:nil loaded:nil];
}

/** Nạp từng group AdMob của format; MAX resolve group nào cũng ra một unit nên khử trùng theo AdUnitId. */
- (void)loadGroupsFor:(FGAdsProviderEntry *)entry format:(FGAdFormat)format {
    if (![self isFormatEnabled:format]) return;

    NSArray<FGPositionEntry *> *groups = _config != nil ? [_config AdmobEntries:format] : @[];
    NSMutableSet<NSString *> *loaded = [NSMutableSet set];
    BOOL any = NO;

    for (FGPositionEntry *g in groups) {
        any = YES;
        if (![self loadFormatFor:entry format:format group:g.group loaded:loaded]) continue;
    }

    // Format không khai group nào: vẫn nạp unit của format, group rỗng ⇒ AutoLoad chỉ đọc cờ format.
    if (!any) [self loadFormatFor:entry format:format group:nil loaded:nil];
}

/** Nạp một format cho đúng một provider. Không resolve được → bỏ qua im lặng (format không khai id là bình thường). */
- (BOOL)loadFormatFor:(FGAdsProviderEntry *)entry
               format:(FGAdFormat)format
                group:(NSString *)group
               loaded:(NSMutableSet<NSString *> *)loaded {
    if (![self isFormatEnabled:format]) return NO;

    FGResolvedUnit *unit = [self resolveFor:entry format:format group:group];
    if (unit == nil) return NO;
    NSString *uid = unit.AdUnitId ?: @"";

    // Quirk Unity 4.1.0 (giữ 100%, ⚠️Q4): khử trùng CHẠY TRƯỚC khi hỏi AutoLoad → MAX inter/appOpen (một unit cho
    // mọi group) bị buộc vào autoLoad của group AdMob ĐẦU TIÊN; group 1 tắt autoLoad là MAX không nạp sẵn (U:…:266-268).
    if (loaded != nil) {
        if ([loaded containsObject:uid]) return NO;
        [loaded addObject:uid];
    }

    if (_config == nil || ![_config AutoLoad:format group:group]) return NO;

    switch (format) {
        case FGAdFormatInterstitial: [entry.Impl LoadInterstitial:uid]; break;
        case FGAdFormatRewarded:     [entry.Impl LoadRewarded:uid]; break;
        case FGAdFormatBanner:       [entry.Impl LoadBanner:uid]; break;
        case FGAdFormatAppOpen:      [entry.Impl LoadAppOpen:uid]; break;
        case FGAdFormatMRec:         [entry.Impl LoadMRec:uid]; break;
        default: break;
    }
    return YES;
}

- (void)onProviderInitFailed:(FGAdsProviderEntry *)entry error:(NSString *)error {
    FG_ERR(@"[Ads] %@ init failed: %@", FGOrchKind(entry), error ?: @"");
    entry.Initialized = NO;

    // Một provider chết không kéo theo cả tầng ads — chỉ khi tất cả cùng chết mới tắt hẳn.
    for (FGAdsProviderEntry *p in _providers) if (p.Initialized) return;

    // Quirk Unity 4.1.0 (giữ 100%, ⚠️Q2): provider vừa fail có Initialized=NO nên anyPending LUÔN YES → không bao
    // giờ vào Disabled; mọi provider fail thì state kẹt Initializing, SetReady(Ads) chỉ tới sau timeout 10s,
    // rewarded nhận onFailed("disabled") (U:…:297-306).
    BOOL anyPending = NO;
    for (FGAdsProviderEntry *p in _providers) if (!p.Initialized) anyPending = YES;

    if (!anyPending) {
        self.State = FGAdsStateDisabled;
        [FGInitFunnel CompleteAds:FGInitFunnel.Fail adNetwork:@"none"];
        [FGInitStateMachine SetReady:FGInitStateAds];
    }
}

- (void)onNetworkRestored {
    if (self.State != FGAdsStateReady) return;

    // Cùng chính sách với lúc init: đi qua autoLoadFor nên tôn trọng cờ autoLoad trong config.
    for (FGAdsProviderEntry *entry in [self activeProviders])
        if (entry.Initialized) [self autoLoadFor:entry afterNetworkRestored:YES];
}

// ─── Routing ─────────────────────────────────────────────────────────────────

/** Thứ tự thử của lần gọi này, đã lọc theo country — theo THỨ TỰ CONFIG, không theo thứ tự khởi tạo. */
- (NSMutableArray<FGAdsProviderEntry *> *)activeProviders {
    NSMutableArray<FGAdsProviderEntry *> *result = [NSMutableArray array];
    NSMutableArray<NSNumber *> *allowed = _config != nil ? [_config ProvidersFor:[self countryCode]] : nil;

    if (allowed == nil) {
        [result addObjectsFromArray:_providers];
        return result;
    }

    for (NSNumber *kind in allowed)
        for (FGAdsProviderEntry *p in _providers)
            if (p.Kind == (FGAdProvider)kind.integerValue) [result addObject:p];

    if (result.count == 0)
        FG_WARN(@"[Ads] Không còn provider nào sau khi lọc country '%@'.", [self countryCode] ?: @"");

    return result;
}

/**
 * Thứ tự provider cho Show có group (inter / appOpen): group khớp ĐÚNG một entry AdMob (không fallback) ⇒ AdMob lên
 * đầu; rỗng / gõ sai ⇒ giữ thứ tự config. Đổi thứ tự chứ không khoá cứng AdMob để MAX vẫn đỡ khi AdMob chưa fill.
 */
- (NSMutableArray<FGAdsProviderEntry *> *)providersForGroup:(FGAdFormat)format group:(NSString *)group {
    NSMutableArray<FGAdsProviderEntry *> *order = [self activeProviders];
    FGAdsRuntimeConfig *config = _config;
    if (config == nil || group.length == 0) return order;

    NSUInteger idx = [order indexOfObjectPassingTest:^BOOL(FGAdsProviderEntry *p, NSUInteger i, BOOL *stop) {
        return p.Kind == FGAdProviderAdMob;
    }];
    // idx == 0: đã đứng đầu. NSNotFound: country này không có AdMob.
    if (idx == NSNotFound || idx == 0) return order;

    // Gọi thẳng Resolve (không qua resolveFor) để nhánh fallback ở đây không sinh warning gõ sai.
    FGResolvedUnit *probe = [config Resolve:FGAdProviderAdMob format:format group:group];
    if (!probe.IsValid || probe.IsFallback) return order;

    FGAdsProviderEntry *admob = order[idx];
    [order removeObjectAtIndex:idx];
    [order insertObject:admob atIndex:0];
    FG_LOG(@"[Ads] Group '%@' khớp %@ của AdMob — ưu tiên AdMob trước MAX.", group, FGAdFormatName(format));
    return order;
}

- (FGResolvedUnit *)resolveFor:(FGAdsProviderEntry *)entry format:(FGAdFormat)format group:(NSString *)group {
    FGAdsRuntimeConfig *config = _config;
    if (config == nil) return nil;

    FGResolvedUnit *resolved = [config Resolve:entry.Kind format:format group:group];
    if (!resolved.IsValid) return nil;

    // Chỉ AdMob có nhiều group. MAX một unit / format nên không bao giờ fallback.
    if (resolved.IsFallback) {
        if (group.length == 0) {
            FG_LOG(@"[Ads] %@/%@ không truyền group — dùng group đầu (%@).", FGOrchKind(entry), FGAdFormatName(format),
                   resolved.Group ?: @"");
        } else {
            FG_WARN(@"[Ads] Group '%@' không khớp entry nào của %@/%@ — dùng group đầu ('%@' → %@). Kiểm tra chính tả "
                    @"trong fg_ads_config.json hoặc trong game.",
                    group, FGOrchKind(entry), FGAdFormatName(format), resolved.Group ?: @"", resolved.AdUnitId ?: @"");
        }
    }

    return resolved;
}

- (BOOL)canProcessRequest {
    if (self.State == FGAdsStateDisabled) return NO;

    if (self.State == FGAdsStateInitializing) {
        // Quirk Unity (giữ 100%, §16-1): request bị BỎ, không giữ lại show sau (queue không bao giờ enqueue).
        FG_LOG(@"[Ads] Ads đang init — bỏ qua request này (không hoãn lại).");
        return NO;
    }

    return self.State == FGAdsStateReady;
}

// ─── Interstitial ────────────────────────────────────────────────────────────

- (void)LoadInterstitial:(NSString *)group {
    if (![self canProcessRequest]) return;
    if (![self isFormatEnabled:FGAdFormatInterstitial]) return;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatInterstitial group:group];
        if (unit != nil) [p.Impl LoadInterstitial:unit.AdUnitId ?: @""];
    }
}

- (void)ShowInterstitial:(NSString *)placement
                playMode:(NSString *)playMode
            currentLevel:(double)currentLevel
                   group:(NSString *)group
              parameters:(FGParams)parameters
  onInterstitialComplete:(void (^)(void))onInterstitialComplete {
    if (![self canProcessRequest] || ![self isFormatEnabled:FGAdFormatInterstitial]) {
        if (onInterstitialComplete) onInterstitialComplete();
        return;
    }

    for (FGAdsProviderEntry *p in [self providersForGroup:FGAdFormatInterstitial group:group]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatInterstitial group:group];
        // Quirk Unity 4.1.0 (giữ 100%, ⚠️Q5): check ready TRƯỚC khi gọi provider → nhánh "not ready → retry≥8 thì
        // reset + Load" của provider thành code chết.
        if (unit == nil || ![p.Impl IsInterstitialReady:unit.AdUnitId ?: @""]) continue;

        [p.Impl ShowInterstitial:unit.AdUnitId ?: @"" placement:placement playMode:playMode currentLevel:currentLevel
                      parameters:parameters onInterstitialClosed:onInterstitialComplete];
        return;
    }

    FG_LOG(@"[Ads] Interstitial chưa sẵn sàng ở mọi provider | group:%@ placement:%@", FGOrchShowGroup(group),
           placement ?: @"");
    if (onInterstitialComplete) onInterstitialComplete();
}

- (BOOL)IsInterstitialReady:(NSString *)group {
    if (self.State != FGAdsStateReady || ![self isFormatEnabled:FGAdFormatInterstitial]) return NO;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatInterstitial group:group];
        if (unit != nil && [p.Impl IsInterstitialReady:unit.AdUnitId ?: @""]) return YES;
    }
    return NO;
}

// ─── Rewarded ────────────────────────────────────────────────────────────────

- (void)LoadReward:(NSString *)placement {
    if (![self canProcessRequest] || ![self isFormatEnabled:FGAdFormatRewarded]) return;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatRewarded group:placement];
        if (unit != nil) [p.Impl LoadRewarded:unit.AdUnitId ?: @""];
    }
}

- (void)ShowRewarded:(NSString *)placement
            playMode:(NSString *)playMode
        currentLevel:(double)currentLevel
          onRewarded:(void (^)(void))onRewarded
          parameters:(FGParams)parameters
            onFailed:(void (^)(NSString *))onFailed {
    // Quirk Unity 4.1.0 (giữ 100%, ⚠️Q7): cả lúc đang Initializing cũng báo "disabled".
    if (![self canProcessRequest] || ![self isFormatEnabled:FGAdFormatRewarded]) {
        if (onFailed) onFailed(@"disabled");
        return;
    }

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatRewarded group:placement];
        if (unit == nil || ![p.Impl IsRewardedReady:unit.AdUnitId ?: @""]) continue;

        [p.Impl ShowRewarded:unit.AdUnitId ?: @"" placement:placement playMode:playMode currentLevel:currentLevel
                  onRewarded:onRewarded parameters:parameters onFailed:onFailed];
        return;
    }

    // KHÔNG gọi onRewarded: người chơi chưa xem ad thì không được nhận thưởng.
    FG_LOG(@"[Ads] Rewarded chưa sẵn sàng ở mọi provider | placement:%@", placement ?: @"");
    if (onFailed) onFailed(@"not_ready");
}

- (BOOL)IsRewardedReady:(NSString *)group {
    if (self.State != FGAdsStateReady || ![self isFormatEnabled:FGAdFormatRewarded]) return NO;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatRewarded group:group];
        if (unit != nil && [p.Impl IsRewardedReady:unit.AdUnitId ?: @""]) return YES;
    }
    return NO;
}

// ─── Banner ──────────────────────────────────────────────────────────────────

- (void)LoadBanner:(NSString *)placement {
    if (![self canProcessRequest] || ![self isFormatEnabled:FGAdFormatBanner]) return;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatBanner group:placement];
        if (unit != nil) [p.Impl LoadBanner:unit.AdUnitId ?: @""];
    }
}

/**
 * Game xin hiện banner. Ghi nhớ ý muốn: chưa provider nào có hàng thì tự lên khi load xong.
 * Quirk Unity 4.1.0 (giữ 100%, ⚠️Q16): KHÔNG tự Load — autoLoad=false mà game không gọi LoadBanner thì không bao giờ hiện.
 */
- (void)ShowBanner:(NSString *)placement
          playMode:(NSString *)playMode
      currentLevel:(double)currentLevel
        parameters:(FGParams)parameters {
    // Ghi ý muốn TRƯỚC guard (Unity 4.1.2): chưa Ready mà bỏ luôn thì banner load xong không biết game từng muốn
    // hiện, phải đợi game gọi lại — mà màn đầu game chỉ gọi đúng một lần.
    [FGBannerRequest Show:placement playMode:playMode level:currentLevel parameters:parameters];

    if (![self canProcessRequest]) {
        FG_LOG(@"[Ads][Banner] Ads chưa sẵn sàng — giữ yêu cầu hiện, tự hiện khi banner load xong.");
        return;
    }
    if (![self isFormatEnabled:FGAdFormatBanner]) return;

    if (![self showFirstReadyBanner]) FG_LOG(@"[Ads][Banner] Chưa provider nào có hàng — sẽ tự hiện khi load xong.");
}

- (void)HideBanner {
    // Cũng ghi trước guard: bỏ lệnh Hide lúc đang init thì remote bật IsBannerAutoShow sẽ tự hiện banner ở đúng
    // màn game đã bảo ẩn.
    [FGBannerRequest Hide];

    if (![self canProcessRequest]) return;

    _bannerOwner = nil;

    // Ẩn ở MỌI provider, kể cả provider bị lọc country: không biết chắc cái nào đang hiện.
    for (FGAdsProviderEntry *p in _providers)
        [p.Impl HideBanner:[self resolveFor:p format:FGAdFormatBanner group:nil].AdUnitId];
}

/** Banner của một provider vừa load xong — chỗ DUY NHẤT xử lý auto-show. */
- (void)onProviderBannerLoaded:(FGAdsProviderEntry *)entry {
    if (![self bannerWanted]) return;
    // Quirk Unity 4.1.0 (giữ 100%, ⚠️Q12): owner == entry → bỏ qua kể cả khi provider vừa load lại sau fail/refresh.
    if (_bannerOwner == entry) return;

    NSMutableArray<FGAdsProviderEntry *> *active = [self activeProviders];
    NSUInteger idxNew = [active indexOfObjectIdenticalTo:entry];
    if (idxNew == NSNotFound) return; // bị lọc theo country

    FGAdsProviderEntry *owner = _bannerOwner;
    if (owner != nil) {
        NSUInteger idxOwner = [active indexOfObjectIdenticalTo:owner];
        // Chủ hiện tại ưu tiên bằng/cao hơn (đứng trước trong providers) thì giữ — tránh đổi chủ mỗi lần refresh.
        if (idxOwner != NSNotFound && idxOwner <= idxNew) return;
    }

    [self showBannerFor:entry];
}

- (void)onRemoteConfigFetchedForBanner {
    if (_bannerOwner != nil) return;
    if (![self bannerWanted]) return;

    [self showFirstReadyBanner];
}

/** Provider đầu tiên (thứ tự config) có banner SẴN SÀNG (hỏi IsBannerReady chứ không chỉ "có id"). */
- (BOOL)showFirstReadyBanner {
    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatBanner group:FGBannerRequest.Placement];
        if (unit == nil) continue;
        if (![p.Impl IsBannerReady:unit.AdUnitId ?: @""]) continue;

        [self showBannerFor:p];
        return YES;
    }
    return NO;
}

/** Trao slot cho một provider. Ẩn MỌI provider khác TRƯỚC khi hiện — giữ bất biến "tối đa một banner". */
- (void)showBannerFor:(FGAdsProviderEntry *)entry {
    FGResolvedUnit *unit = [self resolveFor:entry format:FGAdFormatBanner group:FGBannerRequest.Placement];
    if (unit == nil) return;

    for (FGAdsProviderEntry *p in _providers) {
        if (p == entry) continue;
        [p.Impl HideBanner:[self resolveFor:p format:FGAdFormatBanner group:nil].AdUnitId];
    }

    _bannerOwner = entry;
    [entry.Impl ShowBanner:unit.AdUnitId ?: @"" placement:FGBannerRequest.Placement playMode:FGBannerRequest.PlayMode
              currentLevel:FGBannerRequest.Level parameters:FGBannerRequest.Parameters];

    FG_LOG(@"[Ads][Banner] Slot thuộc về %@ | unit:%@", FGOrchKind(entry), unit.AdUnitId ?: @"");
}

/**
 * Có ai muốn banner hiện không — game gọi ShowBanner, hoặc remote config bật `IsBannerAutoShow`.
 * Auto-show chốt ĐÚNG MỘT LẦN (lần đầu remote ready) để cả phiên chỉ có một câu trả lời.
 */
- (BOOL)bannerWanted {
    if (FGBannerRequest.Intent == FGBannerIntentHide) return NO;

    if (FGBannerRequest.Intent == FGBannerIntentShow) return YES;

    if (!_autoShowResolved) {
        if (![FGSDKIOS IsRemoteConfigReady]) return NO;

        _bannerAutoShow = [FGSDKIOS GetRemoteConfigBool:@"IsBannerAutoShow" defaultValue:NO];
        _autoShowResolved = YES;
        FG_LOG(@"[Ads][Banner] auto-show = %@ (chốt một lần).", FGOrchCsBool(_bannerAutoShow));
    }

    return _bannerAutoShow;
}

// ─── App Open ────────────────────────────────────────────────────────────────

- (void)LoadAppOpen:(NSString *)group {
    if (![self canProcessRequest] || ![self isFormatEnabled:FGAdFormatAppOpen]) return;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatAppOpen group:group];
        if (unit != nil) [p.Impl LoadAppOpen:unit.AdUnitId ?: @""];
    }
}

/**
 * Cùng luật ShowInterstitial. Quirk Unity 4.1.0 (giữ 100%, ⚠️Q10): theo THỨ TỰ CONFIG (`["max","admob"]` → MAX
 * trước), bỏ luật 3.2.6 "nước thường → luôn AdMob"; chỉ đưa AdMob lên đầu khi group khớp entry AdMob.
 */
- (void)ShowAppOpen:(NSString *)placement
           playMode:(NSString *)playMode
       currentLevel:(double)currentLevel
              group:(NSString *)group
         parameters:(FGParams)parameters {
    if (![self canProcessRequest] || ![self isFormatEnabled:FGAdFormatAppOpen]) return;

    for (FGAdsProviderEntry *p in [self providersForGroup:FGAdFormatAppOpen group:group]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatAppOpen group:group];
        if (unit == nil || ![p.Impl IsAppOpenReady:unit.AdUnitId ?: @""]) continue;

        [p.Impl ShowAppOpen:unit.AdUnitId ?: @"" placement:placement playMode:playMode currentLevel:currentLevel
                 parameters:parameters];
        return;
    }

    FG_LOG(@"[Ads] AppOpen chưa sẵn sàng ở mọi provider | group:%@ placement:%@", FGOrchShowGroup(group),
           placement ?: @"");
}

- (BOOL)IsAppOpenReady:(NSString *)group {
    if (self.State != FGAdsStateReady || ![self isFormatEnabled:FGAdFormatAppOpen]) return NO;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatAppOpen group:group];
        if (unit != nil && [p.Impl IsAppOpenReady:unit.AdUnitId ?: @""]) return YES;
    }
    return NO;
}

// ─── MRec ────────────────────────────────────────────────────────────────────

- (void)LoadMRec:(NSString *)placement {
    if (![self canProcessRequest] || ![self isFormatEnabled:FGAdFormatMRec]) return;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatMRec group:placement];
        if (unit != nil) [p.Impl LoadMRec:unit.AdUnitId ?: @""];
    }
}

- (void)ShowMRec:(NSString *)placement
        playMode:(NSString *)playMode
    currentLevel:(double)currentLevel
      parameters:(FGParams)parameters {
    [self forFirstReadyMRec:placement action:^(FGAdsProviderEntry *p, NSString *uid) {
        [p.Impl ShowMRec:uid placement:placement playMode:playMode currentLevel:currentLevel parameters:parameters];
    }];
}

- (void)ShowMRecAt:(NSString *)placement
          playMode:(NSString *)playMode
      currentLevel:(double)currentLevel
         screenPos:(CGPoint)screenPos
        parameters:(FGParams)parameters {
    [self forFirstReadyMRec:placement action:^(FGAdsProviderEntry *p, NSString *uid) {
        [p.Impl ShowMRecAt:uid placement:placement playMode:playMode currentLevel:currentLevel screenPos:screenPos
                parameters:parameters];
    }];
}

- (void)ShowMRecPreset:(NSString *)placement
              playMode:(NSString *)playMode
          currentLevel:(double)currentLevel
            adPosition:(NSInteger)adPosition
            parameters:(FGParams)parameters {
    [self forFirstReadyMRec:placement action:^(FGAdsProviderEntry *p, NSString *uid) {
        [p.Impl ShowMRecPreset:uid placement:placement playMode:playMode currentLevel:currentLevel
                    adPosition:adPosition parameters:parameters];
    }];
}

/** Provider ready đầu tiên → show. Không ai ready → Load ở provider ĐẦU TIÊN có unit (không nhớ để show sau). */
- (void)forFirstReadyMRec:(NSString *)placement action:(void (^)(FGAdsProviderEntry *p, NSString *adUnitId))action {
    if (![self canProcessRequest] || ![self isFormatEnabled:FGAdFormatMRec]) return;

    FGAdsProviderEntry *firstWithUnit = nil;
    FGResolvedUnit *firstUnit = nil;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatMRec group:placement];
        if (unit == nil) continue;

        if (firstWithUnit == nil) {
            firstWithUnit = p;
            firstUnit = unit;
        }

        if ([p.Impl IsMRecReady:unit.AdUnitId ?: @""]) {
            action(p, unit.AdUnitId ?: @"");
            return;
        }
    }

    if (firstWithUnit != nil && firstUnit != nil) [firstWithUnit.Impl LoadMRec:firstUnit.AdUnitId ?: @""];
}

// Quirk Unity 4.1.0 (giữ 100%, ⚠️Q13): Update/Hide/Destroy MRec chỉ trên activeProviders (lọc country), khác
// HideBanner (mọi provider) — MRec AdMob hiện trước lúc biết country sẽ không ẩn được.
- (void)UpdateMRecPosition:(CGPoint)screenPos {
    if (![self canProcessRequest]) return;
    for (FGAdsProviderEntry *p in [self activeProviders]) [p.Impl UpdateMRecPosition:screenPos];
}

- (void)UpdateMRecPositionPreset:(NSInteger)adPosition {
    if (![self canProcessRequest]) return;
    for (FGAdsProviderEntry *p in [self activeProviders]) [p.Impl UpdateMRecPositionPreset:adPosition];
}

- (void)HideMRec {
    if (![self canProcessRequest]) return;
    for (FGAdsProviderEntry *p in [self activeProviders]) [p.Impl HideMRec];
}

- (void)DestroyMRec {
    if (![self canProcessRequest]) return;
    for (FGAdsProviderEntry *p in [self activeProviders]) [p.Impl DestroyMRec];
}

- (BOOL)IsMRecReady {
    if (self.State != FGAdsStateReady || ![self isFormatEnabled:FGAdFormatMRec]) return NO;

    for (FGAdsProviderEntry *p in [self activeProviders]) {
        FGResolvedUnit *unit = [self resolveFor:p format:FGAdFormatMRec group:nil];
        if (unit != nil && [p.Impl IsMRecReady:unit.AdUnitId ?: @""]) return YES;
    }
    return NO;
}

// ─── Helpers ─────────────────────────────────────────────────────────────────

/** config nil → không chặn gì (để provider tự quyết). */
- (BOOL)isFormatEnabled:(FGAdFormat)format {
    return _config != nil ? [_config IsFormatEnabled:format] : YES;
}

@end
