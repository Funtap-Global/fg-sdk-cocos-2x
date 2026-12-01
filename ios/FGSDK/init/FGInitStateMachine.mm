//
//  FGInitStateMachine.mm — U:Public/Core/FGInitStateMachine.cs (mirror KA/init/FGInitStateMachine.kt). Log verbatim.
//
#import "FGInitStateMachine.h"
#import "../event/FGEvent.h"
#import "../util/FGLogHelper.h"
#include <atomic>
#include <mutex>

// Kotlin @Volatile → std::atomic; lock C# → recursive_mutex (handler OnSDKReady chạy trong lock như Unity; nếu nó gọi
// lại SetReady trên cùng thread thì C# `lock` reentrant — std::mutex thường sẽ deadlock).
static std::atomic<NSInteger> sState{FGInitStateNone};
static std::atomic<bool> sHasFiredReady{false};
static std::recursive_mutex sMutex;

@interface FGInitStateMachine ()
+ (void)CheckReady;
@end

@implementation FGInitStateMachine

+ (BOOL)IsReady {
    NSInteger s = sState.load();
    return (s & FGInitStateAnalystic) != 0 && (s & FGInitStateAds) != 0;
}

+ (BOOL)IsAnalysticReady {
    return (sState.load() & FGInitStateAnalystic) != 0;
}

+ (BOOL)IsMaxReady {
    return (sState.load() & FGInitStateAds) != 0;
}

+ (void)SetReady:(FGInitState)flag {
    std::lock_guard<std::recursive_mutex> lock(sMutex);
    sState.store(sState.load() | flag);
    [self CheckReady];
}

+ (void)Reset {
    std::lock_guard<std::recursive_mutex> lock(sMutex);
    sState.store(FGInitStateNone);
    sHasFiredReady.store(false);
    [FGLogHelper Log:@"[SDK State Machine] Reset — waiting for all modules to re-initialize."];
}

// Gọi trong lock (U:FGInitStateMachine.cs:39-52).
+ (void)CheckReady {
    BOOL analysticReady = [self IsAnalysticReady];
    BOOL maxReady = [self IsMaxReady];
    FG_LOG(@"[SDK State Machine] CheckReady | Analystic: %@ | MAX: %@ | AllReady: %@",
           FG_BOOLSTR(analysticReady), FG_BOOLSTR(maxReady), FG_BOOLSTR([self IsReady]));

    if ([self IsReady] && !sHasFiredReady.load()) {
        sHasFiredReady.store(true);
        [FGLogHelper Log:@"[SDK State Machine] ALL SDK READY → firing OnSDKReady"];
        FGEvent::InitEvent::OnSDKReady.invoke(); // fire ĐÚNG 1 lần
    }
}

@end
