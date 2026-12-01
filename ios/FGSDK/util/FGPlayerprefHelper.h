//
//  FGPlayerprefHelper.h — U:Public/Utils/FGPlayerprefHelper.cs (mirror KA/util/FGPlayerprefHelper.kt).
//  PlayerPrefs iOS của Unity = NSUserDefaults.standardUserDefaults, key verbatim KHÔNG prefix → dùng y chỗ đó (user nâng
//  từ bản Unity sang port, hoặc bản port cũ, đọc lại được cùng key). Bool lưu int 1/0 như Unity.
//  Phần Vector/Quaternion/Color/Object/List của Unity không port (không module native nào dùng).
//  Đọc sai kiểu (key lưu String mà GetInt) → default, như PlayerPrefs.
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FGPlayerprefHelper : NSObject

+ (void)SetBool:(NSString *)name value:(BOOL)value;
+ (BOOL)GetBool:(NSString *)name defaultValue:(BOOL)defaultValue;

+ (void)SetInt:(NSString *)name value:(NSInteger)value;
+ (NSInteger)GetInt:(NSString *)name defaultValue:(NSInteger)defaultValue;

+ (void)SetFloat:(NSString *)name value:(float)value;
+ (float)GetFloat:(NSString *)name defaultValue:(float)defaultValue;

+ (void)SetString:(NSString *)name value:(NSString *)value;
+ (NSString *)GetString:(NSString *)name defaultValue:(NSString *)defaultValue;

/// ⇔ `PlayerPrefs.HasKey` (objectForKey != nil).
+ (BOOL)HasKey:(NSString *)name;
/// ⇔ `PlayerPrefs.DeleteKey`.
+ (void)DeleteKey:(NSString *)name;
+ (void)ResetData:(NSString *)key;

@end

NS_ASSUME_NONNULL_END
