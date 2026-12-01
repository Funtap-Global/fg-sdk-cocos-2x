//
//  FGSDKIOS.h — entry point + facade công khai. Mirror 1:1:
//    KA/FGSDK.kt (init flow spec §2) + FGSDK{Ads,Tracking,RemoteConfig,IAP,Deeplink}.kt (spec §4).
//  Kotlin `object FGSDK` + extension fun → ObjC class chỉ có class methods (+). Tên method GIỮ
//  VERBATIM theo Kotlin (LogEvent, ShowInterstitial, GetRemoteConfigInt...) để mirror rõ ràng.
//  ⚠️ Header ObjC++ (chứa std::vector, FGParams, CGPoint) — chỉ include từ file .mm.
//
#pragma once
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "ads/OpenAppAction.h"
#import "event/FGEventTypes.h"     // ProviderType
#import "identity/FGAttribution.h" // FGUserSource
#import "util/FGSDKDefines.h"      // FGParams
#include <vector>

#if !defined(__OBJC__)
#error "FGSDKIOS.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

/// U:FGSDK.SetPurchaseHandler `Func<string, string, bool>` — (productId, orderId) → YES = game đã cộng đồ.
typedef BOOL (^FGPurchaseHandler)(NSString *productId, NSString *orderId);
/// Bản async (bridge): gọi `done(granted)` đúng 1 lần khi game trả lời.
typedef void (^FGPurchaseHandlerAsync)(NSString *productId, NSString *orderId, void (^done)(BOOL granted));

@interface FGSDKIOS : NSObject

// ── Vòng đời / core (U:Public/FGSDK.cs 4.1.0) ────────────────────────────────
/// = FGSDK.init(context) bên Android. iOS không cần Context (README adaptation).
/// Gọi lúc app khởi động (AppDelegate / FGBridge.install). Idempotent: InitSDK chạy 1 lần/tiến trình (như `Start` của
/// GameObject DontDestroyOnLoad) — gọi lại không khởi tạo lại.
+ (void)initSDK;

/// U:FGSDK.cs:21 — YES SAU khi init_sdk được lên lịch (ready thật hoặc timeout 20s ép ready).
@property (class, nonatomic, readonly) BOOL isInit;

/// FGSDK.SDK_VERSION = FGConstValue.SdkVersion ("4.1.5").
@property (class, nonatomic, readonly) NSString *sdkVersion;

// ── Identity (U:Public/Common/FGIdentity.cs) ────────────────────────────────────
/// `user_id` UUID v4 chữ thường (= AF Customer User ID, Firebase user id, MAX user id). "" trước initSDK.
+ (NSString *)GetUserId;

// ── Attribution (U:FGSDK.cs:551-571) ────────────────────────────────────────────
/// Người chơi đến từ campaign UA (AppsFlyer `af_status = Non-organic`).
+ (BOOL)IsFromUACampaign;
/// Unknown = AppsFlyer chưa trả kết quả, chưa kết luận được (phiên cài đầu có thể vài giây sau init).
/// Bridge gửi số 0/1/2 → wrapper map "Unknown"|"Organic"|"Campaign".
+ (FGUserSource)GetUserSource;
+ (NSString *)GetMediaSource;   // mặc định ""
+ (NSString *)GetCampaignName;  // mặc định ""

// ── First Ad eCPM (U:FGSDK.cs:27-58) ─────────────────────────────────────────────
/// ⚠️7: "eCPM" thật ra là revenue/impression USD (không ×1000). Provider ads gọi Record* ở revenue-paid của
/// inter/reward (MAX `ad.revenue`; AdMob `valueMicros / 1000000f`). Ghi 1 lần/máy (đã có key → bỏ qua).
+ (void)RecordFirstInterEcpm:(double)revenue;
+ (void)RecordFirstRewardEcpm:(double)revenue;
/// Chưa ghi / parse lỗi → -1.
+ (double)GetFirstInterEcpm;
+ (double)GetFirstRewardEcpm;

// ── Consent / privacy (U:Public/Consent/FGConsentManager.cs:262-330) ────────────
/// Form "Privacy settings" của UMP. Chỉ hiện khi UMP yêu cầu (Required); ngược lại callback NO. Callback main thread.
+ (void)ShowPrivacyOptionsForm:(void (^ _Nullable)(BOOL shown))onFormShown;
/// YES = nên hiện nút privacy trong Settings (form có sẵn hoặc user đã Obtained).
+ (BOOL)IsConsentFormAvailable;
+ (BOOL)CanRequestAds;
+ (BOOL)HasConsentForAds;
/// Chỉ để test.
+ (void)ResetConsentState;

// ── Remove ads state (U:Public/Common/FGInternalData.cs) ───────────────────────
+ (BOOL)IsRemoveAds;

/// Mở **Mediation Debugger** của AppLovin MAX (mirror `MaxSdk.ShowMediationDebugger()` bên Unity,
/// và `FGSDK.showMediationDebugger()` bên Android). QA soi adapter/ad unit/waterfall trên máy thật.
/// KHÔNG phải API phát hành. MAX chưa init / app build không kèm subspec MAX thì bỏ qua (chỉ log), không crash.
+ (void)showMediationDebugger;

/// Ad Inspector của AdMob (QA, Q24 — mirror `FGSDK.OpenAdInspector()` Android, U:Ads/Native/FGNativeAdsRouter.cs:757).
/// iOS: no-op im lặng y Unity — router gọi `FGNativeJni.OpenAdInspector()` vốn rỗng ngoài Android
/// (U:Ads/Native/FGNativeJni.cs:239-243); Unity iOS không gọi `GADMobileAds presentAdInspectorFromViewController:`.
+ (void)OpenAdInspector;

/// spec §4/§7.5 — FGSDK.openAppAction. Nguồn chân lý ở FGAds; đây chỉ delegate.
@property (class, nonatomic) OpenAppAction openAppAction;

// ── §4.1 Tracking / Analytics (U:Public/FGSDK.cs:60-327 4.1.0) ──────────────────
/// ⚠️ Overload KHÔNG chỉ định provider = CHỈ Firebase (quirk 9 / spec §4.1).
/// Kiểu số convenience = chữ ký C# 4.1.0 (QD4): C# int → NSInteger (Firebase int_value), long → int64_t, double → double.
+ (void)LogEvent:(NSString *)eventName;
+ (void)LogEvent:(NSString *)eventName parameters:(FGParams)parameters;
+ (void)LogEvent:(NSString *)eventName provider:(ProviderType)provider;
+ (void)LogEvent:(NSString *)eventName providers:(std::vector<ProviderType>)providers;
+ (void)LogEvent:(NSString *)eventName parameters:(FGParams)parameters provider:(ProviderType)provider;
+ (void)LogEvent:(NSString *)eventName parameters:(FGParams)parameters providers:(std::vector<ProviderType>)providers;

+ (void)SetUserProperties:(FGParams)userProperties;

// Convenience logs — event/param key VERBATIM §4.1. additionalParams merge cuối.
+ (void)LogLevelStart:(NSInteger)level playCount:(NSInteger)playCount loseCount:(NSInteger)loseCount
             playMode:(NSString *)playMode additionalParams:(FGParams _Nullable)additionalParams;
/// playDuration: C# long (số nguyên, Firebase int_value).
+ (void)LogLevelEnd:(NSInteger)level playCount:(NSInteger)playCount loseCount:(NSInteger)loseCount
           playMode:(NSString *)playMode playDuration:(int64_t)playDuration success:(BOOL)success
             reason:(NSString *)reason additionalParams:(FGParams _Nullable)additionalParams;
/// amount / balance: C# int (số nguyên).
+ (void)LogEarnResource:(NSString *)playMode level:(NSInteger)level itemType:(NSString *)itemType
                   name:(NSString *)name amount:(NSInteger)amount earnPlacement:(NSString *)earnPlacement
                   item:(NSString *)item booster:(NSString *)booster balance:(NSInteger)balance
       additionalParams:(FGParams _Nullable)additionalParams;
+ (void)LogSpendResource:(NSString *)playMode level:(NSInteger)level itemType:(NSString *)itemType
                    name:(NSString *)name amount:(NSInteger)amount spendPlacement:(NSString *)spendPlacement
             spendReason:(NSString *)spendReason item:(NSString *)item booster:(NSString *)booster
                 balance:(NSInteger)balance additionalParams:(FGParams _Nullable)additionalParams;
+ (void)LogTutorial:(NSString *)actionName actionValue:(NSString *)actionValue
   additionalParams:(FGParams _Nullable)additionalParams;
/// U:FGSDK.cs:224-236 — user mở shop → `game_shop_enter` CHỈ sang AppLovin (không sinh event Firebase). Tracking chưa
/// init (trước consent) hoặc MAX chưa init → bỏ qua im lặng (y Unity).
+ (void)LogShopEnter;
+ (void)LogLoadingStart:(NSString *)placement additionalParams:(FGParams _Nullable)additionalParams;
+ (void)LogLoadingEnd:(NSString *)placement isLoad:(BOOL)isLoad loadTime:(double)loadTime
     additionalParams:(FGParams _Nullable)additionalParams;
/// level: C# double (số thực).
+ (void)LogIAPShow:(NSString *)playMode level:(double)level location:(NSString *)location
              type:(NSString *)type productId:(NSString *)productId
  additionalParams:(FGParams _Nullable)additionalParams;
+ (void)LogIAPClick:(NSString *)playMode level:(double)level location:(NSString *)location
               type:(NSString *)type productId:(NSString *)productId
   additionalParams:(FGParams _Nullable)additionalParams;

// ── §4.2 Ads (U:Public/FGSDK.cs:329-397 4.1.0) ──────────────────────────────────
// Bus rỗng (ads CHƯA wire: config thiếu / chặn / `enabled=false` / chưa consent) → no-op, getter NO — giữ 100% Unity:
// ShowInterstitial KHÔNG gọi callback, ShowRewarded KHÔNG gọi onFailed (⚠️Q6/⚠️12; QD3b sửa ở tầng bridge).
// `group` (inter/appOpen) chọn ad unit AdMob, "" = group đầu, MAX bỏ qua; `placement` chỉ để tracking.
+ (void)LoadInterstitial:(NSString *)group;
+ (void)LoadAppOpen:(NSString *)group;
+ (void)LoadBanner;
+ (BOOL)IsInterstitialReady:(NSString *)group;
+ (BOOL)IsAppOpenReady:(NSString *)group;
/// ⚠️ 4.1.0 chèn `group` TRƯỚC parameters.
+ (void)ShowInterstitial:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
                   group:(NSString *)group parameters:(FGParams _Nullable)parameters
  onInterstitialComplete:(void (^_Nullable)(void))onInterstitialComplete;
/// ⚠️ onRewarded TRƯỚC parameters. Đúng MỘT trong `onRewarded` / `onFailed(reason)` chạy, một lần. Reason: `disabled`
/// (ads chưa Ready / format tắt) · `not_ready` · `sdk_not_ready` · `user_closed` · `display_failed`.
+ (void)ShowRewarded:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
          onRewarded:(void (^_Nullable)(void))onRewarded parameters:(FGParams _Nullable)parameters
            onFailed:(void (^_Nullable)(NSString *reason))onFailed;
+ (BOOL)IsRewardedReady;
+ (void)LoadRewarded;
/// 4.1.0: KHÔNG tự Load — banner hiện khi có provider load xong (autoLoad hoặc LoadBanner).
+ (void)ShowBanner:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
        parameters:(FGParams _Nullable)parameters;
+ (void)HideBanner;
/// ⚠️ 4.1.0 chèn `group` TRƯỚC parameters.
+ (void)ShowAppOpen:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
              group:(NSString *)group parameters:(FGParams _Nullable)parameters;

// ── §4.3 MREC ────────────────────────────────────────────────────────────────
+ (void)LoadMRec;
/// vị trí mặc định Centered.
+ (void)ShowMRec:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
      parameters:(FGParams _Nullable)parameters;
/// preset theo provider đang giữ MRec. MAX (enum Unity): 0 TopLeft · 1 TopCenter · 2 TopRight · 3 Centered ·
/// 4 CenterLeft · 5 CenterRight · 6 BottomLeft · 7 BottomCenter · 8 BottomRight. AdMob (AdPosition GMA):
/// 0 Top · 1 Bottom · 2 TopLeft · 3 TopRight · 4 BottomLeft · 5 BottomRight · 6 Center.
+ (void)ShowMRec:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
      adPosition:(NSInteger)adPosition parameters:(FGParams _Nullable)parameters;
/// bám toạ độ màn hình (FGVector2 → CGPoint).
+ (void)ShowMRec:(NSString *)placement playMode:(NSString *)playMode currentLevel:(double)currentLevel
       screenPos:(CGPoint)screenPos parameters:(FGParams _Nullable)parameters;
+ (void)UpdateMRecPosition:(CGPoint)screenPos;
+ (void)UpdateMRecPositionPreset:(NSInteger)adPosition;
+ (void)HideMRec;
+ (void)DestroyMRec;
+ (BOOL)IsMRecReady;
/// (300*scale, 250*scale) px — spec §4.3/§7.7.
+ (CGPoint)GetMRecSize;

// ── Native advance (U:FGSDK.cs:469-523 — Unity "Android only") ───────────────────
// iOS: Unity không có native (validator chặn "native" trong providers.ios, router không có AAR) ⇒ đúng hợp đồng:
// IsNativeAdsAvailable/IsNativeAdReady/IsNativeExpanded = NO, ShowNativeInter gọi onClosed ngay, còn lại no-op.
+ (BOOL)IsNativeAdsAvailable;
+ (void)LoadNativeAd:(NSString *)group;
+ (BOOL)IsNativeAdReady:(NSString *)group;
/// onClosed LUÔN chạy (delegate rỗng → gọi ngay, U:FGSDK.cs:491-495).
+ (void)ShowNativeInter:(NSString *)group playMode:(NSString *)playMode level:(double)level
              placement:(NSString *)placement onClosed:(void (^_Nullable)(void))onClosed;
+ (void)ShowNativeInline:(NSString *)group playMode:(NSString *)playMode level:(double)level
               placement:(NSString *)placement;
+ (void)HideNativeAd:(NSString *)group;
+ (void)SetNativeExpanded:(NSString *)group expanded:(BOOL)expanded;
+ (BOOL)IsNativeExpanded:(NSString *)group;

/// Extension cũ của port (bridge `removeAds`) — alias của ActivateRemoveAds (cùng sửa QD3).
+ (void)RemoveAds;

// ── §4.4 RemoteConfig (U:FGSDK.cs:525-576 + FGEvent.RemoteConfig.Get*) ──────────
/// Getter chưa nối / chưa ready → default; getter ném → default + Warning (verbatim, kể cả chữ "int" ở cả 3 hàm).
+ (NSInteger)GetRemoteConfigInt:(NSString *)key defaultValue:(NSInteger)defaultValue;
+ (BOOL)GetRemoteConfigBool:(NSString *)key defaultValue:(BOOL)defaultValue;
+ (NSString *)GetRemoteConfigString:(NSString *)key defaultValue:(NSString *)defaultValue;
+ (BOOL)IsRemoteConfigReady;

// ── §4.5 IAP ─────────────────────────────────────────────────────────────────
/// U:FGSDK.cs:581-584 — `FGEvent.Ads.RemoveAds?.Invoke()`; handler ở FGAds idempotent: set cờ + HideBanner.
/// SỬA (QD3): ads chưa wire (restore IAP lúc mở app, config thiếu/chặn/`enabled=false`) → VẪN lưu cờ remove-ads.
+ (void)ActivateRemoveAds;
/// API cũ: (YES, transactionId) khi đã giao; (NO, lý do) khi lỗi. Thanh toán hoãn (Ask to Buy) → im lặng chờ (không trả NO),
/// tiền về trong phiên thì cùng callback nhận YES. IAP không có → (NO, "IAP module not available").
+ (void)BuyProduct:(NSString *)productId location:(NSString *)location playMode:(NSString *)playMode
             level:(NSInteger)level result:(void (^ _Nullable)(BOOL success, NSString *transactionId))result;
/// Lệch Unity có chủ ý: như trên + chọn offer (nil/"" = offer đang hiện ở GetProductPrice; khác ⇒ phải có trong
/// `GetProductInfo.offers`, không thì (NO, "Offer not found")).
+ (void)BuyProduct:(NSString *)productId location:(NSString *)location playMode:(NSString *)playMode
             level:(NSInteger)level offerId:(NSString *_Nullable)offerId
            result:(void (^ _Nullable)(BOOL success, NSString *transactionId))result;
/// U:FGSDK.cs Purchase (4.1.1-beta.2) — callback có thể chạy NHIỀU lần: `Pending` ("Purchase deferred: waiting for
/// payment") rồi `Success` ("Buy Success") / lỗi. Callback trên main. IAP không có → (NotInitialized, "IAP module not available").
+ (void)Purchase:(NSString *)productId location:(NSString *)location playMode:(NSString *)playMode
           level:(NSInteger)level result:(void (^ _Nullable)(FGPurchaseStatus status, NSString *message))result;
/// Lệch Unity có chủ ý: như trên + chọn offer (xem BuyProduct:…offerId:).
+ (void)Purchase:(NSString *)productId location:(NSString *)location playMode:(NSString *)playMode
           level:(NSInteger)level offerId:(NSString *_Nullable)offerId
          result:(void (^ _Nullable)(FGPurchaseStatus status, NSString *message))result;
/// U:FGSDK.cs SetPurchaseHandler (4.1.1-beta.3) — nhận đơn đã trả tiền mà không có lượt mua nào chờ (mở app lại, mất mạng,
/// Ask to Buy duyệt muộn...). YES = đã cộng đồ → SDK finishTransaction; NO / chưa đặt → SDK GIỮ đơn (chưa finish) và giao
/// lại lúc đặt handler / mua lại gói đó. Gọi lại = thay handler; nil = bỏ. Handler chạy trên main.
+ (void)SetPurchaseHandler:(FGPurchaseHandler _Nullable)handler;
/// Như trên nhưng trả lời bất đồng bộ (bridge). Đơn chờ trả lời không bị giữ/confirm; đặt handler lần nữa (kể cả nil) →
/// đơn đang chờ quay về giữ rồi giao lại; `done(YES)` muộn của lượt hỏi cũ mà đơn chưa giao vẫn confirm, `done(NO)` muộn bị bỏ.
+ (void)SetPurchaseHandlerAsync:(FGPurchaseHandlerAsync _Nullable)handler;
+ (void)RestorePurchases:(void (^_Nullable)(BOOL success))callback;
+ (BOOL)ProductIsPurchased:(NSString *)productId;
+ (NSInteger)GetProductPurchaseCount:(NSString *)productId;
+ (NSString *)GetProductTitle:(NSString *)productId;
/// ⚠️ localizedPriceString đã format kèm ký hiệu tiền tệ, KHÔNG phải số.
+ (NSString *)GetProductPrice:(NSString *)productId;
/// Lệch Unity có chủ ý: giá gốc + ưu đãi + offer — cùng key với Android (productId, type, title, currency, price,
/// priceMicros, originalPrice, originalPriceMicros, hasDiscount, discountPercent, offerId, offers). nil = chưa init / không có.
/// iOS: `price` luôn là giá thường (StoreKit 1 không biết user có đủ điều kiện giá giới thiệu) — intro nằm trong `offers`.
+ (nullable NSDictionary *)GetProductInfo:(NSString *)productId;

// ── §4.6 Deeplink ────────────────────────────────────────────────────────────
/// ProcessCallbackToGame (one-shot). nil khi chưa có / guard action==""||value==0 (quirk 2).
/// Trả @[action(NSString), @(value)(NSNumber)] hoặc nil (mirror Pair<String,Int>?).
+ (NSArray * _Nullable)GetDeeplinkResult;

/// Host app / FGBridge forward URL (openURL) — mirror HandleDeepLinkIntent bên Android.
+ (void)handleOpenURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
