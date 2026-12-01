//
//  FGRemoteConfigFirebase.h — U:Analytics/RemoteConfig/FGRemoteConfigFirebase.cs 4.1.0 (mirror
//  KA/remoteconfig/FGRemoteConfigFirebase.kt). Chỉ module này import FirebaseRemoteConfig.
//  FirebaseInitComplete → fetch(0) (bỏ throttle) → activate → ready → `FGEvent::RemoteConfig::OnRemoteConfigFetched` rồi
//  `FGPublicEvent::RemoteConfig::OnRemoteConfigFetched`. Fetch/activate lỗi → log, giữ chưa ready; mạng có lại mà chưa ready
//  → fetch lại. Quirk Unity (giữ): activate báo "không có gì mới" (changed = NO, không lỗi) vẫn tính là ready — chỉ lỗi
//  mới chặn.
//  Getter nối ngay ở initSDK — chưa ready thì trả default.
//  4.1.1-beta.1: `RegisterEvent` gọi SỚM (FGAnalyticsController register ⇔ Start Unity, trước consent) — Firebase giờ cũng lên
//  trước consent nên RC fetch ngay khi Firebase ready (đã ready lúc đăng ký → fetch luôn); mạng có lại chỉ fetch khi
//  Firebase đã ready. Funnel sdk_init_remote_config: fetch → Started + hẹn 10s; activate xong → success; lỗi → fail.
//  Cờ build `FIREBASE_REMOTECONFIG_ENABLE` ⇔ define Unity: tắt → không fetch (funnel `skip`), getter trả default,
//  IsRemoteConfigReady = NO.
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGSDK iOS là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGRemoteConfigFirebase : NSObject

/// initSDK — idempotent; CHỈ nối getter FGEvent::RemoteConfig (kể cả cờ build tắt), chưa nghe sự kiện fetch.
+ (void)register;

/// U:Analytics/RemoteConfig/FGRemoteConfigFirebase.cs:31-48 — FGAnalyticsController register gọi lúc mở app. Idempotent;
/// cờ build tắt → chỉ Complete(RemoteConfig, skip).
+ (void)RegisterEvent;

+ (BOOL)RemoteConfigReady;

/// Callback Firebase đưa về main (⇔ await trong SynchronizationContext của Unity).
+ (void)FetchRemoteConfig;

/**
 * Generic `GetRemoteConfig<T>`: chưa ready → nil (bỏ qua default — quirk 17); ready → chuỗi JSON thô, deserialize ở tầng
 * gọi. Khác Unity: Unity `JObject.Parse` ném ra game khi giá trị rỗng/không phải object — port trả nil (tầng gọi về
 * default) vì exception native qua bridge là crash.
 */
+ (nullable NSString *)GetRemoteConfig:(NSString *)key;

/// Dùng giá trị khi nguồn KHÁC Default (Static/Remote). Lỗi đọc → default. `(int)LongValue` — tràn số thì cắt bit như C#.
+ (NSInteger)GetRemoteConfigInt:(NSString *)key defaultValue:(NSInteger)defaultValue;
+ (NSString *)GetRemoteConfigString:(NSString *)key defaultValue:(NSString *)defaultValue;
+ (BOOL)GetRemoteConfigBool:(NSString *)key defaultValue:(BOOL)defaultValue;

@end

NS_ASSUME_NONNULL_END
