//
//  FGConsentManager.h — U:Public/Consent/FGConsentManager.cs (4.1.1-beta.3, nhánh UNITY_IOS) — mirror KA/consent/FGConsentManager.kt
//  + bước ATT của iOS. Callback (isConsent, isATTAuthorized).
//  ⚠️ consent/ là NƠI DUY NHẤT được import UMP (provider isolation) — import UMP chỉ nằm trong .mm.
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGConsentManager.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGConsentManager : NSObject

/// U:FGConsentManager.cs:28 `NetworkTimeoutSeconds = 5f` — chỉ canh phần GỌI MẠNG của UMP (update consent info / tải
/// form); form đang hiện thì không canh. Hết giờ → fail-open: coi như có consent (`timeout`).
@property (class, nonatomic, readonly) int64_t NetworkTimeoutMs; // 5000

/**
 * U:FGConsentManager.cs:57-91 + RequestConsentIOS (:114-138): UMP → `!canRequestAds` → (NO,NO) bỏ ATT; ngược lại chờ user
 * trả lời ATT (FGATTManager, poll tối đa 60s) → (YES, status == Authorized). Exception → (YES,NO).
 * Funnel: sdk_init_consent (`not_required|obtained|form_done|error|timeout|skip`) + sdk_init_att (`att_status`, `prompt_shown`).
 * Kết quả trả ĐÚNG 1 lần; onResult chạy trên main thread.
 */
+ (void)RequestConsent:(void (^ _Nullable)(BOOL isConsent, BOOL isATTAuthorized))onResult;

/**
 * U:FGConsentManager.cs ShowPrivacyOptionsForm — chỉ hiện khi `privacyOptionsRequirementStatus == Required`; ngược lại log +
 * onFormShown(NO). Lỗi → NO; đóng form bình thường → YES. Không có UMP (FGSDK_HAS_UMP=0 ⇔ Unity GOOGLE_MOBILE_ADS_ENABLE tắt) → YES.
 */
+ (void)ShowPrivacyOptionsForm:(void (^ _Nullable)(BOOL shown))onFormShown;

/// Chỉ để test.
+ (void)ResetConsentState;

/// Form có sẵn HOẶC đã Obtained (để game hiện nút "Privacy settings" cho user đã đồng ý) — đọc UMP sống.
+ (BOOL)IsConsentFormAvailable;

/// UMP `canRequestAds` sống.
+ (BOOL)CanRequestAds;

/// ConsentStatus ∈ {Obtained, NotRequired} — đọc UMP sống.
+ (BOOL)HasConsentForAds;

@end

NS_ASSUME_NONNULL_END
