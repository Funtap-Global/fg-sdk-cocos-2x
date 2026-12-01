//
//  FGBridge2x.mm — glue MỎNG cho Cocos Creator 2.4.x iOS. Mọi dispatch nằm ở FGBridgeCoreIOS
//  (dùng chung với Cocos 3.x và Flutter); file này chỉ nối kênh. Xem FGBridge2x.h.
//

#import "FGBridge2x.h"
#import "../FGSDK/FGSDKIOS.h"
#import "../FGSDK/bridge/FGBridgeCoreIOS.h"

static void (^gEvaluator)(NSString *) = nil;

// JSON → JS string literal an toàn. Mirror jsStringLiteral của FGBridge2x.kt: U+2028/U+2029 hợp lệ
// trong JSON nhưng làm VỠ JS literal, nên phải escape riêng.
static NSString *jsStringLiteral(NSString *s) {
    NSMutableString *out = [NSMutableString stringWithCapacity:s.length + 2];
    [out appendString:@"\""];
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        switch (c) {
            case '\\':   [out appendString:@"\\\\"]; break;
            case '"':    [out appendString:@"\\\""]; break;
            case '\n':   [out appendString:@"\\n"]; break;
            case '\r':   [out appendString:@"\\r"]; break;
            case '\t':   [out appendString:@"\\t"]; break;
            case 0x2028: [out appendString:@"\\u2028"]; break;
            case 0x2029: [out appendString:@"\\u2029"]; break;
            default:
                if (c < 0x20) [out appendFormat:@"\\u%04x", (unsigned)c];
                else CFStringAppendCharacters((__bridge CFMutableStringRef)out, &c, 1);
        }
    }
    [out appendString:@"\""];
    return out;
}

static void evalToScript(NSString *json) {
    if (json == nil) return;
    NSString *code = [NSString stringWithFormat:
        @"(function(){var f=(typeof window!=='undefined'&&window.__FGSDK_onNative)||"
        @"(typeof globalThis!=='undefined'&&globalThis.__FGSDK_onNative);if(f)f(%@);})();",
        jsStringLiteral(json)];
    // Luôn đẩy sang vòng runloop kế của main thread (= thread JS của 2.4 trên iOS), kể cả khi đang ở
    // main: getter trả kết quả ngay trong lúc JS còn đang gọi xuống send: → không eval lồng vào giữa
    // lời gọi đó. Mirror runOnGLThread bên Android.
    dispatch_async(dispatch_get_main_queue(), ^{
        void (^ev)(NSString *) = gEvaluator;
        if (ev) ev(code);
    });
}

@implementation FGBridge2x

+ (void)installWithEvaluator:(void (^)(NSString *))evaluator {
    static BOOL installed = NO;
    if (installed) return;
    installed = YES;
    gEvaluator = [evaluator copy];

    // Thứ tự y hệt FGBridge2x.kt / FGBridge.mm: init SDK → nối emit → forward event.
    [FGSDKIOS initSDK];
    FGBridgeCoreIOS.emit = ^(NSString *json) { evalToScript(json); };
    [FGBridgeCoreIOS start];
}

+ (void)send:(NSString *)json {
    [FGBridgeCoreIOS handle:json];
}

+ (void)handleOpenURL:(NSURL *)url {
    [FGSDKIOS handleOpenURL:url];
}

@end
