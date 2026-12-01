//
//  FGBannerRequest.h — mirror KA/event/FGBannerRequest.kt (U:Public/Common/FGBannerRequest.cs, Unity 4.1.2).
//
//  Lần gọi ShowBanner / HideBanner GẦN NHẤT của game.
//
//  Vì sao phải nằm ngoài orchestrator: ads chỉ init SAU consent (form UMP, popup ATT), mà màn đầu game rất hay gọi
//  ShowBanner đúng trong khoảng đó. Lúc ấy orchestrator chưa tồn tại (FGEvent::Ads::ShowBanner còn rỗng) hoặc chưa
//  Ready (canProcessRequest trả NO) ⇒ lệnh rơi vào hư không, banner load xong không biết game từng muốn hiện, phải
//  đợi game gọi lại lần nữa. Ghi ý muốn ở tầng facade thì lệnh nào cũng được nhớ, bất kể SDK đang ở đâu.
//
//  Ý muốn của game LUÔN thắng remote `IsBannerAutoShow`: auto-show chỉ có tác dụng khi game chưa gọi lần nào trong
//  phiên. Đã Hide thì phải Show lại mới hiện. Game không dùng trực tiếp.
//
#pragma once
#import <Foundation/Foundation.h>
#import "../util/FGSDKDefines.h"

#if !defined(__OBJC__)
#error "FGBannerRequest.h là ObjC++ — chỉ include từ file .mm"
#endif

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, FGBannerIntent) {
    FGBannerIntentNone = 0,
    FGBannerIntentShow,
    FGBannerIntentHide,
};

@interface FGBannerRequest : NSObject

@property (class, nonatomic, readonly) FGBannerIntent Intent;

/// Quirk Unity (giữ 100%, ⚠️Q11): auto-show dùng placement "auto_show", playMode nil, level 0.
@property (class, nonatomic, readonly) NSString *Placement;
@property (class, nonatomic, readonly, nullable) NSString *PlayMode;
@property (class, nonatomic, readonly) double Level;
@property (class, nonatomic, readonly) FGParams Parameters;

+ (void)Show:(NSString *)placement
    playMode:(nullable NSString *)playMode
       level:(double)level
  parameters:(FGParams)parameters;

+ (void)Hide;

/// U: `[RuntimeInitializeOnLoadMethod(SubsystemRegistration)]` — iOS không giữ state qua lần chạy, chỉ dùng cho test.
+ (void)Reset;

@end

NS_ASSUME_NONNULL_END
