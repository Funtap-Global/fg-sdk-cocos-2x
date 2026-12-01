//
//  FGInitStateMachine.h — U:Public/Core/FGInitStateMachine.cs (không đổi 3.2.6 → 4.1.0; mirror KA/init/FGInitStateMachine.kt):
//  bitmask FGInitState (event/FGEventTypes.h). IsReady cần CẢ HAI cờ Analystic + Ads.
//  CheckReady (private) fire FGEvent::InitEvent::OnSDKReady ĐÚNG 1 LẦN (guard hasFiredReady), trong lock như Unity.
//  (Cờ Consent=4 tồn tại trong enum nhưng KHÔNG dùng ở đây.)
//
#pragma once
#import <Foundation/Foundation.h>
#import "../event/FGEventTypes.h"

#if !defined(__OBJC__)
#error "FGInitStateMachine.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGInitStateMachine : NSObject

+ (BOOL)IsReady;
+ (BOOL)IsAnalysticReady; // ⚠️ giữ typo `Analystic`
+ (BOOL)IsMaxReady;

/// U:FGInitStateMachine.cs:20-27 — state |= flag rồi CheckReady().
+ (void)SetReady:(FGInitState)flag;

/// U:FGInitStateMachine.cs:29-37 — về None + cho phép bắn OnSDKReady lại.
+ (void)Reset;

@end

NS_ASSUME_NONNULL_END
