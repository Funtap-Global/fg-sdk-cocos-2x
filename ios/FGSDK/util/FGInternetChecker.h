//
//  FGInternetChecker.h — U:Public/Utils/FGInternetChecker.cs (mirror KA/util/FGInternetChecker.kt):
//  poll mỗi 5s, chỉ emit FGEvent::Network khi ĐỔI trạng thái, KHÔNG phát event lúc khởi động.
//  mất→có → OnNetworkRestored; có→mất → OnNetworkLost.
//  `isConnected`/`IsConnected` đọc trạng thái SỐNG (path mới nhất NWPathMonitor báo, cập nhật trên queue riêng ngay khi
//  mạng đổi) như Unity `IsConnected` (internetReachability), không phải bản chốt của vòng poll 5s.
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGInternetChecker : NSObject

/// Sống. NO khi chưa start() hoặc monitor chưa báo path đầu tiên (vài ms sau start).
@property (class, nonatomic, readonly) BOOL isConnected;

/// Tên C# (`FGInternetChecker.Instance.IsConnected`) — = isConnected.
@property (class, nonatomic, readonly) BOOL IsConnected;

/**
 * Loại mạng hiện tại "wifi"/"cellular"/"none" (cho FGDeviceInfo.network — iOS không query sync
 * được như ConnectivityManager nên dùng path mới nhất của monitor; chưa start() → "none").
 */
@property (class, nonatomic, readonly) NSString *networkType;

/**
 * `net_type` của FGInitFunnel ⇔ Unity `Application.internetReachability`: path đang dùng cellular → "cellular", có mạng
 * (satisfied) → "wifi" (ReachableViaLocalAreaNetwork, gồm cả cáp), không → "none". nil = monitor chưa báo path đầu tiên
 * (chưa start() / vài ms đầu) — người gọi tự đọc lại sau.
 */
@property (class, nonatomic, readonly, nullable) NSString *ReachabilityType;

/** Gọi từ init SDK (Unity AutoStart AfterSceneLoad — độc lập config). Idempotent. */
+ (void)start;

+ (void)stop;

@end

NS_ASSUME_NONNULL_END
