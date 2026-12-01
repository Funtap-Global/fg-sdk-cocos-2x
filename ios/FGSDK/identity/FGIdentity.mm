//
//  FGIdentity.mm — U:Public/Common/FGIdentity.cs + U:Plugins/iOS/FGKeychain.mm (mirror KA/identity/FGIdentity.kt).
//  Phần Keychain viết CoreFoundation thuần y FGKeychain.mm (không bridged-cast ngầm → chạy cả khi tắt ARC);
//  khác Unity ở chỗ trả OSStatus ra để tách "chắc chắn chưa có" khỏi "đọc lỗi" (QD3c).
//
#import "FGIdentity.h"
#import "../util/FGConstValue.h"
#import "../util/FGLogHelper.h"
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>

static NSString *const kStoreKey = @"fg_user_id";

static NSString *sUserId = @"";
static BOOL sInitialized = NO;

// ── Keychain (y FGKeychain.mm:13-34) ───────────────────────────────────────────

static CFMutableDictionaryRef FGKeychainQuery(CFStringRef account) {
    CFStringRef service = CFBundleGetIdentifier(CFBundleGetMainBundle());
    if (service == NULL) service = CFSTR("com.funtap.global.sdk");

    CFMutableDictionaryRef query = CFDictionaryCreateMutable(
        NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (query == NULL) return NULL;

    CFDictionarySetValue(query, kSecClass, kSecClassGenericPassword);
    CFDictionarySetValue(query, kSecAttrService, service);
    CFDictionarySetValue(query, kSecAttrAccount, account);
    // Không đồng bộ iCloud: một user_id gắn với MỘT thiết bị (U:FGKeychain.mm:28-30).
    CFDictionarySetValue(query, kSecAttrSynchronizable, kCFBooleanFalse);
    return query;
}

/// ⇔ `_fgKeychainLoad` (U:FGKeychain.mm:36-66). `*outText` = nội dung khi errSecSuccess ("" nếu không có data / không
/// giải mã UTF-8 được — Unity cũng ra chuỗi rỗng/không phải UUID và sinh lại).
static OSStatus FGKeychainLoad(NSString *key, NSString **outText) {
    *outText = @"";
    CFMutableDictionaryRef query = FGKeychainQuery((__bridge CFStringRef)key);
    if (query == NULL) return errSecAllocate;

    CFDictionarySetValue(query, kSecReturnData, kCFBooleanTrue);
    CFDictionarySetValue(query, kSecMatchLimit, kSecMatchLimitOne);

    CFTypeRef found = NULL;
    OSStatus status = SecItemCopyMatching(query, &found);
    CFRelease(query);

    if (status == errSecSuccess && found != NULL && CFGetTypeID(found) == CFDataGetTypeID()) {
        NSData *data = (NSData *)CFBridgingRelease(found);
        NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        *outText = text ?: @"";
    } else if (found != NULL) {
        CFRelease(found);
    }
    return status;
}

/// ⇔ `_fgKeychainSave` (U:FGKeychain.mm:68-92): Delete rồi Add (SecItemAdd trả errSecDuplicateItem nếu đã có).
static OSStatus FGKeychainSave(NSString *key, NSString *value) {
    CFMutableDictionaryRef query = FGKeychainQuery((__bridge CFStringRef)key);
    if (query == NULL) return errSecAllocate;

    SecItemDelete(query);

    OSStatus status = errSecParam;
    NSData *bytes = [value dataUsingEncoding:NSUTF8StringEncoding];
    if (bytes != nil) {
        CFDictionarySetValue(query, kSecValueData, (__bridge CFDataRef)bytes);
        // ThisDeviceOnly: không đi theo bản sao lưu iTunes/Finder sang thiết bị khác (U:FGKeychain.mm:83-85).
        CFDictionarySetValue(query, kSecAttrAccessible, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly);
        status = SecItemAdd(query, NULL);
    }
    CFRelease(query);
    return status;
}

static NSString *FGOSStatusText(OSStatus status) {
    CFStringRef msg = SecCopyErrorMessageString(status, NULL);
    NSString *text = msg != NULL ? (NSString *)CFBridgingRelease(msg) : @"";
    return [NSString stringWithFormat:@"OSStatus %d %@", (int)status, text];
}

// ── FGIdentity ────────────────────────────────────────────────────────────────

/// `Guid.TryParse` với chuỗi dài đúng 36 chỉ nhận dạng "D" (8-4-4-4-12 hex, hoa/thường đều được) — U:FGIdentity.cs:51-54.
static BOOL FGIsUuid(NSString *value) {
    if (value.length != 36) return NO;
    for (NSUInteger i = 0; i < 36; i++) {
        unichar c = [value characterAtIndex:i];
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (c != '-') return NO;
        } else if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) {
            return NO;
        }
    }
    return YES;
}

/// ⇔ `Guid.NewGuid().ToString("D").ToLowerInvariant()` — NSUUID là v4 ngẫu nhiên.
static NSString *FGNewUuid(void) {
    return [[NSUUID UUID].UUIDString lowercaseString];
}

@implementation FGIdentity

+ (NSString *)UserId {
    @synchronized(self) { return sUserId; }
}

+ (NSString *)LegacyDeviceId { return FGConstValue.UserDeviceId; }

+ (void)Initialize {
    @synchronized(self) {
        if (sInitialized) return;
        sInitialized = YES;

        NSString *stored = @"";
        OSStatus status = FGKeychainLoad(kStoreKey, &stored);
        if (status == errSecSuccess) {
            // iOS Unity không Trim (khác nhánh Android) — giữ nguyên chuỗi đọc được.
            if (FGIsUuid(stored)) {
                sUserId = stored;
                FG_LOG(@"[Identity] user_id = %@", sUserId);
                return;
            }
            // Quirk Unity 4.1.0 (giữ 100%, ⚠️5 phần còn lại): có item nhưng không phải UUID → sinh mới + GHI ĐÈ.
        } else if (status != errSecItemNotFound) {
            FG_ERR(@"[Identity] Đọc user_id lỗi: %@", FGOSStatusText(status));
            // LỆCH CÓ CHỦ Ý (QD3c): Unity coi mọi status ≠ success như "chưa có" → sinh id mới và GHI ĐÈ, làm lật user_id
            // của user cũ (vd errSecInteractionNotAllowed khi app được prewarm trước lần mở khoá đầu). id có thể vẫn còn
            // trong Keychain → chỉ dùng id tạm cho phiên này, không ghi.
            sUserId = FGNewUuid();
            FG_WARN(@"[Identity] Dùng user_id tạm trong phiên (không ghi) = %@", sUserId);
            return;
        }

        sUserId = FGNewUuid();
        OSStatus saved = FGKeychainSave(kStoreKey, sUserId);
        // Unity bỏ qua status của SecItemAdd; log thêm để biết vì sao id không sống qua phiên.
        if (saved != errSecSuccess) FG_ERR(@"[Identity] Lưu user_id lỗi: %@", FGOSStatusText(saved));
        FG_LOG(@"[Identity] Sinh user_id mới = %@", sUserId);
    }
}

@end
