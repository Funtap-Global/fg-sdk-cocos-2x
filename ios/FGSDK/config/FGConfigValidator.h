//
//  FGConfigValidator.h — mirror KA/config/FGConfigValidator.kt (U:Config/FGConfigValidator.cs): kiểm config v2
//  lúc load. Luật, mức (Blocking/Warning), path và message verbatim.
//  Blocking ở ads ⇒ tầng ads KHÔNG init (U:Ads/Internal/FGAdsController.cs:55-60). Main: chỉ log, runtime không chặn.
//
#pragma once
#import <Foundation/Foundation.h>
#import "FGAdsConfig.h"
#import "FGMainConfig.h"

#if !defined(__OBJC__)
#error "FGConfigValidator.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, FGConfigIssueLevel) {
    /// Config vẫn dùng được, nhưng có chỗ chắc chắn không như người viết nghĩ.
    FGConfigIssueLevelWarning  = 0,
    /// KHÔNG init ads.
    FGConfigIssueLevelBlocking = 1,
};

/// Tên enum C# ("Warning" / "Blocking").
static inline NSString *FGConfigIssueLevelName(FGConfigIssueLevel l) {
    return l == FGConfigIssueLevelBlocking ? @"Blocking" : @"Warning";
}

@interface FGConfigIssue : NSObject
@property (nonatomic, readonly) FGConfigIssueLevel Level;
@property (nonatomic, copy, readonly) NSString *Path;
@property (nonatomic, copy, readonly) NSString *Message;
- (instancetype)initWithLevel:(FGConfigIssueLevel)level path:(NSString *)path message:(NSString *)message NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
// -description = toString C#: "[Level] Path: Message".
@end

@interface FGConfigValidationResult : NSObject
@property (nonatomic, copy, readonly) NSArray<FGConfigIssue *> *Issues;
@property (nonatomic, readonly) BOOL HasBlocking;
@property (nonatomic, readonly) NSInteger WarningCount;
/// "Config hợp lệ." khi không có issue; ngược lại mỗi issue một dòng "  [Level] Path: Message\n".
- (NSString *)Format;
@end

@interface FGConfigValidator : NSObject
@property (class, nonatomic, readonly) NSInteger ExpectedVersion; // 2
+ (FGConfigValidationResult *)ValidateAds:(nullable FGAdsConfig *)cfg;
+ (FGConfigValidationResult *)ValidateMain:(nullable FGMainConfig *)cfg;
@end

NS_ASSUME_NONNULL_END
