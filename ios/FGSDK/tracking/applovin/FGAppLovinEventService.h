//
//  FGAppLovinEventService.h — U:Analytics/Tracking/Providers/AppLovin/FGAppLovinEventService.cs 4.1.0 (QD5a, mirror
//  KA/tracking/applovin/FGAppLovinEventService.kt): soi event tracking đã có rồi dịch sang bộ event dựng sẵn của AppLovin
//  (`[ALSdk shared].eventService trackEvent:` ⇔ `MaxSdk.TrackEvent`). Chỉ thư mục applovin/ import AppLovinSDK (trong .mm).
//
//  KHÔNG phải provider: không vào bộ đếm ready / consent / user property. `Mirror` được orchestrator gọi SAU router (cả lúc
//  flush queue) nên thấy MỌI event bất kể `Providers`. `ad_click` lấy từ 5 event click công khai (+ event tracking
//  `ad_click`). `app_open` chờ MAX init xong. Mọi `Track` bị bỏ nếu MAX chưa init (Quirk Unity 4.1.0, giữ 100%).
//
#pragma once
#import <Foundation/Foundation.h>
#import "../FGTrackingEvent.h"

#if !defined(__OBJC__)
#error "FGAppLovinEventService.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGAppLovinEventService : NSObject

/// Orchestrator gọi lúc tracking Initialize: nghe 5 Clicked công khai, gán `FGEvent::Tracking::LogShopEnter`, chờ MAX init.
+ (void)Start;

/// Unity không có nơi gọi — giữ để đủ vòng đời.
+ (void)Stop;

+ (void)Mirror:(nullable FGTrackingEvent *)e;

/// Ngoài 10 giá trị AppLovin công bố thì param bị bỏ (mất cả giao dịch) → rơi về "OTHER".
+ (NSString *)ResourceType:(nullable NSString *)raw;

@end

NS_ASSUME_NONNULL_END
