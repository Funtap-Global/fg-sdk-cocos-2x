//
//  FGIdentity.h — U:Public/Common/FGIdentity.cs + U:Plugins/iOS/FGKeychain.mm (mirror KA/identity/FGIdentity.kt).
//  `user_id` dùng chung cho Firebase / AppsFlyer (CUID) / MAX. UUID v4 chữ thường, SDK tự sinh ở lần mở app đầu.
//  iOS lưu Keychain (service = bundle id, account "fg_user_id", không đồng bộ iCloud, ThisDeviceOnly) → sống qua
//  gỡ/cài lại app trên cùng máy, có chủ đích như Unity. Gọi `Initialize` TRƯỚC consent và trước mọi SDK (FGSDKIOS initSDK).
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGIdentity : NSObject

/// UUID v4 lowercase. "" trước Initialize.
@property (class, nonatomic, readonly) NSString *UserId;

/**
 * Định danh dùng TRƯỚC 4.1.0, gửi kèm làm user property `legacy_device_id` để nối dữ liệu qua mốc chuyển đổi.
 * QD8: = IDFV (`FGConstValue.UserDeviceId`) — đúng giá trị CUID port Cocos đã gửi AF (= deviceUniqueIdentifier Unity iOS).
 */
@property (class, nonatomic, readonly) NSString *LegacyDeviceId;

/// Idempotent (U:FGIdentity.cs:33-49).
+ (void)Initialize;

@end

NS_ASSUME_NONNULL_END
