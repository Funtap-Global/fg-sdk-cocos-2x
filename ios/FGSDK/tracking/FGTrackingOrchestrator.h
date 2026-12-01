//
//  FGTrackingOrchestrator.h — U:Analytics/Tracking/Core/FGTrackingOrchestrator.cs 4.1.0 (mirror
//  KA/tracking/FGTrackingOrchestrator.kt): điều phối provider + hàng chờ khi chưa ready.
//  Ready = đủ DANH TÍNH provider (báo trùng bị bỏ) hoặc hết 10s (cơ chế phục hồi: ép ready, flush, log ai chưa về).
//  Ready → flush queue → SetReady(Analystic) → OnAllProvidersReady.
//  AppLovin không phải provider: `FGAppLovinEventService Mirror` chạy SAU router, thấy mọi event bất kể `Providers`.
//  Mọi lời gọi chạy trên main thread (FGTracking/FGSDKIOS đưa về main) như Unity.
//
#pragma once
#import <Foundation/Foundation.h>
#import "IFGTrackingService.h"
#import "FGTrackingEvent.h"
#import "FGTrackingState.h"

#if !defined(__OBJC__)
#error "FGTrackingOrchestrator.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGTrackingOrchestrator : NSObject <IFGTrackingService>

/// Hết giờ mà chưa đủ provider → coi như tracking ready (U:FGTrackingOrchestrator.cs:24).
@property (class, nonatomic, readonly) float ProviderTimeoutSeconds; // 10

/// Đăng ký provider theo define build (U:FGTrackingOrchestrator.cs:175-186): Firebase → AppsFlyer.
/// Lệch Unity có chủ ý: Facebook đã gỡ khỏi SDK (2026-10-08) → không đăng ký; event gửi Facebook bị router bỏ qua.
- (instancetype)init;

/// Tiêm provider (services[i] ↔ types[i] = @(ProviderType)) — để thử nghiệm, không dùng trong SDK.
- (instancetype)initWithServices:(NSArray<id<IFGTrackingService>> *)services
                           types:(NSArray<NSNumber *> *)types NS_DESIGNATED_INITIALIZER;

/// Unity không có nơi gọi (đường chết) — giữ cho đủ interface.
- (void)SetConsent:(BOOL)consent isATTAuthorized:(BOOL)isATTAuthorized;

/// Hẹn 10s gọi (WaitForSecondsRealtime) — public để thử nghiệm.
- (void)OnProviderTimeout;

@property (nonatomic, readonly) FGTrackingState State;
@property (nonatomic, readonly) NSInteger QueueCount;

@end

NS_ASSUME_NONNULL_END
