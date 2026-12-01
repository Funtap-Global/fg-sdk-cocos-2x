//
//  FGMainThreadDispatcher.mm — U:Public/Common/FGMainThreadDispatcher.cs (mirror KA/util/FGMainThreadDispatcher.kt).
//
#import "FGMainThreadDispatcher.h"
#import "FGLogHelper.h"
#include <exception>

// ⇔ SafeAction: nuốt cả ObjC exception lẫn C++ exception để 1 callback hỏng không chặn flow.
static void FGRunSafe(dispatch_block_t action) {
    if (!action) return;
    // @catch(id) ở TRONG: ObjC++ `catch (...)` cũng bắt NSException → bắt ObjC trước để còn log được tên/lý do.
    try {
        @try {
            action();
        } @catch (id ex) {
            [FGLogHelper Exception:ex];
        }
    } catch (const std::exception &e) {
        [FGLogHelper Exception:[NSString stringWithFormat:@"%s", e.what()]];
    } catch (...) {
        [FGLogHelper Exception:@"unknown C++ exception"];
    }
}

@implementation FGMainThreadDispatcher

+ (void)enqueue:(dispatch_block_t)action {
    if (!action) return;
    if (NSThread.isMainThread) {
        FGRunSafe(action);
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{ FGRunSafe(action); });
    }
}

+ (void)post:(dispatch_block_t)action {
    if (!action) return;
    dispatch_async(dispatch_get_main_queue(), ^{ FGRunSafe(action); });
}

+ (void)postDelayed:(int64_t)delayMs action:(dispatch_block_t)action {
    if (!action) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delayMs * (int64_t)NSEC_PER_MSEC),
                   dispatch_get_main_queue(), ^{ FGRunSafe(action); });
}

@end
