//
//  FGBridge2x.h — glue nối FGBridgeCoreIOS vào kênh JS↔native của Cocos Creator 2.4.x (iOS).
//
//  Bản iOS của native/android/FGBridge2x.kt. Cocos 2.4 (cocos2d-x-lite) KHÔNG có JsbBridgeWrapper
//  như 3.x, nên đi đường cũ:
//    JS→native : jsb.reflection.callStaticMethod("FGBridge2x", "send:", json)   → +send:
//    native→JS : window.__FGSDK_onNative(json) qua se::ScriptEngine::evalString
//
//  File này nằm TRONG pod FGSDK → không thấy header engine (pod không có header search path của
//  cocos2d-x). Việc duy nhất cần engine — chạy một đoạn JS — do AppController.mm truyền vào dưới
//  dạng block. wire-fgsdk-2x-ios.js tự chèn đoạn đó.
//
//  Protocol JSON giữ nguyên FGBridgeCore (xem runtime/fgsdk.js) → hành vi y hệt Android.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGBridge2x : NSObject

/// Gọi 1 lần trong `application:didFinishLaunchingWithOptions:`, SAU `app->start()` (engine JS đã dựng).
/// `evaluator` chạy một đoạn JS trên engine — AppController cấp vì chỉ nó thấy header cocos2d-x:
///   ^(NSString *js) { auto *e = se::ScriptEngine::getInstance(); if (e->isValid()) e->evalString(js.UTF8String); }
+ (void)installWithEvaluator:(void (^)(NSString *js))evaluator;

/// JS → native. jsb.reflection gọi theo TÊN class + selector "send:" — không đổi tên.
+ (void)send:(NSString *)json;

/// Deeplink custom scheme / OneLink (spec §12) — gọi trong `application:openURL:options:`.
+ (void)handleOpenURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
