//
//  FGInitFunnel.h — U:Public/Core/FGInitFunnel.cs (mới ở 4.1.1-beta.1, port 1:1; mirror KA/init/FGInitFunnel.kt).
//  8 event Firebase theo ĐÚNG thứ tự step, gửi THẲNG vào Firebase qua sink (gắn lúc Firebase ready) — không qua hàng đợi
//  tracking / router / mirror AppLovin:
//    sdk_init_start · sdk_init_firebase · sdk_init_consent · sdk_init_att · sdk_init_ads · sdk_init_remote_config ·
//    sdk_init_appsflyer · sdk_init_done
//  Step về sớm thì chờ step trước (event chỉ bắn khi mọi step trước đã xong); `elapsed_ms` = mốc xa nhất đã tới.
//  iOS: Start chờ sink như các step khác (Unity chỉ Android log Start sớm bằng Firebase native).
//  API gọi từ thread nào cũng được: đọc đồng hồ lúc gọi rồi đưa về main (state chỉ chạm trên main) — y Unity.
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGInitFunnel.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

/// U:FGInitFunnel.cs:13-23 — thứ tự = thứ tự event.
typedef NS_ENUM(NSInteger, FGInitFunnelStep) {
    FGInitFunnelStepStart        = 0,
    FGInitFunnelStepFirebase     = 1,
    FGInitFunnelStepConsent      = 2,
    FGInitFunnelStepAtt          = 3,
    FGInitFunnelStepAds          = 4,
    FGInitFunnelStepRemoteConfig = 5,
    FGInitFunnelStepAppsFlyer    = 6,
    FGInitFunnelStepDone         = 7,
};

/// (eventName, params) — params chỉ chứa NSString / NSNumber số nguyên (long long).
typedef void (^FGInitFunnelSink)(NSString *eventName, NSDictionary<NSString *, id> *parameters);

@interface FGInitFunnel : NSObject

// U:FGInitFunnel.cs:25-30 — giá trị `result`.
@property (class, nonatomic, readonly) NSString *Success;  // "success"
@property (class, nonatomic, readonly) NSString *Fail;     // "fail"
@property (class, nonatomic, readonly) NSString *Timeout;  // "timeout"
@property (class, nonatomic, readonly) NSString *Skip;     // "skip"
@property (class, nonatomic, readonly) NSString *Disabled; // "disabled"
@property (class, nonatomic, readonly) NSString *Error;    // "error"

/// Gọi 1 lần lúc mở app (FGSDKIOS initSDK, sau FGIdentity) — chạy trên main: `fg_launch_index` +1, Start xong tại 0ms.
+ (void)Begin;

/// Ghi mốc bắt đầu step (bỏ qua nếu đã started / completed) → `step_ms`.
+ (void)Started:(FGInitFunnelStep)step;

/// Sau 10s: step chưa xong → `timeout` (Ads → CompleteAds(timeout, "none")).
+ (void)StartTimeout:(FGInitFunnelStep)step;

/// Kết thúc step (lần đầu thắng). result nil/"" = không có param `result`; extra ghép vào params.
+ (void)Complete:(FGInitFunnelStep)step;
+ (void)Complete:(FGInitFunnelStep)step result:(nullable NSString *)result;
+ (void)Complete:(FGInitFunnelStep)step
          result:(nullable NSString *)result
           extra:(nullable NSDictionary<NSString *, id> *)extra;

/// = Complete(Ads, result, {ad_network}).
+ (void)CompleteAds:(NSString *)result adNetwork:(NSString *)adNetwork;

/// Lỗi SDK ngoài 4 step có `issues` → ghép vào `issues` của sdk_init_done (giữ API Unity; port hiện không ai gọi).
+ (void)AddIssue:(NSString *)sdk result:(NSString *)result;

/// Firebase ready: gắn đích log rồi xả mọi step đã xong theo thứ tự.
+ (void)AttachSink:(nullable FGInitFunnelSink)sink;

@end

NS_ASSUME_NONNULL_END
