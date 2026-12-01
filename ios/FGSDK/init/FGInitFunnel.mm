//
//  FGInitFunnel.mm — U:Public/Core/FGInitFunnel.cs (4.1.1-beta.3), mirror KA/init/FGInitFunnel.kt.
//  Khác Unity (nền tảng): Stopwatch → uptime hệ thống (đơn điệu, không tính lúc máy ngủ — như Stopwatch trên iOS);
//  coroutine WaitForSecondsRealtime → dispatch_after trên main; net_type chưa biết lúc complete (NWPathMonitor báo path
//  đầu bất đồng bộ) → để trống, đọc lại lúc gửi (đúng nhánh `s.NetType ?? NetType()` của Unity).
//
#import "FGInitFunnel.h"
#import "../util/FGConstValue.h"
#import "../util/FGInternetChecker.h"
#import "../util/FGLogHelper.h"
#import "../util/FGMainThreadDispatcher.h"
#import "../util/FGPlayerprefHelper.h"
#include <algorithm>
#include <atomic>
#include <cstdint>
#include <exception>

static NSString *const kFGFunnelLaunchIndexKey = @"fg_launch_index"; // U:FGInitFunnel.cs:32
static const int64_t kFGFunnelStepTimeoutMs = 10000;                // StepTimeoutSeconds = 10f
static const int64_t kFGFunnelDoneTimeoutMs = 15000;                // DoneTimeoutSeconds = 15f
static const NSUInteger kFGFunnelMaxValueLength = 100;              // MaxValueLength
static const NSInteger kFGFunnelStepCount = 8;

// U:FGInitFunnel.cs:37-47 — VERBATIM, cùng thứ tự FGInitFunnelStep.
static NSString *const kFGFunnelEventNames[kFGFunnelStepCount] = {
    @"sdk_init_start",
    @"sdk_init_firebase",
    @"sdk_init_consent",
    @"sdk_init_att",
    @"sdk_init_ads",
    @"sdk_init_remote_config",
    @"sdk_init_appsflyer",
    @"sdk_init_done",
};

// U:FGInitFunnel.cs:49-59 — chỉ 4 step này góp vào `issues`.
static NSString *const kFGFunnelIssueNames[kFGFunnelStepCount] = {
    nil, nil, @"consent", nil, @"ads", @"remote_config", @"appsflyer", nil,
};

/// ⇔ StepState (U:FGInitFunnel.cs:61-70).
struct FGFunnelStepState {
    bool Started = false;
    int64_t StartedMs = 0;
    bool Completed = false;
    int64_t CompletedMs = 0;
    NSString *Result = nil;
    NSString *NetType = nil;
    NSDictionary<NSString *, id> *Extra = nil;
};

// Chỉ chạm trên main (mọi API đưa về main trước khi đổi state — y Unity EnqueueCallback).
static FGFunnelStepState sSteps[kFGFunnelStepCount];
static NSMutableArray<NSString *> *sExtraIssues = nil;
static bool sBegun = false;
static long long sLaunchIndex = 0;
static NSInteger sNext = 0;
static int64_t sLastReachedMs = 0;
static FGInitFunnelSink sSink = nil;
// Mốc uptime lúc Begin; < 0 = đồng hồ chưa chạy (ElapsedMilliseconds = 0). Đọc từ mọi thread → atomic.
static std::atomic<double> sClockStart{-1.0};

static int64_t FGFunnelNowMs(void) {
    double start = sClockStart.load();
    if (start < 0) return 0;
    double ms = (NSProcessInfo.processInfo.systemUptime - start) * 1000.0;
    return ms > 0 ? (int64_t)ms : 0;
}

static BOOL FGFunnelValidStep(FGInitFunnelStep step) { return step >= 0 && step < kFGFunnelStepCount; }

static NSString *_Nullable FGFunnelNetTypeOrNil(void) { return FGInternetChecker.ReachabilityType; }

static NSString *FGFunnelNetType(void) { return FGFunnelNetTypeOrNil() ?: @"none"; }

static NSMutableArray<NSString *> *FGFunnelExtraIssues(void) {
    if (sExtraIssues == nil) sExtraIssues = [NSMutableArray array];
    return sExtraIssues;
}

/// ⇔ `try { body } catch (Exception e)` — trả message khi ném (NSException hoặc C++).
static NSString *_Nullable FGFunnelRun(dispatch_block_t body) {
    NSString *failure = nil;
    try {
        @try {
            body();
        } @catch (id ex) {
            failure = [ex isKindOfClass:NSException.class] ? (((NSException *)ex).reason ?: ((NSException *)ex).name)
                                                           : [ex description];
        }
    } catch (const std::exception &e) {
        failure = [NSString stringWithUTF8String:e.what()] ?: @"std::exception";
    } catch (...) {
        failure = @"unknown exception";
    }
    return failure;
}

/// U:FGInitFunnel.cs:263-280.
static NSString *FGFunnelIssues(void) {
    NSMutableArray<NSString *> *list = [NSMutableArray array];
    for (NSInteger i = 0; i < kFGFunnelStepCount; i++) {
        NSString *name = kFGFunnelIssueNames[i];
        NSString *result = sSteps[i].Result;
        if (name == nil || result.length == 0) continue;
        if ([result isEqualToString:FGInitFunnel.Fail] || [result isEqualToString:FGInitFunnel.Timeout] ||
            [result isEqualToString:FGInitFunnel.Error]) {
            [list addObject:[NSString stringWithFormat:@"%@:%@", name, result]];
        }
    }

    [list addObjectsFromArray:FGFunnelExtraIssues()];
    if (list.count == 0) return @"none";

    NSString *joined = [list componentsJoinedByString:@","];
    return joined.length <= kFGFunnelMaxValueLength ? joined : [joined substringToIndex:kFGFunnelMaxValueLength];
}

/// U:FGInitFunnel.cs:236-261 — số đều là long (Firebase int_value).
static NSDictionary<NSString *, id> *FGFunnelBuildParams(FGInitFunnelStep step, const FGFunnelStepState &s,
                                                         int64_t reachedMs) {
    NSMutableDictionary<NSString *, id> *p = [NSMutableDictionary dictionary];
    p[@"launch_index"] = @(sLaunchIndex);
    p[@"net_type"] = s.NetType ?: FGFunnelNetType();

    if (step != FGInitFunnelStepStart) p[@"elapsed_ms"] = @((long long)reachedMs);

    if (step != FGInitFunnelStepStart && step != FGInitFunnelStepDone) {
        int64_t stepMs = s.Started ? std::max<int64_t>(0, s.CompletedMs - s.StartedMs) : 0;
        p[@"step_ms"] = @((long long)stepMs);
    }

    if (s.Result.length > 0) p[@"result"] = s.Result;

    if (s.Extra != nil) [p addEntriesFromDictionary:s.Extra];

    if (step == FGInitFunnelStepDone) p[@"issues"] = FGFunnelIssues();

    return p;
}

@interface FGInitFunnel ()
+ (void)CompleteOnMain:(FGInitFunnelStep)step
                result:(nullable NSString *)result
                 extra:(nullable NSDictionary<NSString *, id> *)extra
                   now:(int64_t)now;
+ (void)ExpireAfterDone;
+ (void)Flush;
@end

@implementation FGInitFunnel

+ (NSString *)Success  { return @"success"; }
+ (NSString *)Fail     { return @"fail"; }
+ (NSString *)Timeout  { return @"timeout"; }
+ (NSString *)Skip     { return @"skip"; }
+ (NSString *)Disabled { return @"disabled"; }
+ (NSString *)Error    { return @"error"; }

/** U:FGInitFunnel.cs:104-121. */
+ (void)Begin {
    if (sBegun) return;
    sBegun = true;
    sClockStart.store(NSProcessInfo.processInfo.systemUptime);

    sLaunchIndex = (long long)[FGPlayerprefHelper GetInt:kFGFunnelLaunchIndexKey defaultValue:0] + 1;
    [FGPlayerprefHelper SetInt:kFGFunnelLaunchIndexKey value:(NSInteger)(int32_t)sLaunchIndex]; // (int)_launchIndex

    FGFunnelStepState &start = sSteps[FGInitFunnelStepStart];
    start.Completed = true;
    start.CompletedMs = 0;
    start.NetType = FGFunnelNetTypeOrNil();
    start.Extra = @{ @"sdk_version": FGConstValue.SdkVersion };
    // TryLogNative chỉ có nhánh Android (#if UNITY_ANDROID) — iOS: Start chờ sink như các step khác.
}

/** U:FGInitFunnel.cs:123-133. */
+ (void)Started:(FGInitFunnelStep)step {
    if (!FGFunnelValidStep(step)) return;
    int64_t now = FGFunnelNowMs();
    [FGMainThreadDispatcher enqueue:^{
        FGFunnelStepState &s = sSteps[step];
        if (s.Started || s.Completed) return;
        s.Started = true;
        s.StartedMs = now;
    }];
}

/** U:FGInitFunnel.cs:135-138 + CompleteAfter (:188-193). */
+ (void)StartTimeout:(FGInitFunnelStep)step {
    if (!FGFunnelValidStep(step)) return;
    [FGMainThreadDispatcher postDelayed:kFGFunnelStepTimeoutMs action:^{
        if (step == FGInitFunnelStepAds) [FGInitFunnel CompleteAds:FGInitFunnel.Timeout adNetwork:@"none"];
        else [FGInitFunnel Complete:step result:FGInitFunnel.Timeout];
    }];
}

+ (void)Complete:(FGInitFunnelStep)step {
    [self Complete:step result:nil extra:nil];
}

+ (void)Complete:(FGInitFunnelStep)step result:(NSString *)result {
    [self Complete:step result:result extra:nil];
}

/** U:FGInitFunnel.cs:140-144 — giờ lấy LÚC GỌI, ghi state trên main. */
+ (void)Complete:(FGInitFunnelStep)step result:(NSString *)result extra:(NSDictionary<NSString *, id> *)extra {
    if (!FGFunnelValidStep(step)) return;
    int64_t now = FGFunnelNowMs();
    NSString *r = [result copy];
    NSDictionary<NSString *, id> *e = [extra copy];
    [FGMainThreadDispatcher enqueue:^{ [FGInitFunnel CompleteOnMain:step result:r extra:e now:now]; }];
}

+ (void)CompleteAds:(NSString *)result adNetwork:(NSString *)adNetwork {
    [self Complete:FGInitFunnelStepAds result:result extra:@{ @"ad_network": adNetwork ?: @"" }];
}

/** U:FGInitFunnel.cs:151-158. */
+ (void)AddIssue:(NSString *)sdk result:(NSString *)result {
    NSString *issue = [NSString stringWithFormat:@"%@:%@", sdk ?: @"", result ?: @""];
    [FGMainThreadDispatcher enqueue:^{
        NSMutableArray<NSString *> *extra = FGFunnelExtraIssues();
        if (![extra containsObject:issue]) [extra addObject:issue];
    }];
}

/** U:FGInitFunnel.cs:160-167. */
+ (void)AttachSink:(FGInitFunnelSink)sink {
    FGInitFunnelSink heap = [sink copy];
    [FGMainThreadDispatcher enqueue:^{
        sSink = heap;
        [FGInitFunnel Flush];
    }];
}

/** U:FGInitFunnel.cs:169-186. */
+ (void)CompleteOnMain:(FGInitFunnelStep)step
                result:(NSString *)result
                 extra:(NSDictionary<NSString *, id> *)extra
                   now:(int64_t)now {
    if (!sBegun) [self Begin];

    FGFunnelStepState &s = sSteps[step];
    if (s.Completed) return;

    s.Completed = true;
    s.CompletedMs = now;
    s.Result = result;
    s.Extra = extra;
    s.NetType = FGFunnelNetTypeOrNil();

    if (step == FGInitFunnelStepDone) {
        [FGMainThreadDispatcher postDelayed:kFGFunnelDoneTimeoutMs action:^{ [FGInitFunnel ExpireAfterDone]; }];
    }

    [self Flush];
}

/** U:FGInitFunnel.cs:195-201 — sau Done 15s: step nền còn treo → timeout để sdk_init_done không kẹt sau chúng. */
+ (void)ExpireAfterDone {
    [self CompleteAds:FGInitFunnel.Timeout adNetwork:@"none"];
    [self Complete:FGInitFunnelStepRemoteConfig result:FGInitFunnel.Timeout];
    [self Complete:FGInitFunnelStepAppsFlyer result:FGInitFunnel.Timeout];
}

/** U:FGInitFunnel.cs:203-234 — gửi theo thứ tự; dừng ở step đầu chưa xong hoặc khi chưa có sink. */
+ (void)Flush {
    while (sNext < kFGFunnelStepCount) {
        FGFunnelStepState &s = sSteps[sNext];
        if (!s.Completed) return;

        FGInitFunnelStep step = (FGInitFunnelStep)sNext;
        int64_t reached = std::max(s.CompletedMs, sLastReachedMs);

        // Nhánh `step == Start && _startLoggedNatively` của Unity không tồn tại ở iOS (không log native).
        if (sSink == nil) return;

        sLastReachedMs = reached;
        sNext++;

        NSString *name = kFGFunnelEventNames[step];
        NSDictionary<NSString *, id> *params = FGFunnelBuildParams(step, s, reached);
        FGInitFunnelSink sink = sSink;
        NSString *failure = FGFunnelRun(^{ sink(name, params); });
        if (failure != nil) FG_ERR(@"[InitFunnel] %@: %@", name, failure);
    }
}

@end
