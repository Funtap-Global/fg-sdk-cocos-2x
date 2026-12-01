//
//  FGEvent.h — mirror KA/event/FGEvent.kt (spec §5.1): event bus tĩnh, header-only C++ namespace.
//  Module KHÔNG tham chiếu trực tiếp nhau, giao tiếp qua đây.
//  Quy ước native (như Kotlin):
//   - Lifecycle event (multicast, nhiều subscriber) → FGSignal/FGSignal1/FGSignal2.
//   - Facade command + Func (có return / single-target) → inline std::function nullable,
//     check `if (FGEvent::X::Y)` rồi gọi (≈ Kotlin `?.invoke(...)`).
//  Kotlin FGVector2 → CGPoint (như IFGAdsProvider.h); List → std::vector; Pair<String,Int>? →
//  std::optional<std::pair<NSString *, NSInteger>>.
//
#pragma once
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "FGSignal.h"
#import "FGEventTypes.h"
#import "../util/FGSDKDefines.h"
#include <functional>
#include <optional>
#include <utility>
#include <vector>

#if !defined(__OBJC__)
#error "FGEvent.h là ObjC++ — chỉ include từ file .mm"
#endif

namespace FGEvent {

/**
 * U:Public/Common/FGEvent.cs:18-102 (4.1.0). Command/Func do FGAds gán đúng một chỗ → std::function rỗng
 * = ads CHƯA wire (config thiếu / chặn / `enabled=false` / chưa qua consent) — bridge dựa vào đây cho QD3b.
 * `group` (inter/appOpen) chọn ad unit AdMob, nil/"" = group đầu; `placement` chỉ là nhãn tracking.
 * `ResetAOAction` giữ Signal: provider bắn, FGSDKIOS nghe (event, không phải command).
 */
namespace Ads {
    inline std::function<void()> RemoveAds;
    inline FGSignal OnInitAds; // Unity khai nhưng không ai gán/gọi

    // ─── Load ───
    inline std::function<void(NSString *)> LoadInterstitial; // group
    inline std::function<void(NSString *)> LoadAppOpen;      // group
    inline std::function<void()> LoadRewarded;
    inline std::function<void()> LoadBanner;

    // ─── Show ───
    // (placement, playMode, currentLevel, group, params, onInterstitialComplete)
    inline std::function<void(NSString *, NSString *, double, NSString *, FGParams, std::function<void()>)> ShowInterstitial;
    // ⚠️ callback thưởng TRƯỚC dict — (placement, playMode, currentLevel, onRewarded, params, onFailed(reason))
    inline std::function<void(NSString *, NSString *, double, std::function<void()>, FGParams,
                              std::function<void(NSString *)>)> ShowRewarded;
    inline std::function<BOOL()> IsRewardedReady;
    inline std::function<BOOL(NSString *)> IsInterstitialReady; // group
    inline std::function<BOOL(NSString *)> IsAppOpenReady;      // group
    inline std::function<void(NSString *, NSString *, double, FGParams)> ShowBanner;
    inline std::function<void()> HideBanner;
    // (placement, playMode, currentLevel, group, params)
    inline std::function<void(NSString *, NSString *, double, NSString *, FGParams)> ShowAppOpen;
    inline FGSignal ResetAOAction;

    // ─── MREC ───
    inline std::function<void(NSString *, NSString *, double, FGParams)> ShowMRec;
    inline std::function<void(NSString *, NSString *, double, CGPoint, FGParams)> ShowMRecAt;
    inline std::function<void(NSString *, NSString *, double, NSInteger, FGParams)> ShowMRecPreset;
    inline std::function<void(CGPoint)> UpdateMRecPosition;
    inline std::function<void(NSInteger)> UpdateMRecPositionPreset;
    inline std::function<void()> HideMRec;
    inline std::function<void()> DestroyMRec;
    inline std::function<void()> LoadMRec;
    inline std::function<BOOL()> IsMRecReady;

    // ─── Native advance (U:FGEvent.cs:81-102) — FGAds gán cùng lúc với phần trên. Tham số đầu = group
    // (admob.native.fullscreen[]/inline[].group), KHÔNG fallback group đầu. iOS: thân hàm no-op (xem FGAds.mm).
    inline std::function<BOOL()> IsNativeAdsAvailable;
    inline std::function<void(NSString *)> LoadNativeAd;
    inline std::function<BOOL(NSString *)> IsNativeAdReady;
    // (group, playMode, level, placement, onClosed)
    inline std::function<void(NSString *, NSString *, double, NSString *, std::function<void()>)> ShowNativeInter;
    // (group, playMode, level, placement)
    inline std::function<void(NSString *, NSString *, double, NSString *)> ShowNativeInline;
    inline std::function<void(NSString *)> HideNativeAd;
    // (group, expanded) — chỉ banner collapsible.
    inline std::function<void(NSString *, BOOL)> SetNativeExpanded;
    inline std::function<BOOL(NSString *)> IsNativeExpanded;
}

namespace Tracking {
    inline FGSignal2<BOOL, BOOL> OnInitTracking; // (isConsent, isATTAuthorized)
    // 4.1.0: tham số = DANH TÍNH provider (orchestrator đánh dấu theo tên, không đếm số) — U:FGEvent.cs:219-224.
    inline FGSignal1<ProviderType> OnProviderReady;
    inline FGSignal OnAllProvidersReady;
    inline std::function<void(NSString *, FGParams)> LogEventWithParams;
    inline std::function<void(NSString *, FGParams, ProviderType)> LogEventWithProvider;
    inline std::function<void(NSString *, FGParams, std::vector<ProviderType>)> LogEventWithProviders;
    inline std::function<void(NSString *)> LogEvent;
    inline std::function<void(NSString *, ProviderType)> LogEventProvider;
    inline std::function<void(NSString *, std::vector<ProviderType>)> LogEventProviders;
    inline std::function<void(FGParams)> SetUserProperties;
    // Không ai gán (Unity FGTracking cũng không nối) — đường chết, giữ cho đủ bus.
    inline std::function<void(BOOL)> SetConsent;
    // spec §8 — ad revenue → AppsFlyer logAdRevenue. Hook set bởi AppsFlyer provider lúc init
    // (null = AppsFlyer tắt/chưa init → no-op, tự nhiên thành guard APPSFLYER_SDK_ENABLE).
    // (network, isAdmob, currency, revenue, format, adUnit)
    inline std::function<void(NSString *, BOOL, NSString *, double, NSString *, NSString *)> LogAdRevenue;

    // Event riêng AppLovin (`game_shop_enter`), không đi LogEvent. Gán bởi service AppLovin lúc tracking init, gỡ lúc
    // stop (U:FGEvent.cs:244-249). null = chưa gán → FGSDKIOS LogShopEnter no-op.
    inline std::function<void()> LogShopEnter;
}

namespace IAP {
    // (productId, location, playMode, level, offerId?, callback(success, transactionId/reason)) — mirror Kotlin.
    // offerId = lệch Unity có chủ ý (nil/"" = offer đang hiện ở GetProductPrice).
    inline std::function<void(NSString *, NSString *, NSString *, NSInteger, NSString *,
                              std::function<void(BOOL, NSString *)>)> BuyProduct;
    // U:FGEvent.cs IAP.Purchase (4.1.1-beta.2) — (productId, location, playMode, level, offerId?, callback(status, message)).
    // Callback có thể chạy NHIỀU lần: Pending (giữ lượt mua) rồi Success / lỗi.
    inline std::function<void(NSString *, NSString *, NSString *, NSInteger, NSString *,
                              std::function<void(FGPurchaseStatus, NSString *)>)> Purchase;
    // Lệch Unity có chủ ý — giá gốc + ưu đãi + offer (dict khớp Kotlin FGProductInfo.ToMap); nil = chưa init / không có.
    inline std::function<NSDictionary *(NSString *)> GetProductInfo;
    // Unity `Func<string,string,bool> PurchaseHandler` — port lưu dạng ASYNC (productId, orderId, done(granted)) để bridge
    // chờ script trả lời; facade bọc bản sync (BOOL) vào đây. Rỗng = game chưa đặt handler.
    inline std::function<void(NSString *, NSString *, std::function<void(BOOL)>)> PurchaseHandler;
    // Facade bắn sau mỗi lần đặt / bỏ handler → IAP manager đưa đơn in-flight về held rồi giao lại đơn đang giữ.
    inline FGSignal PurchaseHandlerChanged;
    inline std::function<NSString *(NSString *)> GetProductTitle;
    inline std::function<NSString *(NSString *)> GetProductPrice;
    inline std::function<void(std::function<void(BOOL)>)> RestorePurchase;
    inline std::function<BOOL(NSString *)> IsPurchased;
    inline std::function<NSInteger(NSString *)> GetPurchaseCount;
    // spec §11 — callback game subscribe (Action). Manager fire, game nghe qua FGSDKIAP facade.
    inline FGSignal1<BOOL> OnIAPInitialized;
    inline FGSignal1<NSString *> OnPurchaseProcessing;
    inline FGSignal2<NSString *, NSString *> OnPurchaseCompleted;   // (productId, transactionId)
    inline FGSignal2<NSString *, NSString *> OnPurchaseFailed;      // (productId, reason)
    inline FGSignal1<BOOL> OnRestorePurchasesCompleted;
}

namespace RemoteConfig {
    inline std::function<NSInteger(NSString *, NSInteger)> GetInt;
    inline std::function<BOOL(NSString *, BOOL)> GetBool;
    inline std::function<NSString *(NSString *, NSString *)> GetString;
    inline std::function<NSString *(NSString *)> GetJson; // trả nil = null; deserialize T ở tầng wrapper (spec §10, quirk 17)
    inline std::function<BOOL()> IsRemoteConfigReady;
    inline FGSignal OnRemoteConfigFetched;
}

namespace InitEvent {
    inline FGSignal OnSDKReady;
    // U:FGEvent.cs:203 (4.1.1-beta.1) — Firebase đã sẵn sàng (set trước khi bắn FirebaseInitComplete). Ai đăng ký muộn
    // (RemoteConfig) đọc cờ này để chạy ngay thay vì chờ event đã qua. Chỉ chạm trên main.
    inline bool FirebaseReady = false;
    inline FGSignal FirebaseInitComplete;
    inline FGSignal AppsFlyerInitComplete;
    inline FGSignal ApplovinInitComplete;
    inline FGSignal1<BOOL> ConsentInitComplete;
    inline FGSignal1<BOOL> OnInterInitComplete;
    inline FGSignal1<BOOL> OnBannerInitComplete;
    inline FGSignal1<BOOL> OnRewardInitComplete;
    inline FGSignal1<BOOL> OnAppOpenInitComplete;
}

namespace Network {
    inline FGSignal OnNetworkRestored;
    inline FGSignal OnNetworkLost;
}

namespace Consent {
    inline FGSignal OnConsentSuccess;
    inline FGSignal OnConsentFailed;
}

namespace Deeplink {
    // Kotlin `(() -> Pair<String, Int>?)?` — nullopt = chưa có deeplink
    inline std::function<std::optional<std::pair<NSString *, NSInteger>>()> OnRequestDeepLink;
    inline FGSignal2<NSString *, NSInteger> OnDeferredDeepLinkReceived;
}

} // namespace FGEvent
