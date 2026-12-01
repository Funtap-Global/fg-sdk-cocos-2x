//
//  FGAdmobBannerView.mm — xem header. GMA iOS ~> 13.0 (chữ ký soát theo header 13.11).
//
#import "FGAdmobBannerView.h"
#import "../../util/FGSDKDefines.h" // FGSDK_HAS_ADMOB (subspec AdMob)
#import "../../util/FGMainThreadDispatcher.h"
#import "../../util/FGViewControllerTracker.h"

#if FGSDK_HAS_ADMOB
#import <GoogleMobileAds/GoogleMobileAds.h>
#endif

NSInteger FGAdmobToAdPosition(NSString *name, NSInteger fallback) {
    // C# string.IsNullOrWhiteSpace → fallback; Trim().ToLowerInvariant().
    NSString *t = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (t.length == 0) return fallback;
    NSString *n = t.lowercaseString;
    if ([n isEqualToString:@"top"]) return FGAdmobAdPositionTop;
    if ([n isEqualToString:@"bottom"]) return FGAdmobAdPositionBottom;
    if ([n isEqualToString:@"center"]) return FGAdmobAdPositionCenter;
    if ([n isEqualToString:@"topleft"]) return FGAdmobAdPositionTopLeft;
    if ([n isEqualToString:@"topright"]) return FGAdmobAdPositionTopRight;
    if ([n isEqualToString:@"bottomleft"]) return FGAdmobAdPositionBottomLeft;
    if ([n isEqualToString:@"bottomright"]) return FGAdmobAdPositionBottomRight;
    return fallback;
}

#if FGSDK_HAS_ADMOB

/// View cha = view của VC game (plugin: `[GADUPluginUtil unityGLViewController].view`).
static UIView *FGAdmobParentView(void) {
    UIView *v = FGAdmobGameViewController().view;
    return v ?: (UIView *)[FGViewControllerTracker keyWindow];
}

/// `GADUDeviceSafeWidth` — chiều rộng safe area key window, fallback bề rộng màn hình (point).
static CGFloat FGAdmobDeviceSafeWidth(void) {
    CGRect bounds = UIScreen.mainScreen.bounds;
    UIWindow *w = [FGViewControllerTracker keyWindow];
    if (w != nil) {
        CGRect safe = w.safeAreaLayoutGuide.layoutFrame;
        if (!CGSizeEqualToSize(safe.size, CGSizeZero)) bounds = safe;
    }
    return CGRectGetWidth(bounds);
}

/// `+[GADUPluginUtil positionView:inParentView:adPosition:]` — đặt `center`, bám safe area của view cha.
static void FGAdmobPositionPreset(UIView *view, UIView *parentView, NSInteger adPosition) {
    CGRect parentBounds = parentView.bounds;
    CGRect safeAreaFrame = parentView.safeAreaLayoutGuide.layoutFrame;
    if (!CGSizeEqualToSize(CGSizeZero, safeAreaFrame.size)) parentBounds = safeAreaFrame;

    CGFloat top = CGRectGetMinY(parentBounds) + CGRectGetMidY(view.bounds);
    CGFloat left = CGRectGetMinX(parentBounds) + CGRectGetMidX(view.bounds);
    CGFloat bottom = CGRectGetMaxY(parentBounds) - CGRectGetMidY(view.bounds);
    CGFloat right = CGRectGetMaxX(parentBounds) - CGRectGetMidX(view.bounds);
    CGFloat centerX = CGRectGetMidX(parentBounds);
    CGFloat centerY = CGRectGetMidY(parentBounds);

    // View rộng/cao ≥ view cha: không đẩy vào mép safe area.
    if (CGRectGetWidth(view.bounds) >= CGRectGetWidth(parentView.bounds)) left = CGRectGetMidX(parentView.bounds);
    if (CGRectGetHeight(view.bounds) >= CGRectGetHeight(parentView.bounds)) top = CGRectGetMidY(parentView.bounds);

    // Quirk plugin (giữ): mã ngoài 0..6 rơi vào default → giữ tâm "Top" (Android plugin ném lỗi).
    CGPoint center = CGPointMake(centerX, top);
    switch (adPosition) {
        case FGAdmobAdPositionTop:         center = CGPointMake(centerX, top); break;
        case FGAdmobAdPositionBottom:      center = CGPointMake(centerX, bottom); break;
        case FGAdmobAdPositionTopLeft:     center = CGPointMake(left, top); break;
        case FGAdmobAdPositionTopRight:    center = CGPointMake(right, top); break;
        case FGAdmobAdPositionBottomLeft:  center = CGPointMake(left, bottom); break;
        case FGAdmobAdPositionBottomRight: center = CGPointMake(right, bottom); break;
        case FGAdmobAdPositionCenter:      center = CGPointMake(centerX, centerY); break;
        default: break;
    }
    view.center = center;
}

/// `+[GADUPluginUtil positionView:inParentView:customPosition:]` — (x, y) point tính từ gốc safe area.
static void FGAdmobPositionCustom(UIView *view, UIView *parentView, CGPoint adPosition) {
    CGPoint origin = parentView.bounds.origin;
    CGRect safeAreaFrame = parentView.safeAreaLayoutGuide.layoutFrame;
    if (!CGSizeEqualToSize(CGSizeZero, safeAreaFrame.size)) origin = safeAreaFrame.origin;
    view.center = CGPointMake(origin.x + adPosition.x + CGRectGetMidX(view.bounds),
                              origin.y + adPosition.y + CGRectGetMidY(view.bounds));
}

@interface FGAdmobBannerView () <GADBannerViewDelegate>
- (void)positionBannerView;
@end

@implementation FGAdmobBannerView {
    GADBannerView *_bannerView;
    NSInteger _adPosition;
    CGPoint _customAdPosition;
}

- (instancetype)initWithAdUnitId:(NSString *)adUnitId size:(FGAdmobAdSize)size adPosition:(NSInteger)adPosition {
    if ((self = [super init])) {
        _adPosition = adPosition;
        _customAdPosition = CGPointZero;
        __weak FGAdmobBannerView *weakSelf = self;
        dispatch_block_t create = ^{
            FGAdmobBannerView *s = weakSelf;
            if (s == nil) return;
            GADAdSize adSize;
            switch (size) {
                case FGAdmobAdSizeMediumRectangle: adSize = GADAdSizeMediumRectangle; break;
                case FGAdmobAdSizeAnchoredAdaptiveFullWidth:
                    // Plugin GMA Unity 11.0.0 gọi đúng hàm này (đã deprecated ở GMA 13 — giữ để cùng chiều cao 50–90pt).
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
                    adSize = GADCurrentOrientationAnchoredAdaptiveBannerAdSizeWithWidth(FGAdmobDeviceSafeWidth());
#pragma clang diagnostic pop
                    break;
                case FGAdmobAdSizeBanner:
                default: adSize = GADAdSizeBanner; break;
            }
            GADBannerView *view = [[GADBannerView alloc] initWithAdSize:adSize];
            view.adUnitID = adUnitId;
            view.delegate = s; // weak phía GMA — provider giữ wrapper
            view.rootViewController = FGAdmobGameViewController();
            view.paidEventHandler = ^(GADAdValue *_Nonnull value) {
                FGAdmobBannerView *p = weakSelf;
                if (p == nil || p.OnAdPaid == nil) return;
                p.OnAdPaid([[FGAdmobAdValue alloc] initWithValueMicros:[FGAdmobAdValue MicrosFromDecimal:value.value]
                                                           currencyCode:value.currencyCode]);
            };
            s->_bannerView = view;
        };
        // Dựng view GMA trên main (provider luôn gọi trên main → chạy ngay).
        if (NSThread.isMainThread) create(); else dispatch_sync(dispatch_get_main_queue(), create);
    }
    return self;
}

- (void)LoadAd {
    [FGMainThreadDispatcher enqueue:^{ [self->_bannerView loadRequest:[GADRequest request]]; }];
}

- (void)Show {
    [FGMainThreadDispatcher enqueue:^{ self->_bannerView.hidden = NO; }];
}

- (void)Hide {
    [FGMainThreadDispatcher enqueue:^{ self->_bannerView.hidden = YES; }];
}

- (void)Destroy {
    self.OnBannerAdLoaded = nil;
    self.OnBannerAdLoadFailed = nil;
    self.OnAdClicked = nil;
    self.OnAdPaid = nil;
    [FGMainThreadDispatcher enqueue:^{
        GADBannerView *v = self->_bannerView;
        self->_bannerView = nil;
        v.delegate = nil;
        v.paidEventHandler = nil;
        [v removeFromSuperview];
    }];
}

- (void)SetPosition:(NSInteger)adPosition {
    [FGMainThreadDispatcher enqueue:^{
        self->_adPosition = adPosition;
        [self positionBannerView];
    }];
}

- (void)SetPositionX:(NSInteger)x y:(NSInteger)y {
    [FGMainThreadDispatcher enqueue:^{
        self->_customAdPosition = CGPointMake((CGFloat)x, (CGFloat)y);
        self->_adPosition = FGAdmobAdPositionCustom;
        [self positionBannerView];
    }];
}

/// `-[GADUBanner positionBannerView]`.
- (void)positionBannerView {
    UIView *parent = FGAdmobParentView();
    if (_bannerView == nil || parent == nil) return;
    if (_adPosition != FGAdmobAdPositionCustom) FGAdmobPositionPreset(_bannerView, parent, _adPosition);
    else FGAdmobPositionCustom(_bannerView, parent, _customAdPosition);
}

// ─── GADBannerViewDelegate (plugin `GADUBanner`) ───

- (void)bannerViewDidReceiveAd:(GADBannerView *)bannerView {
    if (bannerView != _bannerView) return;
    // Mỗi lần load/refresh: gỡ khỏi cha rồi gắn lại vào view game + đặt lại vị trí (giữ nguyên `hidden`).
    [bannerView removeFromSuperview];
    [FGAdmobParentView() addSubview:bannerView];
    [self positionBannerView];
    if (self.OnBannerAdLoaded) self.OnBannerAdLoaded();
}

- (void)bannerView:(GADBannerView *)bannerView didFailToReceiveAdWithError:(NSError *)error {
    if (bannerView != _bannerView) return;
    if (self.OnBannerAdLoadFailed) self.OnBannerAdLoadFailed([FGAdmobAdError FromNSError:error]);
}

- (void)bannerViewDidRecordClick:(GADBannerView *)bannerView {
    if (bannerView != _bannerView) return;
    if (self.OnAdClicked) self.OnAdClicked();
}

@end

#endif // FGSDK_HAS_ADMOB
