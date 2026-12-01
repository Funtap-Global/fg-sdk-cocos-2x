//
//  FGInternalData.mm — U:Public/Common/FGInternalData.cs (mirror KA/util/FGInternalData.kt).
//  LỆCH CÓ CHỦ Ý: Unity lưu qua FGPlayerprefHelper.SetBool (int 1/0); port đã phát hành lưu `setBool:` từ 1.0.0 → giữ
//  kiểu cũ (như Android §5). Đọc `boolForKey:` vẫn nhận cả NSNumber 1 do Unity/FGPlayerprefHelper ghi.
//
#import "FGInternalData.h"

static NSString *const kFGRemoveAdsKey = @"FGRemoveAds"; // key VERBATIM (Unity PlayerPrefs)

@implementation FGInternalData

+ (BOOL)IsRemoveAds {
    return [NSUserDefaults.standardUserDefaults boolForKey:kFGRemoveAdsKey]; // default NO như Kotlin
}

+ (void)setIsRemoveAds:(BOOL)value {
    [NSUserDefaults.standardUserDefaults setBool:value forKey:kFGRemoveAdsKey];
}

@end
