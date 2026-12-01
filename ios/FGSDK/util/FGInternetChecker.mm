//
//  FGInternetChecker.mm — U:Public/Utils/FGInternetChecker.cs (mirror KA/util/FGInternetChecker.kt).
//  Khác nền tảng: iOS không có API đọc đồng bộ trạng thái mạng không bị deprecate (SCNetworkReachability bị deprecate từ
//  iOS 17.4) → NWPathMonitor trên queue riêng ghi path mới nhất vào atomic (= nguồn "sống"); vòng poll 5s trên main so
//  sánh với lần trước y CheckLoop của Unity.
//
#import "FGInternetChecker.h"
#import "FGLogHelper.h"
#import "FGMainThreadDispatcher.h"
#import <Network/Network.h>
#include <atomic>
#include "../event/FGEvent.h"

static const int64_t kCheckIntervalMs = 5000; // U:FGInternetChecker.cs:11 — CheckInterval = 5f

// -1 = monitor chưa báo path nào; 0/1 = mất/có mạng. Ghi từ queue monitor, đọc từ mọi thread.
static std::atomic<int> sLive{-1};
static std::atomic<int> sNetType{0}; // 0 none, 1 wifi, 2 cellular

// Chỉ chạm trên main.
static nw_path_monitor_t sMonitor = nil;
static BOOL sStarted = NO;
static int sLastState = -1;       // ⇔ `_lastState`; -1 = chưa có baseline
static NSInteger sGeneration = 0; // stop()/start() lại thì vòng poll cũ tự dừng

@interface FGInternetChecker ()
+ (void)scheduleCheck:(NSInteger)generation;
+ (void)check;
@end

@implementation FGInternetChecker

+ (BOOL)isConnected { return sLive.load() == 1; }

+ (BOOL)IsConnected { return [self isConnected]; }

+ (NSString *)networkType {
    switch (sNetType.load()) {
        case 1:  return @"wifi";
        case 2:  return @"cellular";
        default: return @"none";
    }
}

+ (NSString *)ReachabilityType {
    int live = sLive.load();
    if (live < 0) return nil;
    if (live != 1) return @"none";
    return sNetType.load() == 2 ? @"cellular" : @"wifi";
}

+ (void)start {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [FGInternetChecker start]; });
        return;
    }
    if (sStarted) return;
    sStarted = YES;
    NSInteger generation = ++sGeneration;

    dispatch_queue_t queue = dispatch_queue_create("com.funtap.global.sdk.internet", DISPATCH_QUEUE_SERIAL);
    sMonitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(sMonitor, queue);
    nw_path_monitor_set_update_handler(sMonitor, ^(nw_path_t _Nonnull path) {
        int now = (nw_path_get_status(path) == nw_path_status_satisfied) ? 1 : 0;
        int type = 0;
        if (now) {
            if (nw_path_uses_interface_type(path, nw_interface_type_wifi)) type = 1;
            else if (nw_path_uses_interface_type(path, nw_interface_type_cellular)) type = 2;
            // transport khác wifi/cellular → "none" (y when{} bản Android)
        }
        sNetType.store(type);
        int prev = sLive.exchange(now);
        if (prev < 0) {
            // Path đầu tiên = trạng thái lúc start ⇔ `_lastState = IsConnected` trong Awake (U:FGInternetChecker.cs:20).
            dispatch_async(dispatch_get_main_queue(), ^{ if (sLastState < 0) sLastState = now; });
        }
    });
    nw_path_monitor_start(sMonitor);
    [self scheduleCheck:generation];
}

+ (void)stop {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [FGInternetChecker stop]; });
        return;
    }
    if (!sStarted) return;
    sStarted = NO;
    sGeneration++;
    if (sMonitor) {
        nw_path_monitor_cancel(sMonitor);
        sMonitor = nil;
    }
    // giữ trạng thái đã biết như stop() bản Android
}

+ (void)scheduleCheck:(NSInteger)generation {
    [FGMainThreadDispatcher postDelayed:kCheckIntervalMs action:^{
        if (!sStarted || generation != sGeneration) return;
        [FGInternetChecker check];
        [FGInternetChecker scheduleCheck:generation];
    }];
}

/// ⇔ thân vòng CheckLoop (U:FGInternetChecker.cs:39-52) — log verbatim.
+ (void)check {
    int cur = sLive.load();
    if (cur < 0) return;                            // monitor chưa báo path nào → chưa có gì để so
    if (sLastState < 0) { sLastState = cur; return; }
    BOOL current = (cur == 1);
    BOOL last = (sLastState == 1);
    if (!last && current) {
        [FGLogHelper Log:@"[InternetChecker] Network restored"];
        FGEvent::Network::OnNetworkRestored.invoke();
    } else if (last && !current) {
        [FGLogHelper Log:@"[InternetChecker] Network lost"];
        FGEvent::Network::OnNetworkLost.invoke();
    }
    sLastState = cur;
}

@end
