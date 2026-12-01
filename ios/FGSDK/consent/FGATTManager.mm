//
//  FGATTManager.mm — U:Public/Consent/FGATTManager.cs. Giữ cơ chế POLLING của Unity (không resolve bằng completion OS)
//  để hành vi/timing giống 100% — kể cả timeout 60s → DENIED. Log verbatim (tên status = enum binding Unity).
//
#import "FGATTManager.h"
#import "../util/FGLogHelper.h"
#import "../util/FGMainThreadDispatcher.h"
#import <AppTrackingTransparency/AppTrackingTransparency.h>
#import <UIKit/UIKit.h> // applicationState / UIApplicationDidBecomeActiveNotification
#include <atomic>

static const int64_t kPollIntervalMs = 200;  // U:FGATTManager.cs:23
static const int64_t kTimeoutSeconds = 60;   // U:FGATTManager.cs:24

// C# static fields _resolved/_authorized → std::atomic
static std::atomic<bool> sResolved{false};
static std::atomic<bool> sAuthorized{false};

@implementation FGATTManager

+ (BOOL)IsResolved { return sResolved.load(); }

+ (BOOL)IsAuthorized {
    return sResolved.load() && sAuthorized.load();
}

+ (void)ResetCache {
    sResolved.store(false);
    sAuthorized.store(false);
}

+ (FGATTStatus)GetAuthorizationTrackingStatus {
    if (@available(iOS 14, *)) {
        return (FGATTStatus)ATTrackingManager.trackingAuthorizationStatus;
    }
    return FGATTStatusAuthorized; // < iOS 14 không có ATT — binding Unity trả AUTHORIZED
}

+ (NSString *)StatusName:(FGATTStatus)status {
    switch (status) {
        case FGATTStatusNotDetermined: return @"NOT_DETERMINED";
        case FGATTStatusRestricted:    return @"RESTRICTED";
        case FGATTStatusDenied:        return @"DENIED";
        case FGATTStatusAuthorized:    return @"AUTHORIZED";
    }
    return [NSString stringWithFormat:@"%ld", (long)status];
}

// ⇔ Resolve(status) (U:FGATTManager.cs:74-80) — luôn trên main (enqueue main + timer main queue).
+ (void)resolve:(FGATTStatus)status onResult:(void (^ _Nullable)(FGATTStatus))onResult {
    sResolved.store(true);
    sAuthorized.store(status == FGATTStatusAuthorized);
    if (onResult) onResult(status);
}

+ (void)RequestTrackingAsync:(void (^)(BOOL))onResult {
    [self RequestTrackingStatusAsync:^(FGATTStatus status) {
        if (onResult) onResult(status == FGATTStatusAuthorized);
    }];
}

+ (void)RequestTrackingStatusAsync:(void (^)(FGATTStatus))onResult {
    [FGMainThreadDispatcher enqueue:^{
        if (@available(iOS 14, *)) {
            FGATTStatus st = (FGATTStatus)ATTrackingManager.trackingAuthorizationStatus;
            if (st != FGATTStatusNotDetermined) {
                // Already determined from a previous launch — no dialog needed.
                FG_LOG(@"[ATT] Already determined: %@", [FGATTManager StatusName:st]);
                [FGATTManager resolve:st onResult:onResult];
                return;
            }
            [FGATTManager whenAppActive:^{ [FGATTManager requestAndPoll:onResult]; }];
        } else {
            // < iOS 14 không có ATT → binding Unity trả AUTHORIZED → "Already determined".
            FG_LOG(@"[ATT] Already determined: %@", [FGATTManager StatusName:FGATTStatusAuthorized]);
            [FGATTManager resolve:FGATTStatusAuthorized onResult:onResult];
        }
    }];
}

/**
 * Khác nền tảng: iOS chỉ hiện hộp thoại ATT khi app đang Active. SDK native init trong didFinishLaunching (Cocos glue,
 * Flutter plugin) — UMP về nhanh (offline) thì lúc xin ATT app còn Inactive: không có hộp thoại, status đứng NotDetermined,
 * consent (giờ CHỜ ATT) treo đủ 60s rồi DENIED và cả init chậm theo. Unity không gặp vì player chạy sau didBecomeActive.
 * → chưa Active thì đợi UIApplicationDidBecomeActive (1 lần) rồi mới xin; 60s tính từ lúc xin thật như Unity.
 */
+ (void)whenAppActive:(dispatch_block_t)action {
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        action();
        return;
    }
    [FGLogHelper Log:@"[ATT] App chưa active — chờ active rồi mới xin ATT."];
    __block id token = nil;
    token = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                            object:nil
                                                             queue:NSOperationQueue.mainQueue
                                                        usingBlock:^(NSNotification *note) {
        if (token == nil) return; // đã chạy
        [NSNotificationCenter.defaultCenter removeObserver:token];
        token = nil; // phá vòng giữ token ↔ block
        // Vòng main sau: để app chạy xong didBecomeActive rồi mới hiện hộp thoại hệ thống.
        [FGMainThreadDispatcher post:action];
    }];
}

+ (void)requestAndPoll:(void (^ _Nullable)(FGATTStatus))onResult {
    if (@available(iOS 14, *)) {
        // Lúc chờ active user có thể đã trả lời ở chỗ khác (host app tự xin) → không hỏi lại.
        FGATTStatus st = (FGATTStatus)ATTrackingManager.trackingAuthorizationStatus;
        if (st != FGATTStatusNotDetermined) {
            FG_LOG(@"[ATT] Already determined: %@", [FGATTManager StatusName:st]);
            [FGATTManager resolve:st onResult:onResult];
            return;
        }
        // Dialog fire-and-forget; kết quả lấy bằng polling (mirror Unity).
        [FGLogHelper Log:@"[ATT] Requesting authorization tracking..."];
        [ATTrackingManager requestTrackingAuthorizationWithCompletionHandler:^(ATTrackingManagerAuthorizationStatus s) {}];

        __block int64_t elapsedMs = 0;
        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(timer,
                                  dispatch_time(DISPATCH_TIME_NOW, kPollIntervalMs * (int64_t)NSEC_PER_MSEC),
                                  (uint64_t)(kPollIntervalMs * (int64_t)NSEC_PER_MSEC),
                                  10 * NSEC_PER_MSEC);
        // handler giữ timer strong — GCD release handler sau cancel nên không leak
        dispatch_source_set_event_handler(timer, ^{
            if (@available(iOS 14, *)) {
                elapsedMs += kPollIntervalMs;
                FGATTStatus cur = (FGATTStatus)ATTrackingManager.trackingAuthorizationStatus;
                if (cur != FGATTStatusNotDetermined) {
                    dispatch_source_cancel(timer);
                    FG_LOG(@"[ATT] User responded: %@", [FGATTManager StatusName:cur]);
                    [FGATTManager resolve:cur onResult:onResult];
                } else if (elapsedMs >= kTimeoutSeconds * 1000) {
                    dispatch_source_cancel(timer);
                    [FGLogHelper Warning:@"[ATT] Timed out — defaulting to DENIED."];
                    [FGATTManager resolve:FGATTStatusDenied onResult:onResult];
                }
            }
        });
        dispatch_resume(timer);
    } else {
        [FGATTManager resolve:FGATTStatusAuthorized onResult:onResult];
    }
}

@end
