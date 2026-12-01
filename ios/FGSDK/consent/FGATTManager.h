//
//  FGATTManager.h — U:Public/Consent/FGATTManager.cs (iOS only, KHÔNG có bản Kotlin): xin ATT + poll tới khi user trả lời.
//  4.1.1-beta.1: FGConsentManager (luồng init) giờ CHỜ kết quả qua đây (`RequestTrackingStatusAsync`) thay vì xin ATT
//  fire-and-forget — `isATTAuthorized` = user thật sự cho phép.
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGATTManager.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

/// ⇔ `ATTrackingStatusBinding.AuthorizationTrackingStatus` (cùng giá trị số với ATTrackingManagerAuthorizationStatus).
typedef NS_ENUM(NSInteger, FGATTStatus) {
    FGATTStatusNotDetermined = 0,
    FGATTStatusRestricted    = 1,
    FGATTStatusDenied        = 2,
    FGATTStatusAuthorized    = 3,
};

@interface FGATTManager : NSObject

/// RequestTrackingAsync đã xong (U:FGATTManager.cs:30).
+ (BOOL)IsResolved;

/// = _resolved && _authorized (NO tới khi RequestTrackingAsync resolve) — U:FGATTManager.cs:36.
+ (BOOL)IsAuthorized;

/// ⇔ `ATTrackingStatusBinding.GetAuthorizationTrackingStatus()` — trạng thái hiện tại, < iOS 14 → Authorized như binding.
+ (FGATTStatus)GetAuthorizationTrackingStatus;

/// Tên enum C# ("NOT_DETERMINED" / "RESTRICTED" / "DENIED" / "AUTHORIZED") — cho log.
+ (NSString *)StatusName:(FGATTStatus)status;

/**
 * U:FGATTManager.cs:42-72 — status != NotDetermined → resolve ngay; else xin dialog + poll 200ms tới khi có kết quả hoặc
 * timeout 60s (timeout → DENIED). Unity `Task<status>` → completion block, gọi trên main thread.
 * Khác nền tảng: app chưa Active (init trong didFinishLaunching) → chờ UIApplicationDidBecomeActive rồi mới xin (iOS bỏ qua
 * lời xin ATT lúc app chưa Active — không có hộp thoại mà vẫn bị đợi đủ 60s).
 */
+ (void)RequestTrackingStatusAsync:(void (^ _Nullable)(FGATTStatus status))onResult;

/// Như trên, chỉ trả `status == Authorized`.
+ (void)RequestTrackingAsync:(void (^ _Nullable)(BOOL isAuthorized))onResult;

/// Chỉ để test (U:FGATTManager.cs:83-87).
+ (void)ResetCache;

@end

NS_ASSUME_NONNULL_END
