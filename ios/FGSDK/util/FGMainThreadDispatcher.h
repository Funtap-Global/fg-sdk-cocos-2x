//
//  FGMainThreadDispatcher.h — U:Public/Common/FGMainThreadDispatcher.cs (mirror KA/util/FGMainThreadDispatcher.kt):
//  mọi callback từ SDK bên thứ ba phải marshal về main thread trước khi chạm state / gọi game. Nuốt exception
//  (log qua FGLogHelper.Exception — tắt theo DISABLE_SDK_DEBUGGER như Unity SafeAction).
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGMainThreadDispatcher : NSObject

/** ⇔ `EnqueueCallback`: đang main thread → chạy ngay; khác → dispatch_async main. */
+ (void)enqueue:(dispatch_block_t)action;

/**
 * ⇔ `Post`: LUÔN xếp hàng (dispatch_async main) kể cả đang ở main — giữ thứ tự với callback native đang chờ trong hàng
 * (vd AdClosed đồng bộ trong show() không được vượt AdImpression còn trong hàng). Trễ tối đa 1 vòng runloop.
 */
+ (void)post:(dispatch_block_t)action;

/** Chạy trên main sau delayMs (thay WaitForSecondsRealtime / coroutine). */
+ (void)postDelayed:(int64_t)delayMs action:(dispatch_block_t)action;

@end

NS_ASSUME_NONNULL_END
