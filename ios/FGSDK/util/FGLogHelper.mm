//
//  FGLogHelper.mm — U:Public/Utils/FGLogHelper.cs (mirror KA/util/FGLogHelper.kt).
//
#import "FGLogHelper.h"
#import "FGBuildFlags.h"

@implementation FGLogHelper

+ (BOOL)Enabled { return !FGBuildFlags.DISABLE_SDK_DEBUGGER; }

+ (void)Log:(NSString *)message {
    if (self.Enabled) NSLog(@"GlobalSDK | [FG SDK] [LOG] %@", message);
}

+ (void)TrackingLog:(NSString *)message {
    if (self.Enabled) NSLog(@"GlobalSDK | [FG SDK] [Tracking] %@", message);
}

+ (void)Warning:(NSString *)message {
    if (self.Enabled) NSLog(@"GlobalSDK | [FG SDK] [WARNING] %@", message);
}

// Dấu cách cuối message là của Unity (U:FGLogHelper.cs:62) — giữ.
+ (void)Error:(NSString *)message {
    if (self.Enabled) NSLog(@"GlobalSDK | [FG SDK] [ERROR] %@ ", message);
}

+ (void)Exception:(id)ex {
    if (!self.Enabled || ex == nil) return;
    if ([ex isKindOfClass:NSException.class]) {
        NSException *e = (NSException *)ex;
        NSLog(@"GlobalSDK | [FG SDK] [EXCEPTION] %@: %@\n%@", e.name, e.reason, e.callStackSymbols);
    } else {
        NSLog(@"GlobalSDK | [FG SDK] [EXCEPTION] %@", ex);
    }
}

@end
