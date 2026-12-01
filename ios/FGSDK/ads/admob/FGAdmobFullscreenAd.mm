//
//  FGAdmobFullscreenAd.mm — xem header. GMA iOS ~> 13.0 (chữ ký soát theo header 13.11).
//
#import "FGAdmobFullscreenAd.h"
#import "../../util/FGSDKDefines.h" // FGSDK_HAS_ADMOB (subspec AdMob)
#import "../../util/FGMainThreadDispatcher.h"
#import "../../util/FGViewControllerTracker.h"

#if FGSDK_HAS_ADMOB
#import <GoogleMobileAds/GoogleMobileAds.h>
#endif

@implementation FGAdmobAdError

- (instancetype)initWithCode:(NSInteger)code message:(NSString *)message {
    if ((self = [super init])) {
        _Code = code;
        _Message = [message copy];
    }
    return self;
}

+ (FGAdmobAdError *)FromNSError:(NSError *)error {
    if (error == nil) return nil;
    return [[FGAdmobAdError alloc] initWithCode:error.code message:error.localizedDescription];
}

@end

@implementation FGAdmobAdValue

- (instancetype)initWithValueMicros:(int64_t)valueMicros currencyCode:(NSString *)currencyCode {
    if ((self = [super init])) {
        _ValueMicros = valueMicros;
        _CurrencyCode = [currencyCode copy];
    }
    return self;
}

+ (int64_t)MicrosFromDecimal:(NSDecimalNumber *)value {
    if (value == nil) return 0;
    return [value decimalNumberByMultiplyingByPowerOf10:6].longLongValue;
}

@end

@implementation FGAdmobReward

- (instancetype)initWithAmount:(double)amount type:(NSString *)type {
    if ((self = [super init])) {
        _Amount = amount;
        _Type = [type copy];
    }
    return self;
}

@end

#if FGSDK_HAS_ADMOB

UIViewController *FGAdmobGameViewController(void) {
    id<UIApplicationDelegate> delegate = UIApplication.sharedApplication.delegate;
    UIWindow *window = nil;
    // `window` là @optional trong UIApplicationDelegate.
    if (delegate != nil && [delegate respondsToSelector:@selector(window)]) window = delegate.window;
    if (window == nil) window = [FGViewControllerTracker keyWindow];
    return window.rootViewController;
}

typedef NS_ENUM(NSInteger, FGAdmobFullscreenKind) {
    FGAdmobFullscreenKindInterstitial,
    FGAdmobFullscreenKindRewarded,
    FGAdmobFullscreenKindAppOpen,
};

/// Ad đang hiện: giữ wrapper sống tới lúc đóng / hiện lỗi (xem `Destroy`).
static NSMutableSet *FGAdmobPresenting(void) {
    static NSMutableSet *set = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [NSMutableSet set]; });
    return set;
}

@interface FGAdmobFullscreenAd () <GADFullScreenContentDelegate>
- (instancetype)initWithAd:(id<GADFullScreenPresentingAd>)ad kind:(FGAdmobFullscreenKind)kind;
@end

@implementation FGAdmobFullscreenAd {
    id<GADFullScreenPresentingAd> _ad;
    FGAdmobFullscreenKind _kind;
    BOOL _canShowAd;
}

- (instancetype)initWithAd:(id<GADFullScreenPresentingAd>)ad kind:(FGAdmobFullscreenKind)kind {
    if ((self = [super init])) {
        _ad = ad;
        _kind = kind;
        _canShowAd = YES;
        ad.fullScreenContentDelegate = self; // weak phía GMA — wrapper được slot giữ

        __weak FGAdmobFullscreenAd *weakSelf = self;
        GADPaidEventHandler paid = ^(GADAdValue *_Nonnull value) {
            FGAdmobFullscreenAd *s = weakSelf;
            if (s == nil || s.OnAdPaid == nil) return;
            s.OnAdPaid([[FGAdmobAdValue alloc] initWithValueMicros:[FGAdmobAdValue MicrosFromDecimal:value.value]
                                                       currencyCode:value.currencyCode]);
        };
        switch (kind) {
            case FGAdmobFullscreenKindInterstitial: ((GADInterstitialAd *)ad).paidEventHandler = paid; break;
            case FGAdmobFullscreenKindRewarded:     ((GADRewardedAd *)ad).paidEventHandler = paid; break;
            case FGAdmobFullscreenKindAppOpen:      ((GADAppOpenAd *)ad).paidEventHandler = paid; break;
        }
    }
    return self;
}

- (BOOL)CanShowAd { return _canShowAd; }

- (void)Show { [self ShowWithReward:nil]; }

- (void)ShowWithReward:(void (^)(FGAdmobReward *))onUserEarnedReward {
    _canShowAd = NO;
    void (^onReward)(FGAdmobReward *) = [onUserEarnedReward copy];
    [FGMainThreadDispatcher enqueue:^{
        // Plugin iOS present từ unityGLViewController (VC gốc của game), không phải VC trên cùng.
        UIViewController *vc = FGAdmobGameViewController();
        [FGAdmobPresenting() addObject:self];
        switch (self->_kind) {
            case FGAdmobFullscreenKindInterstitial:
                [(GADInterstitialAd *)self->_ad presentFromRootViewController:vc];
                break;
            case FGAdmobFullscreenKindAppOpen:
                [(GADAppOpenAd *)self->_ad presentFromRootViewController:vc];
                break;
            case FGAdmobFullscreenKindRewarded: {
                GADRewardedAd *rewarded = (GADRewardedAd *)self->_ad;
                __weak GADRewardedAd *weakAd = rewarded;
                [rewarded presentFromRootViewController:vc userDidEarnRewardHandler:^{
                    GADAdReward *r = weakAd.adReward;
                    if (onReward) onReward([[FGAdmobReward alloc] initWithAmount:r.amount.doubleValue type:r.type]);
                }];
                break;
            }
        }
    }];
}

/**
 * Chỉ hạ cờ (như `destroy()` rỗng của plugin Java). Provider bỏ wrapper ngay sau đó (slot nhận ad mới) → GMA ad được
 * nhả khi wrapper chết; riêng ad đang hiện được `FGAdmobPresenting` giữ tới khi đóng để callback Closed vẫn về
 * (LỆCH CÓ CHỦ Ý — xem notes iAG4 §5: plugin iOS nhả hẳn native object, ad đang hiện mất callback).
 */
- (void)Destroy { _canShowAd = NO; }

// ─── GADFullScreenContentDelegate ───

- (void)adDidRecordImpression:(id<GADFullScreenPresentingAd>)ad {
    if (self.OnAdImpressionRecorded) self.OnAdImpressionRecorded();
}

- (void)adDidRecordClick:(id<GADFullScreenPresentingAd>)ad {
    if (self.OnAdClicked) self.OnAdClicked();
}

- (void)adDidDismissFullScreenContent:(id<GADFullScreenPresentingAd>)ad {
    if (self.OnAdFullScreenContentClosed) self.OnAdFullScreenContentClosed();
    [FGAdmobPresenting() removeObject:self];
}

- (void)ad:(id<GADFullScreenPresentingAd>)ad didFailToPresentFullScreenContentWithError:(NSError *)error {
    if (self.OnAdFullScreenContentFailed) self.OnAdFullScreenContentFailed([FGAdmobAdError FromNSError:error]);
    [FGAdmobPresenting() removeObject:self];
}

// ─── Load (`X.Load(adUnitId, new AdRequest(), (ad, error) => …)`) ───

+ (void)LoadInterstitial:(NSString *)adUnitId callback:(FGAdmobFullscreenLoadCallback)callback {
    FGAdmobFullscreenLoadCallback cb = [callback copy];
    [FGMainThreadDispatcher enqueue:^{
        [GADInterstitialAd loadWithAdUnitID:adUnitId
                                    request:[GADRequest request]
                          completionHandler:^(GADInterstitialAd *_Nullable ad, NSError *_Nullable error) {
            FGAdmobFullscreenAd *w = (ad != nil && error == nil)
                ? [[FGAdmobFullscreenAd alloc] initWithAd:ad kind:FGAdmobFullscreenKindInterstitial] : nil;
            cb(w, [FGAdmobAdError FromNSError:error]);
        }];
    }];
}

+ (void)LoadRewarded:(NSString *)adUnitId callback:(FGAdmobFullscreenLoadCallback)callback {
    FGAdmobFullscreenLoadCallback cb = [callback copy];
    [FGMainThreadDispatcher enqueue:^{
        [GADRewardedAd loadWithAdUnitID:adUnitId
                                request:[GADRequest request]
                      completionHandler:^(GADRewardedAd *_Nullable ad, NSError *_Nullable error) {
            FGAdmobFullscreenAd *w = (ad != nil && error == nil)
                ? [[FGAdmobFullscreenAd alloc] initWithAd:ad kind:FGAdmobFullscreenKindRewarded] : nil;
            cb(w, [FGAdmobAdError FromNSError:error]);
        }];
    }];
}

+ (void)LoadAppOpen:(NSString *)adUnitId callback:(FGAdmobFullscreenLoadCallback)callback {
    FGAdmobFullscreenLoadCallback cb = [callback copy];
    [FGMainThreadDispatcher enqueue:^{
        // GMA 12+: AppOpen không còn tham số orientation.
        [GADAppOpenAd loadWithAdUnitID:adUnitId
                               request:[GADRequest request]
                     completionHandler:^(GADAppOpenAd *_Nullable ad, NSError *_Nullable error) {
            FGAdmobFullscreenAd *w = (ad != nil && error == nil)
                ? [[FGAdmobFullscreenAd alloc] initWithAd:ad kind:FGAdmobFullscreenKindAppOpen] : nil;
            cb(w, [FGAdmobAdError FromNSError:error]);
        }];
    }];
}

@end

@implementation FGAdmobMobileAds

+ (void)Initialize:(dispatch_block_t)onComplete onFailed:(void (^)(NSString *))onFailed {
    dispatch_block_t done = [onComplete copy];
    void (^fail)(NSString *) = [onFailed copy];
    [FGMainThreadDispatcher enqueue:^{
        @try {
            [GADMobileAds.sharedInstance startWithCompletionHandler:^(GADInitializationStatus *_Nonnull status) {
                done();
            }];
        } @catch (NSException *e) {
            fail(e.reason ?: e.name ?: @"GADMobileAds start exception");
        }
    }];
}

@end

#endif // FGSDK_HAS_ADMOB
