//
//  FGBridgeCoreIOS.h — mirror 1:1 KA/bridge/FGBridgeCore.kt (Unity 4.1.1-beta.3, engine-agnostic).
//
//  Nhận command JSON từ lớp script (Cocos JS / Flutter Dart), dispatch sang FGSDKIOS;
//  đẩy callback/event ngược lên qua block `emit` do platform glue set.
//  Đặc tả protocol đầy đủ (73 method dây + event, Android/iOS y hệt; 3 method IAP mới ở wiki delta-4.1.1-beta.3 BRIEF §4):
//  `.claude/wiki/sources/impl-4.1.0/AG6-bridge.md` §7.
//
//  ⚠️ KHÔNG import engine nào (không JsbBridgeWrapper, không Flutter) → dùng chung cho
//     mọi engine. Glue mỏng theo engine nằm ở:
//       - Cocos 3.x: native/bridge/ios/FGBridge.mm
//       - Cocos 2.x: cocos/fgsdk-cocos2x/native/ios/Bridge2x/FGBridge2x.mm
//       - Flutter  : flutter/funtap_global_sdk/ios/Classes/FGSDKFlutterPlugin.mm
//
//  Protocol:
//    script→native : handle(json) với `{ "m": method, "args": {...}, "cb": id? }`
//    native→script : emit(json):
//      kết quả getter / callback 1 lần   → `{ "e":"ret", "cb":id, "v":<json> }`
//      callback nhiều lần (purchase)     → `{ "e":"ret", "cb":id, "v":[status, message], "keep":true }` khi Pending
//      callback thất bại (showRewarded)  → `{ "e":"failed", "cb":id, "v":"<reason>" }`
//      ad event công khai                → `{ "e":"ad.<format>.<name>", "info":<FGAdsInfo|null> }`
//                                          (*.request → `{ "args":[adUnitId] }`)
//      iap                               → `{ "e":"iap.<name>", "args":[...] }`
//      đơn cần game nhận (handler)       → `{ "e":"iap.purchaseHandler", "args":[id, productId, orderId] }`
//                                          → script trả `purchaseHandlerResult {id, granted}`
//      sdk ready / remote config fetched → `{ "e":"sdk.ready" }` / `{ "e":"remoteconfig.fetched" }`
//      attribution                       → `{ "e":"attribution.user_source_resolved", "args":[0|1|2] }`
//      native full màn dừng game (QD10)  → `{ "e":"native.pause", "paused":true|false }` (iOS không bao giờ bắn)
//
#pragma once
#import <Foundation/Foundation.h>

#if !defined(__OBJC__)
#error "FGBridgeCoreIOS.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

@interface FGBridgeCoreIOS : NSObject

/// Platform glue set: nhận chuỗi JSON event → chuyển về script/Dart.
/// Mirror `FGBridgeCore.emit` (Kotlin). nil = nuốt event.
@property (class, nonatomic, copy, nullable) void (^emit)(NSString *json);

/// script → native. Marshal về main thread trước khi chạm state; JSON lỗi / thiếu `m` → bỏ im lặng;
/// exception khi dispatch → log Error, không ném (mirror `runCatching` bên Kotlin).
+ (void)handle:(NSString *)json;

/// Biến thể ĐỒNG BỘ cho engine gọi native bằng P-Invoke (Unity): chạy lệnh rồi **trả thẳng** gói `ret`/`failed`
/// của chính lệnh đó thay vì đẩy qua `emit`. Mirror `FGBridgeCore.handleSync` (Kotlin).
/// Cần vì API công khai của Unity là đồng bộ (`bool IsRewardedReady()`, `Vector2 GetMRecSize()`…).
///
/// ⚠️ CHỈ gọi từ main thread và CHỈ cho getter (ret đúng 1 lần, ngay trong lệnh): `handle:` marshal về main, nên gọi
/// từ thread khác sẽ trả nil. Lệnh có callback đến sau (`showRewarded`, `purchase`, `restorePurchases`,
/// `showPrivacyOptionsForm`) vẫn phải đi `handle:`.
///
/// @return chuỗi JSON `{"e":"ret",…}` / `{"e":"failed",…}`, hoặc nil nếu lệnh không trả gì trong lượt gọi.
+ (nullable NSString *)handleSync:(NSString *)json;

/// Lần đầu: đăng ký forward mọi event công khai → `emit`. MỌI lần gọi: SDK đã ready → phát lại `sdk.ready`
/// (OnSDKReady chỉ bắn 1 lần; engine nối kênh muộn / Flutter gắn engine lại sẽ không nhận được nếu không phát lại).
+ (void)start;

@end

NS_ASSUME_NONNULL_END
