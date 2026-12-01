//
//  FGIAPModels.h — mirror KA/iap/FGIAPModels.kt (spec §11).
//  Field JSON VERBATIM: consumablePack / nonConsumablePack / subscriptionPack.
//
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * spec §11 — iap_packs.json: chỉ product ID string, KHÔNG reward/display_name.
 * { "consumablePack": [...], "nonConsumablePack": [...], "subscriptionPack": [...] }
 * Field vắng trong JSON giữ default rỗng (mirror Gson default emptyList).
 */
@interface FGIAPPacks : NSObject
@property (nonatomic, copy) NSArray<NSString *> *consumablePack;
@property (nonatomic, copy) NSArray<NSString *> *nonConsumablePack;
@property (nonatomic, copy) NSArray<NSString *> *subscriptionPack;
+ (instancetype)fromDict:(NSDictionary *)dict;
@end

/**
 * Phân loại product (Unity ProductType). Android: Consumable/NonConsumable → INAPP, Subscription → SUBS;
 * StoreKit 1 query không phân loại — type chỉ dùng cho guard non-consumable + confirm order.
 */
typedef NS_ENUM(NSInteger, FGProductType) {
    FGProductTypeConsumable    = 0,
    FGProductTypeNonConsumable = 1,
    FGProductTypeSubscription  = 2,
};

/**
 * Cache 1 product sau khi fetch: title/localizedPriceString/localizedPrice/currency.
 * `priceString` = localizedPriceString (kèm ký hiệu tiền tệ) → GetProductPrice = giá user trả nếu bấm mua lúc này.
 * `priceMicros`/1e6 = localizedPrice (số thuần, chỉ nội bộ tracking iap_sdk value).
 * Phần giá gốc / offer (lệch Unity có chủ ý) mirror Kotlin `FGProductInfo` + `FGIAPPricing`.
 */
@interface FGProductInfo : NSObject
@property (nonatomic, copy, readonly) NSString *productId;
@property (nonatomic, assign, readonly) FGProductType type;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *priceString;
@property (nonatomic, assign, readonly) long long priceMicros;
@property (nonatomic, copy, readonly) NSString *currency;
/** SKProduct — `id` để giữ provider isolation cho model (mirror Kotlin `Any?`). */
@property (nonatomic, strong, readonly, nullable) id details;
/** = priceMicros / 1e6 (mirror Kotlin computed property). */
@property (nonatomic, assign, readonly) double localizedPrice;
/** Giá gốc; không có ưu đãi thì = priceString / priceMicros (init đặt sẵn). */
@property (nonatomic, copy) NSString *originalPriceString;
@property (nonatomic, assign) long long originalPriceMicros;
/** nil = không giảm. */
@property (nonatomic, strong, nullable) NSNumber *discountPercent;
/** offerId của offer làm `priceString` (nil = giá thường). */
@property (nonatomic, copy, nullable) NSString *offerId;
/** Đúng hình JSON của bridge (khớp Kotlin `FGOffer.ToMap`): offerId, basePlanId, price, priceMicros, discountPercent, tags, phases. */
@property (nonatomic, copy) NSArray<NSDictionary *> *offers;
@property (nonatomic, assign, readonly) BOOL hasDiscount;

/** JSON của `getProductInfo` — cùng key + thứ tự với Kotlin `FGProductInfo.ToMap`. */
- (NSDictionary *)toDict;

- (instancetype)initWithProductId:(NSString *)productId
                             type:(FGProductType)type
                            title:(NSString *)title
                      priceString:(NSString *)priceString
                      priceMicros:(long long)priceMicros
                         currency:(NSString *)currency
                          details:(id _Nullable)details;

@end

NS_ASSUME_NONNULL_END
