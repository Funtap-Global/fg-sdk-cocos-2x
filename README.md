# Funtap Global SDK — Cocos Creator 2.4

Phiên bản: **4.1.5** · Cocos Creator **2.4.x** · Android + iOS

---

## Mục lục

- [1. Cài](#1-cài)
- [2. Đưa config vào project](#2-đưa-config-vào-project)
- [3. Android](#3-android)
- [4. iOS (trên máy Mac, cần Node.js)](#4-ios-trên-máy-mac-cần-nodejs)
- [5. Sử dụng SDK](#5-sử-dụng-sdk)
  - [5.1 Khởi động](#51-khởi-động)
  - [5.2 Người chơi](#52-người-chơi)
  - [5.3 Quảng cáo](#53-quảng-cáo)
  - [5.4 Tracking](#54-tracking)
  - [5.5 Mua hàng (IAP)](#55-mua-hàng-iap)
  - [5.6 Remote Config](#56-remote-config)
  - [5.7 Deeplink](#57-deeplink)
  - [5.8 Quyền riêng tư (GDPR)](#58-quyền-riêng-tư-gdpr)
  - [5.9 Kiểm tra quảng cáo khi test](#59-kiểm-tra-quảng-cáo-khi-test)
- [6. Native ads (Android, không bắt buộc)](#6-native-ads-android-không-bắt-buộc)
- [7. Cập nhật SDK](#7-cập-nhật-sdk)
- [Báo lỗi](#báo-lỗi)

---

## 1. Cài

Mở terminal ở thư mục gốc project (thư mục có `assets/`), chạy:

```bash
git clone --depth 1 --branch 4.1.5 https://github.com/Funtap-Global/fg-sdk-cocos-2x.git fgsdk-native
```

Ví dụ: project nằm ở `D:\Games\MyGame`, cài version `4.1.4`:

```bash
cd D:\Games\MyGame
git clone --depth 1 --branch 4.1.4 https://github.com/Funtap-Global/fg-sdk-cocos-2x.git fgsdk-native
```

Xong sẽ có:

- `--branch 4.1.4`: version SDK muốn cài, ghi đúng số version, không có chữ `v` (danh sách version ở mục **Tags** của repo).
- `fgsdk-native`: tên thư mục, **giữ nguyên** — script gắn SDK dựa vào tên này để tìm project.

Không dùng git: tải zip của tag `4.1.5` trên trang repo, giải nén vào `fgsdk-native/`.

## 2. Đưa config vào project

Tạo thư mục `fgsdk-config/` ở gốc project (lần đầu chạy bước gắn SDK ở mục 3 cũng tự tạo), rồi đưa **TOÀN BỘ** file config được cung cấp vào

```
<project>/fgsdk-config/
  fg_main_config.json
  fg_ads_config.json
  google-services.json
  GoogleService-Info.plist
  <tên-game>.keystore
  keystore_info.txt
  iap_packs.json            (nếu game có IAP, mẫu: fgsdk-native/iap_packs.sample.json)
```

- Không cần đổi tên: file có đuôi ` (1)` do trình duyệt thêm vẫn dùng được.

⚠️ Thư mục này chứa keystore và mật khẩu. **Không commit** lên git (bước gắn SDK tự thêm nó vào `.gitignore`).

## 3. Android

1. Cocos: **Project → Build** → Android → **Build** lần đầu. Chọn API Level **android-34**, tick **arm64-v8a**.
2. Double-click **`fgsdk-native/wire-fgsdk-2x.bat`**. Bước này:
   - chép config từ `fgsdk-config/` vào `assets/resources/`, keystore vào `Config/`;
   - chép wrapper vào `assets/Script/fgsdk/`;
   - thêm SDK và thư viện quảng cáo vào project Android.
3. Build panel: khai keystore đã chép vào `Config/` (mật khẩu trong `fgsdk-config/keystore_info.txt`, dòng **Store Password**).
4. **Compile** trong Build panel.

**Chạy lại bước 2** khi: đổi config, cập nhật SDK, cài / gỡ Native Advance, xoá thư mục `build/`.

Cờ build (gõ trong cmd ở gốc project):

```bash
fgsdk-native\wire-fgsdk-2x.bat -KeepSdkLog
```

```bash
fgsdk-native\wire-fgsdk-2x.bat -TestAds
```

`-KeepSdkLog` giữ log SDK để debug. `-TestAds` dùng ad test của AdMob, chỉ để test. Bản phát hành chạy **không có tham số**.

## 4. iOS (trên máy Mac, cần Node.js)

1. Cocos: Build → iOS lần đầu.
2. Ở gốc project chạy:

```bash
node fgsdk-native/tools/wire-fgsdk-2x-ios.js
```

Lệnh này chép config, thêm SDK vào project Xcode và chạy `pod install`. Mở file `.xcworkspace` để build. Chạy lại khi đổi config hoặc cập nhật SDK.

## 5. Sử dụng SDK

SDK **tự khởi tạo** khi mở app. Không cần gọi init.

```js
const { FGSDK } = require('fgsdk');
```

const { FGSDK } = require('fgsdk');NOTE

Quy ước chung:

- Hàm lấy dữ liệu (`get*`, `is*`), `show*`, `buy*` trả **Promise**.
- Hàm `on*` nhận callback và trả về **hàm huỷ đăng ký**.
- Chạy trong editor / web (không có native): hàm không làm gì, getter trả giá trị mặc định, `show*` xong ngay.

Tham số `placement`, `playMode`, `level` có ở hầu hết hàm quảng cáo: chỉ để ghi tracking, không ảnh hưởng ad nào hiện.

### 5.1 Khởi động

```js
FGSDK.onSDKReady(() => {
  cc.log('SDK sẵn sàng');            // gọi đúng 1 lần, đăng ký muộn vẫn được gọi
});

const version = await FGSDK.getSdkVersion();   // "4.1.5"
```

SDK hỏi consent (form GDPR, iOS thêm popup ATT) rồi mới khởi tạo quảng cáo và tracking. Chậm nhất 20 giây sau khi người chơi trả lời consent, SDK báo sẵn sàng.

### 5.2 Người chơi

```js
const userId = await FGSDK.getUserId();          // id SDK tự sinh, dùng chung cho AppsFlyer / Firebase / MAX
const source = await FGSDK.getUserSource();      // "Unknown" | "Organic" | "Campaign"
const media = await FGSDK.getMediaSource();      // nguồn cài (vd "googleadwords_int")
const campaign = await FGSDK.getCampaignName();

FGSDK.onUserSourceResolved((s) => cc.log('nguồn người chơi:', s));
```

Lần cài đầu, AppsFlyer trả nguồn sau vài giây nên gọi sớm sẽ ra `"Unknown"`. Cần chính xác thì nghe `onUserSourceResolved`.

### 5.3 Quảng cáo

**Interstitial** — Promise luôn xong đúng 1 lần (khi đóng ad, hoặc ngay nếu không có ad):

```js
await FGSDK.showInterstitial('level_clear', 'classic', 12);
// tiếp tục game
```

**Rewarded** — Promise **chỉ xong khi người chơi được thưởng**:

```js
FGSDK.showRewarded('double_coin', 'classic', 12, undefined, (reason) => {
  cc.log('không được thưởng:', reason);   // not_ready | user_closed | display_failed | sdk_not_ready | disabled
}).then(() => {
  giveReward();
});
```

**Banner / MRec / App Open:**

```js
FGSDK.loadBanner();
FGSDK.showBanner('home', 'classic', 12);
FGSDK.hideBanner();

FGSDK.loadMRec();
FGSDK.showMRec('shop', 'classic', 12);
FGSDK.hideMRec();

FGSDK.showAppOpen('resume', 'classic', 12);
```

**Kiểm tra / mua gỡ quảng cáo:**

```js
const ready = await FGSDK.isRewardedReady();   // ẩn nút "Xem quảng cáo" khi chưa có ad
FGSDK.removeAds();                             // sau khi người chơi mua gói Remove Ads
const removed = await FGSDK.isRemoveAds();
```

Thứ tự mạng quảng cáo (MAX / AdMob), bật tắt từng loại ad, vị trí banner… đều lấy từ `fg_ads_config.json`, không cần sửa code.

### 5.4 Tracking

Hàm có sẵn, tên event và tham số đã đúng chuẩn dashboard:

```js
FGSDK.logLevelStart(12, 3, 1, 'classic');                    // level, playCount, loseCount, playMode
FGSDK.logLevelEnd(12, 3, 1, 'classic', 45, true, 'clear');   // ... playDuration (giây), success, reason

FGSDK.logEarnResource('classic', 12, 'coin', 'gold', 50, 'reward', 'chest', '', 200);
FGSDK.logSpendResource('classic', 12, 'booster', 'gold', 30, 'shop', 'buy', 'sword', 'booster', 170);

FGSDK.logTutorial('success', 'step_3');
FGSDK.logLoadingStart('home');
FGSDK.logLoadingEnd('home', true, 1.8);
FGSDK.logShopEnter();
```

Event tuỳ ý và user property:

```js
FGSDK.logEvent('open_daily_gift', { day: 3 });          // gửi Firebase
FGSDK.logEvent('af_tutorial', {}, ['AppsFlyer']);       // chỉ định nơi nhận: 'Firebase' | 'AppsFlyer'
FGSDK.setUserProperties({ vip_level: 3 });
```

Quảng cáo, mua hàng, mở app… SDK **tự log**, không cần gọi.

### 5.5 Mua hàng (IAP)

Khai các gói trong `iap_packs.json` (đặt trong `fgsdk-config/`).

```js
const { FGSDK } = require('fgsdk');IAP

FGSDK.purchase('com.game.pack1', 'shop', 'classic', 12, (status, message) => {
  switch (status) {
    case FGPurchaseStatus.Success:
      givePack('com.game.pack1');
      saveGame();
      break;
    case FGPurchaseStatus.Pending:
      showWaiting();        // chờ thanh toán, callback sẽ được gọi lại khi có kết quả
      break;
    case FGPurchaseStatus.Cancelled:
      break;                // người chơi huỷ, không cần báo
    default:
      showError(status);    // PaymentDeclined, AlreadyOwned, ProductNotFound, StoreUnavailable, NotInitialized, Failed
  }
});
```

**Đơn về ngoài lượt mua** (app tắt ngay sau khi trả tiền, đơn chờ vừa có tiền…). Gọi **một lần lúc khởi động**, sau khi load save:

```js
FGSDK.setPurchaseHandler((productId, orderId) => {
  givePack(productId);
  saveGame();
  return true;              // true = đã giao đồ
});
```

Hiện giá:

```js
const price = await FGSDK.getProductPrice('com.game.pack1');   // "$1.99", "29.000 ₫"… theo quốc gia người chơi

const info = await FGSDK.getProductInfo('com.game.pack1');     // giá gốc + giá ưu đãi
if (info && info.hasDiscount) {
  showPrice(info.price, info.originalPrice, info.discountPercent);
}
```

Khác:

```js
const owned = await FGSDK.productIsPurchased('remove_ads');   // gói không tiêu hao / subscription còn hạn
await FGSDK.restorePurchases();                               // iOS bắt buộc có nút Restore
```

### 5.6 Remote Config

```js
const maxRetry = await FGSDK.getRemoteConfigInt('max_retry', 3);      // tham số 2 = giá trị mặc định
const showPromo = await FGSDK.getRemoteConfigBool('show_promo', false);
const title = await FGSDK.getRemoteConfigString('promo_title', '');
const layout = await FGSDK.getRemoteConfigValue('shop_layout', { rows: 2 });   // giá trị JSON

FGSDK.onRemoteConfigFetched(() => {
  // có giá trị mới
});
```

### 5.7 Deeplink

```js
const link = await FGSDK.getDeeplinkResult();
if (link) {
  const [action, value] = link;
  // vd action = "open_shop", value = 2
}
```

### 5.8 Quyền riêng tư (GDPR)

```js
if (await FGSDK.isConsentFormAvailable()) {
  // hiện nút "Privacy settings" trong màn Cài đặt
}
await FGSDK.showPrivacyOptionsForm();
```

### 5.9 Kiểm tra quảng cáo khi test

```js
FGSDK.showMediationDebugger();   // AppLovin MAX
FGSDK.openAdInspector();         // AdMob, Android, chỉ trên test device
```

Chỉ dùng khi test, đừng để trong bản phát hành.

Toàn bộ hàm và chú thích: `assets/Script/fgsdk/fgsdk.d.ts`.

## 6. Native ads (Android, không bắt buộc)

```bash
git clone --depth 1 --branch <version> https://github.com/Funtap-Global/fg-sdk-native-advance.git fgsdk-modules/native-advance
```

Cài xong chạy lại bước gắn SDK Android. Xem README của repo [fg-sdk-native-advance](https://github.com/Funtap-Global/fg-sdk-native-advance).

## 7. Cập nhật SDK

```bash
cd fgsdk-native
git fetch --depth 1 origin tag <version-mới>
git checkout <version-mới>
```

Rồi chạy lại bước gắn SDK (Android: mục 3 bước 2, iOS: mục 4).

## Báo lỗi

Bước gắn SDK sinh file `*_BUILD_INFO.txt`. **Gửi kèm file này** khi báo lỗi.
