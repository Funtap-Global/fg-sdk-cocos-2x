// fgsdk.d.ts — Type contract cho FGSDK bridge (Funtap Global SDK, logic = Unity 4.1.0) trên **Cocos Creator 2.4.x**.
//
// Đi kèm fgsdk.js (CommonJS). Dùng:
//   import FGSDK from "./fgsdk";                 // default
//   import { FGSDK, FGSDK_COCOS_VERSION, FGPurchaseStatus } from "./fgsdk";
// Cơ chế: jsb.reflection (JS→native) + window.__FGSDK_onNative (native→JS). KHÔNG có JSB binding tay.
// Native full màn hiện → mặc định cc.director.pause() + cc.audioEngine.pauseAll() (đóng → resume); đổi bằng setNativePauseHandler.

/** Thông tin 1 quảng cáo đi kèm ad event. Field verbatim `FGAdsInfo` Unity. */
export interface FGAdsInfo {
  AdID: string;
  AdFormat: string;
  NetworkName: string;
  NetworkPlacement: string;
  Placement: string;
  CreativeIdentifier: string;
  Revenue: number;
  RevenuePrecision: string;
  LatencyMillis: number;
  DspName: string;
}

/**
 * FGEvent.ProviderType (tên verbatim). AppLovin không còn là provider (4.1.0).
 * `"Facebook"`: lõi 4.1.0 đã gỡ Facebook (2026-10-08; Cocos 3.x ≤ 1.0.7 / Flutter ≤ 1.0.5 đã phát hành vẫn còn) — giá trị giữ
 * để code game cũ biên dịch. Event chỉ định riêng `["Facebook"]` KHÔNG tới provider analytics nào (Firebase / AppsFlyer),
 * không lọt sang provider khác. NHƯNG mirror AppLovin của SDK chạy sau router cho MỌI event, không xét `providers` (chỉ khi
 * MAX đã init) ⇒ event cùng tên vẫn lên AppLovin: `level_start`, `level_end` (success "true" → level_complete),
 * `resource_source` / `resource_sink` (→ virtual_resource_transaction), `tut_action` (name "success" → tutorial_complete),
 * `ad_revenue_sdk` (→ ad_view), `ad_click`. Vd `logEvent("level_start", {level: 3}, ["Facebook"])` → AppLovin level_start.
 */
export type ProviderType = "Firebase" | "AppsFlyer" | "Facebook";

/** Bag param — số nguyên → int_value, số có phần thập phân → double_value (JS: 5 và 5.0 đều là số nguyên). */
export type FGParams = Record<string, string | number | boolean | null>;

/**
 * Vị trí MRec: `{x,y}` = TÂM MRec, pixel màn hình, gốc DƯỚI-TRÁI. Số = preset theo provider đang giữ MRec:
 * MAX 0 TopLeft·1 TopCenter·2 TopRight·3 Centered·4 CenterLeft·5 CenterRight·6 BottomLeft·7 BottomCenter·8 BottomRight;
 * AdMob 0 Top·1 Bottom·2 TopLeft·3 TopRight·4 BottomLeft·5 BottomRight·6 Center.
 */
export type MRecPosition = number | { x: number; y: number };

/** Hàm hủy đăng ký listener. */
export type FGUnsubscribe = () => void;

/** Nguồn người chơi (AppsFlyer). */
export type FGUserSource = "Unknown" | "Organic" | "Campaign";

/** Lý do rewarded không trả thưởng. */
export type FGRewardFailReason = "disabled" | "not_ready" | "sdk_not_ready" | "user_closed" | "display_failed" | string;

/** Handler pause riêng của game khi native full màn hiện/đóng. */
export type FGNativePauseHandler = (paused: boolean) => void;

/**
 * Kết quả purchase (tên verbatim enum Unity). `Pending` chưa phải kết quả cuối: callback được gọi lại khi tiền về.
 * Native gửi tên lạ thì wrapper coi là `Failed`.
 */
export type FGPurchaseStatus =
  | "Success" | "Pending" | "Cancelled" | "PaymentDeclined" | "AlreadyOwned"
  | "ProductNotFound" | "StoreUnavailable" | "NotInitialized" | "Failed";
/** Hằng tên = giá trị, vd `FGPurchaseStatus.Success === "Success"`. */
export const FGPurchaseStatus: { readonly [K in FGPurchaseStatus]: K };

/** Callback của purchase. `message` chỉ để log. */
export type FGPurchaseCallback = (status: FGPurchaseStatus, message: string) => void;

/** Handler đơn về ngoài lượt mua. Đồng bộ, `true` = đã cộng đồ (SDK confirm đơn). */
export type FGPurchaseHandler = (productId: string, orderId: string) => boolean;

/** Pha giá subscription. recurrenceMode: 1 lặp vô hạn (giá thường) · 2 lặp N kỳ (giới thiệu) · 3 một lần (trial). */
export interface FGPricePhase {
  price: string;
  priceMicros: number;
  /** ISO 8601: `P1W`, `P1M`, `P1Y`… */
  billingPeriod: string;
  billingCycleCount: number;
  recurrenceMode: number;
}
/** Một cách mua của product. `offerId === null` = giá thường. */
export interface FGOffer {
  offerId: string | null;
  /** Chỉ subscription Android: base plan chứa offer. */
  basePlanId: string | null;
  /** Giá trả ở lần thanh toán đầu (subscription có trial ⇒ 0). */
  price: string;
  priceMicros: number;
  discountPercent: number | null;
  tags: string[];
  phases: FGPricePhase[];
}
/**
 * Kết quả getProductInfo. `price`/`priceMicros` = giá người chơi trả nếu bấm mua lúc này (= getProductPrice); không có
 * ưu đãi thì `originalPrice === price`. `priceMicros` = giá × 1.000.000 — dùng để tính, đừng parse chuỗi `price`.
 * iOS: `price` luôn là giá thường; gói consumable / non-consumable không có giảm giá từ store; giá giới thiệu của
 * subscription nằm trong `offers` (`offerId: "introductory"`).
 */
export interface FGProductInfo {
  productId: string;
  type: "consumable" | "nonConsumable" | "subscription";
  title: string;
  /** Mã ISO 4217: "USD", "VND"… */
  currency: string;
  price: string;
  priceMicros: number;
  originalPrice: string;
  originalPriceMicros: number;
  hasDiscount: boolean;
  discountPercent: number | null;
  /** Offer đang làm `price` (null = giá thường). buyProduct/purchase không truyền offerId thì mua offer này. */
  offerId: string | null;
  offers: FGOffer[];
}

/** Version của package Cocos 2.4 (≠ getSdkVersion() = version native SDK). */
export const FGSDK_COCOS_VERSION: string;

export interface FGSDKApi {
  // ── Core ──
  getSdkVersion(): Promise<string>;
  isInit(): Promise<boolean>;
  /** Gọi 1 lần khi SDK ready (đăng ký muộn → gọi ngay). */
  onSDKReady(h: () => void): FGUnsubscribe;
  getUserId(): Promise<string>;
  isFromUACampaign(): Promise<boolean>;
  getUserSource(): Promise<FGUserSource>;
  getMediaSource(): Promise<string>;
  getCampaignName(): Promise<string>;
  /** USD/impression inter đầu tiên; chưa có → -1. */
  getFirstInterEcpm(): Promise<number>;
  /** USD/impression rewarded đầu tiên; chưa có → -1. */
  getFirstRewardEcpm(): Promise<number>;
  showPrivacyOptionsForm(): Promise<boolean>;
  isConsentFormAvailable(): Promise<boolean>;
  canRequestAds(): Promise<boolean>;
  hasConsentForAds(): Promise<boolean>;
  resetConsentState(): void;
  isRemoveAds(): Promise<boolean>;
  /** QA: Mediation Debugger của AppLovin MAX. */
  showMediationDebugger(): void;
  /** QA: Ad Inspector của AdMob (Android, test device). */
  openAdInspector(): void;

  // ── Tracking ──
  /**
   * @param providers BỎ TRỐNG = CHỈ Firebase (Android lẫn iOS — native gán [Firebase]), không phải tất cả; cần AppsFlyer
   *   thì truyền ["AppsFlyer"] / ["Firebase", "AppsFlyer"]. Tên phân biệt hoa thường; tên lạ / "AppLovin" bị native bỏ + log
   *   (không rơi về Firebase); mảng không còn tên hợp lệ (kể cả []) hoặc chỉ ["Facebook"] → không provider analytics nào nhận.
   *   Mirror AppLovin không phụ thuộc `providers` — xem ProviderType.
   */
  logEvent(name: string, params?: FGParams, providers?: ProviderType[]): void;
  setUserProperties(props: FGParams): void;
  logLevelStart(level: number, playCount: number, loseCount: number, playMode: string, extra?: FGParams): void;
  /** playDuration số nguyên (long). */
  logLevelEnd(level: number, playCount: number, loseCount: number, playMode: string, playDuration: number, success: boolean, reason: string, extra?: FGParams): void;
  /** amount/balance số nguyên. */
  logEarnResource(playMode: string, level: number, itemType: string, name: string, amount: number, earnPlacement: string, item: string, booster: string, balance: number, extra?: FGParams): void;
  /** amount/balance số nguyên. */
  logSpendResource(playMode: string, level: number, itemType: string, name: string, amount: number, spendPlacement: string, spendReason: string, item: string, booster: string, balance: number, extra?: FGParams): void;
  logTutorial(actionName: string, actionValue: string, extra?: FGParams): void;
  /** `game_shop_enter` → AppLovin. */
  logShopEnter(): void;
  logLoadingStart(placement: string, extra?: FGParams): void;
  logLoadingEnd(placement: string, isLoad: boolean, loadTime: number, extra?: FGParams): void;
  /** level số thực. */
  logIAPShow(playMode: string, level: number, location: string, type: string, productId: string, extra?: FGParams): void;
  /** level số thực. */
  logIAPClick(playMode: string, level: number, location: string, type: string, productId: string, extra?: FGParams): void;

  // ── Ads ── `group` (AdMob) luôn là tham số CUỐI.
  loadInterstitial(group?: string): void;
  isInterstitialReady(group?: string): Promise<boolean>;
  /** Resolve đúng 1 lần: ad đóng hoặc không hiện được. */
  showInterstitial(placement: string, playMode: string, level: number, params?: FGParams, group?: string): Promise<void>;
  loadRewarded(): void;
  isRewardedReady(): Promise<boolean>;
  /** Resolve CHỈ khi có thưởng; không thưởng → onFailed(reason). */
  showRewarded(placement: string, playMode: string, level: number, params?: FGParams, onFailed?: (reason: FGRewardFailReason) => void): Promise<void>;
  loadAppOpen(group?: string): void;
  isAppOpenReady(group?: string): Promise<boolean>;
  showAppOpen(placement: string, playMode: string, level: number, params?: FGParams, group?: string): void;
  loadBanner(): void;
  /** Không tự nạp — hiện khi provider nạp xong. */
  showBanner(placement: string, playMode: string, level: number, params?: FGParams): void;
  hideBanner(): void;
  loadMRec(): void;
  showMRec(placement: string, playMode: string, level: number, params?: FGParams, position?: MRecPosition): void;
  updateMRecPosition(position: MRecPosition): void;
  hideMRec(): void;
  destroyMRec(): void;
  isMRecReady(): Promise<boolean>;
  /** px: x = rộng, y = cao. */
  getMRecSize(): Promise<{ x: number; y: number }>;
  removeAds(): void;

  // ── Native advance (Android) ──
  isNativeAdsAvailable(): Promise<boolean>;
  loadNativeAd(group: string): void;
  isNativeAdReady(group: string): Promise<boolean>;
  /** Resolve đúng 1 lần khi đóng / không hiện được. */
  showNativeInter(group: string, playMode?: string, level?: number, placement?: string): Promise<void>;
  showNativeInline(group: string, playMode?: string, level?: number, placement?: string): void;
  hideNativeAd(group: string): void;
  setNativeExpanded(group: string, expanded: boolean): void;
  isNativeExpanded(group: string): Promise<boolean>;
  /** null = mặc định cc.director.pause()/resume() + cc.audioEngine.pauseAll()/resumeAll(). */
  setNativePauseHandler(fn: FGNativePauseHandler | null): void;

  // ── RemoteConfig ──
  getRemoteConfigInt(key: string, def?: number): Promise<number>;
  getRemoteConfigBool(key: string, def?: boolean): Promise<boolean>;
  getRemoteConfigString(key: string, def?: string): Promise<string>;
  /** ⇔ GetRemoteConfigValue<T>: JSON → object; thiếu/lỗi → def. */
  getRemoteConfigValue<T>(key: string, def: T): Promise<T>;
  isRemoteConfigReady(): Promise<boolean>;

  // ── IAP ──
  activateRemoveAds(): void;
  /**
   * Callback có thể chạy 2 lần: `Pending` rồi `Success` khi tiền về trong phiên. Không có native: `NotInitialized`.
   * Mỗi đơn chỉ vào một chỗ (callback này hoặc handler của setPurchaseHandler).
   */
  purchase(productId: string, location: string, playMode: string, level: number, callback: FGPurchaseCallback, offerId?: string): void;
  /**
   * @returns [ok, transactionId]. Đơn chờ thanh toán: Promise tiếp tục chờ, tiền về trong phiên thì resolve true.
   * `offerId` bỏ trống = mua offer đang hiện; offer không tồn tại ⇒ lỗi "Offer not found".
   */
  buyProduct(productId: string, location: string, playMode: string, level: number, offerId?: string): Promise<[boolean, string]>;
  /** Gọi một lần lúc khởi động, sau khi load save. Gọi lại là thay handler, null là bỏ. */
  setPurchaseHandler(handler: FGPurchaseHandler | null): void;
  restorePurchases(): Promise<boolean>;
  productIsPurchased(productId: string): Promise<boolean>;
  getProductPurchaseCount(productId: string): Promise<number>;
  getProductTitle(productId: string): Promise<string>;
  getProductPrice(productId: string): Promise<string>;
  /** Giá gốc + giá ưu đãi + mọi offer, đọc trực tiếp từ store. Chưa load store / không có product → null. */
  getProductInfo(productId: string): Promise<FGProductInfo | null>;

  // ── Deeplink ── @returns [action, value] hoặc null.
  getDeeplinkResult(): Promise<[string, number] | null>;

  // ── Event subscribe ── mọi hàm on* trả về FGUnsubscribe.
  /** Raw ad event. format: interstitial|app_open|reward|banner|mrec. */
  onAdEvent(format: string, name: string, handler: (info: FGAdsInfo | null) => void): FGUnsubscribe;

  // Interstitial — request = adUnitId lúc nạp; failed_to_load = null.
  onInterstitialRequest(h: (adUnitId: string) => void): FGUnsubscribe;
  onInterstitialLoaded(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onInterstitialFailedToLoad(h: (info: null) => void): FGUnsubscribe;
  onInterstitialShown(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onInterstitialFailedToShow(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onInterstitialClicked(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onInterstitialClosed(h: (info: FGAdsInfo) => void): FGUnsubscribe;

  // AppOpen
  onAppOpenRequest(h: (adUnitId: string) => void): FGUnsubscribe;
  onAppOpenLoaded(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onAppOpenFailedToLoad(h: (info: null) => void): FGUnsubscribe;
  onAppOpenShown(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onAppOpenFailedToShow(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onAppOpenClicked(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onAppOpenClosed(h: (info: FGAdsInfo) => void): FGUnsubscribe;

  // Rewarded
  onRewardedRequest(h: (adUnitId: string) => void): FGUnsubscribe;
  onRewardedLoaded(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onRewardedFailedToLoad(h: (info: null) => void): FGUnsubscribe;
  onRewardedShown(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onRewardedFailedToShow(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onRewardedClicked(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onRewardedClosed(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onRewardedCompleted(h: (info: FGAdsInfo) => void): FGUnsubscribe;

  // Banner — shown/hidden = null.
  onBannerRequest(h: (adUnitId: string) => void): FGUnsubscribe;
  onBannerLoaded(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onBannerFailedToLoad(h: (info: null) => void): FGUnsubscribe;
  onBannerShown(h: (info: null) => void): FGUnsubscribe;
  onBannerHidden(h: (info: null) => void): FGUnsubscribe;
  onBannerClicked(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onBannerRevenuePaid(h: (info: FGAdsInfo) => void): FGUnsubscribe;

  // MRec — shown/hidden = null.
  onMRecRequest(h: (adUnitId: string) => void): FGUnsubscribe;
  onMRecLoaded(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onMRecFailedToLoad(h: (info: null) => void): FGUnsubscribe;
  onMRecShown(h: (info: null) => void): FGUnsubscribe;
  onMRecHidden(h: (info: null) => void): FGUnsubscribe;
  onMRecClicked(h: (info: FGAdsInfo) => void): FGUnsubscribe;
  onMRecRevenuePaid(h: (info: FGAdsInfo) => void): FGUnsubscribe;

  // IAP callbacks
  onIAPInitialized(h: (ok: boolean) => void): FGUnsubscribe;
  onPurchaseProcessing(h: (productId: string) => void): FGUnsubscribe;
  onPurchaseCompleted(h: (productId: string, txId: string) => void): FGUnsubscribe;
  onPurchaseFailed(h: (productId: string, reason: string) => void): FGUnsubscribe;
  onRestorePurchasesCompleted(h: (ok: boolean) => void): FGUnsubscribe;

  // RemoteConfig / attribution / native pause
  onRemoteConfigFetched(h: () => void): FGUnsubscribe;
  onUserSourceResolved(h: (source: FGUserSource) => void): FGUnsubscribe;
  onNativePause(h: (paused: boolean) => void): FGUnsubscribe;
}

export const FGSDK: FGSDKApi;
declare const _default: FGSDKApi;
export default _default;
