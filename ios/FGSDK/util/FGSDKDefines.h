//
//  FGSDKDefines.h — guard macro + typedef chung. Mirror define Unity / BuildConfig Android.
//  Macro *_ENABLE: default BẬT (=1), tắt bằng GCC_PREPROCESSOR_DEFINITIONS của project tích hợp.
//  FGSDK_HAS_*: do subspec podspec quyết (xem khối bên dưới).
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGSDK iOS là ObjC++ — chỉ include từ file .mm"
#endif

// ── Consent + mạng quảng cáo đóng gói (Phase 21, QD21.2 / QD21.5 / QD21.6) ──────────────────────────────────
// Unity có 3 define riêng: GOOGLE_MOBILE_ADS_ENABLE (plugin GMA ⇒ UMP consent), ADMOB_SDK_ENABLE (provider AdMob),
// APPLOVIN_MAX_ENABLE (provider MAX). Port iOS cũ gộp UMP + AdMob vào một macro nên bỏ AdMob là mất luôn consent GDPR
// của Firebase/AppsFlyer — nay tách:
//   FGSDK_HAS_UMP   ⇔ GOOGLE_MOBILE_ADS_ENABLE — pod GoogleUserMessagingPlatform, LUÔN kèm (subspec Core, QD21.6)
//   FGSDK_HAS_ADMOB ⇔ ADMOB_SDK_ENABLE         — pod Google-Mobile-Ads-SDK (subspec AdMob)
//   FGSDK_HAS_MAX   ⇔ APPLOVIN_MAX_ENABLE      — pod AppLovinSDK (subspec MAX)
// Nguồn chân lý = subspec của podspec (pod_target_xcconfig). Subspec Core đặt FGSDK_PODSPEC_SUBSPECS=1: build qua podspec
// mà thiếu define MAX/AdMob nghĩa là tooling KHÔNG chọn subspec đó → 0, kể cả khi header lọt vào search path qua pod riêng
// của game (kết quả chỉ do providers.ios quyết). Build ngoài podspec (xcframework ở tools/, project tay) không có cờ đó
// → đoán theo header có mặt. File nào dùng FGSDK_HAS_* phải import header này TRƯỚC (macro chưa định nghĩa = 0 im lặng).
#ifndef FGSDK_HAS_UMP
#  if defined(FGSDK_PODSPEC_SUBSPECS) || __has_include(<UserMessagingPlatform/UserMessagingPlatform.h>)
#    define FGSDK_HAS_UMP 1
#  else
#    define FGSDK_HAS_UMP 0
#  endif
#endif
#ifndef FGSDK_HAS_MAX
#  if !defined(FGSDK_PODSPEC_SUBSPECS) && __has_include(<AppLovinSDK/AppLovinSDK.h>)
#    define FGSDK_HAS_MAX 1
#  else
#    define FGSDK_HAS_MAX 0
#  endif
#endif
#ifndef FGSDK_HAS_ADMOB
#  if !defined(FGSDK_PODSPEC_SUBSPECS) && __has_include(<GoogleMobileAds/GoogleMobileAds.h>)
#    define FGSDK_HAS_ADMOB 1
#  else
#    define FGSDK_HAS_ADMOB 0
#  endif
#endif
// Lưới an toàn: define bật mà không thấy header = podspec / Podfile khai lệch → dừng ngay lúc compile với câu dễ hiểu,
// thay vì "file not found" giữa chừng hoặc lỗi link symbol AppLovin/GAD.
#if FGSDK_HAS_UMP && !__has_include(<UserMessagingPlatform/UserMessagingPlatform.h>)
#error "FGSDK_HAS_UMP=1 nhưng không thấy <UserMessagingPlatform/UserMessagingPlatform.h> — thiếu pod GoogleUserMessagingPlatform (subspec Core của FGSDK)."
#endif
#if FGSDK_HAS_MAX && !__has_include(<AppLovinSDK/AppLovinSDK.h>)
#error "FGSDK_HAS_MAX=1 nhưng không thấy <AppLovinSDK/AppLovinSDK.h> — thiếu pod AppLovinSDK (subspec MAX của FGSDK)."
#endif
#if FGSDK_HAS_ADMOB && !__has_include(<GoogleMobileAds/GoogleMobileAds.h>)
#error "FGSDK_HAS_ADMOB=1 nhưng không thấy <GoogleMobileAds/GoogleMobileAds.h> — thiếu pod Google-Mobile-Ads-SDK (subspec AdMob của FGSDK)."
#endif

#ifndef APPSFLYER_SDK_ENABLE
#define APPSFLYER_SDK_ENABLE 1            // spec §8, §9.4
#endif
#ifndef APPSFLYER_CONNECTOR_SANDBOX
#define APPSFLYER_CONNECTOR_SANDBOX 0     // sandbox PurchaseConnector (spec §9.4)
#endif
#ifndef FIREBASE_REMOTECONFIG_ENABLE
#define FIREBASE_REMOTECONFIG_ENABLE 1    // spec §10
#endif
#ifndef UNITY_IAP_ENABLE
#define UNITY_IAP_ENABLE 1                // giữ tên verbatim (Android BuildConfig cùng tên) — iOS = StoreKit 1
#endif

// Kotlin `Params` = Map<String, Any?> (KA/event/FGEventTypes.kt)
typedef NSDictionary<NSString *, id> * FGParams;
