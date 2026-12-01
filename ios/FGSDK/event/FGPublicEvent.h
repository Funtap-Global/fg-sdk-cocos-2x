//
//  FGPublicEvent.h — U:Public/Common/FGPublicEvent.cs (4.1.0), mirror KA/event/FGPublicEvent.kt: event game subscribe,
//  header-only. Tên signal port rút gọn (bridge + tracking đang dùng): `FGPublicEvent::Interstitial.Clicked` ⇔
//  `FGPublicEvent.Interstitial.OnInterstitialClickedEvent` của Unity, v.v.
//  Mỗi format có BỘ event khác nhau (giữ đúng — KHÔNG thêm event thừa cho format không có):
//   - Interstitial / AppOpen: Request, Loaded, FailedToLoad, Shown, FailedToShow, Clicked, Closed
//   - Rewarded: như trên + Completed
//   - Banner / MRec: Request, Loaded, FailedToLoad, Shown, Hidden, Clicked, RevenuePaid
//  Payload 4.1.0: `Request` = **adUnitId lúc LOAD** (MAX inter/reward: mỗi tầng giá một lần); `FailedToLoad` và
//  Banner/MRec `Shown`/`Hidden` = **nil** (U:…/FGMaxAdsProvider.cs:469,1360,1386; FGAdmobAdsProvider.cs:364,998,1022)
//  — subscriber phải chịu nil. Còn lại non-nil.
//  RemoteConfig.OnRemoteConfigFetched: bản công khai cho game ở cuối file (bản nội bộ ở FGEvent::RemoteConfig).
//
#pragma once
#import <Foundation/Foundation.h>
#import "FGSignal.h"
#import "FGAdsInfo.h"
#import "../identity/FGAttribution.h" // FGUserSource

#if !defined(__OBJC__)
#error "FGPublicEvent.h là ObjC++ — chỉ include từ file .mm"
#endif

namespace FGPublicEvent {

/** Interstitial / AppOpen: KHÔNG có Hidden/RevenuePaid/Completed. */
struct FullscreenEvents {
    FGSignal1<NSString *> Request;       // adUnitId lúc load
    FGSignal1<FGAdsInfo *> Loaded;
    FGSignal1<FGAdsInfo *> FailedToLoad; // Unity: nil
    FGSignal1<FGAdsInfo *> Shown;
    FGSignal1<FGAdsInfo *> FailedToShow;
    FGSignal1<FGAdsInfo *> Clicked;
    FGSignal1<FGAdsInfo *> Closed;
};

/** Rewarded: Fullscreen + Completed. */
struct RewardedEvents {
    FGSignal1<NSString *> Request;       // adUnitId lúc load
    FGSignal1<FGAdsInfo *> Loaded;
    FGSignal1<FGAdsInfo *> FailedToLoad; // Unity: nil
    FGSignal1<FGAdsInfo *> Shown;
    FGSignal1<FGAdsInfo *> FailedToShow;
    FGSignal1<FGAdsInfo *> Clicked;
    FGSignal1<FGAdsInfo *> Closed;
    FGSignal1<FGAdsInfo *> Completed;
};

/** Banner / MRec: KHÔNG có FailedToShow/Closed/Completed; CÓ Hidden + RevenuePaid. */
struct BannerEvents {
    FGSignal1<NSString *> Request;       // adUnitId lúc load
    FGSignal1<FGAdsInfo *> Loaded;
    FGSignal1<FGAdsInfo *> FailedToLoad; // Unity: nil
    FGSignal1<FGAdsInfo *> Shown;        // Unity: nil
    FGSignal1<FGAdsInfo *> Hidden;       // Unity: nil
    FGSignal1<FGAdsInfo *> Clicked;
    FGSignal1<FGAdsInfo *> RevenuePaid;
};

inline FullscreenEvents Interstitial;
inline FullscreenEvents AppOpen;
inline RewardedEvents Rewarded;
inline BannerEvents Banner;
inline BannerEvents MRec;

/** U:Public/Common/FGPublicEvent.cs:68-71 — bắn khi FGAttribution Resolve GHI nguồn user (thường chỉ phiên cài đầu). */
namespace Attribution {
    inline FGSignal1<FGUserSource> OnUserSourceResolved;
}

/**
 * Extension port (QD10, mirror KA FGPublicEvent.Native) — native full màn cần dừng game (`native.pause` qua bridge).
 * iOS KHÔNG BAO GIỜ bắn: Unity không có native ads ngoài Android (FGNativeJni no-op). Khai để bridge 2 nền khớp nhau.
 */
namespace Native {
    inline FGSignal1<BOOL> OnPauseChanged;
}

/**
 * U:Public/Common/FGPublicEvent.cs:63-66 — bắn NGAY SAU `FGEvent::RemoteConfig::OnRemoteConfigFetched` (bản nội bộ, ads
 * nghe để chốt lại banner auto-show) → game nhận sau khi SDK đã xử lý xong.
 */
namespace RemoteConfig {
    inline FGSignal OnRemoteConfigFetched;
}

} // namespace FGPublicEvent
