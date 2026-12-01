#
# FGSDK.podspec — pod native iOS cho Cocos Creator 2.4.x: lõi SDK (FGSDK/) + glue FGBridge2x.
#
# KHÔNG sửa bản nằm trong proj.ios_mac/fgsdk/ — wire-fgsdk-2x-ios.js chép đè mỗi lần chạy.
# Podfile trỏ tới bằng:  pod 'FGSDK', :path => 'fgsdk'
# Bỏ mạng quảng cáo không dùng (Phase 21) — chọn subspec, mặc định = đủ cả 3:
#     pod 'FGSDK', :path => 'fgsdk', :subspecs => ['Core', 'MAX', 'AdMob']   # đủ (= không ghi :subspecs)
#     pod 'FGSDK', :path => 'fgsdk', :subspecs => ['Core', 'MAX']            # chỉ AppLovin MAX
#     pod 'FGSDK', :path => 'fgsdk', :subspecs => ['Core', 'AdMob']          # chỉ AdMob
#     pod 'FGSDK', :path => 'fgsdk', :subspecs => ['Core']                   # không mạng ads nào
#
# Khác podspec bản 3.x:
#   - glue FGBridge2x NẰM TRONG pod (engine-agnostic; phần cần header cocos2d-x là 1 block ở
#     AppController) → không phải thêm file nguồn nào vào xcodeproj của game.
#   - config đi theo pod (`resources`) → CocoaPods chép vào app bundle, nơi SDK đọc bằng
#     [NSBundle mainBundle]. Không có bước này SDK thấy MainConfig null và BỎ INIT, không báo lỗi.
#
Pod::Spec.new do |s|
  s.name             = 'FGSDK'
  s.version          = '1.0.0'
  s.summary          = 'Funtap Global SDK — native iOS (Objective-C++) cho Cocos Creator 2.4.x.'
  s.homepage         = 'https://funtapglobal.com'
  s.license          = { :type => 'Proprietary' }
  s.author           = { 'Funtap' => 'ducta@funtap.vn' }
  s.source           = { :path => '.' }

  s.platform         = :ios, '15.0'   # Firebase 12.10.0 (= Unity 4.1.0) khai minTargetSdk 15.0 — = IOS_MIN fg-build-defaults.js
  s.requires_arc     = true
  # Podfile của game có `use_frameworks!` thì pod này VẪN build static: resources của pod static
  # được chép vào app bundle; framework động thì nằm trong FGSDK.framework → mainBundle không thấy.
  s.static_framework = true

  # ObjC++ C++17 (SDK dùng std::function / std::optional / inline variable)
  s.pod_target_xcconfig = {
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY'           => 'libc++',
  }

  s.frameworks = 'StoreKit', 'AppTrackingTransparency', 'AdSupport', 'Network', 'UIKit', 'Foundation', 'Security', 'AdServices', 'UserNotifications' # Security: Keychain giữ user_id (FGIdentity, 4.1.0)
  # Unity FGIOSPostProcessBuild @4.1.0 gắn vào target app: AdServices, UserNotifications, CoreTelephony (weak), -lxml2
  # (danh sách = fg-build-defaults.js; sync-sdk --check đối chiếu cả 3 podspec).
  s.weak_frameworks = 'CoreTelephony'
  s.libraries = 'xml2'

  # ── Subspec (Phase 21): mạng quảng cáo không dùng thì pod của nó không được link vào app ──────────────────────
  # Core = toàn bộ source + glue + consent UMP (luôn kèm, QD21.6) + tracking/RC/IAP. MAX / AdMob chỉ thêm pod SDK +
  # define FGSDK_HAS_MAX / FGSDK_HAS_ADMOB (CocoaPods gộp GCC_PREPROCESSOR_DEFINITIONS của mọi subspec vào target FGSDK);
  # code bọc #if theo define đó (FGSDK/util/FGSDKDefines.h). Mặc định = đủ → Podfile cũ không ghi :subspecs vẫn như trước.
  # Biến block cố ý đặt `s` (che `s` gốc): wire-fgsdk-2x-ios.js, sync-sdk và app Setup đọc bản ghim bằng regex dòng
  # `s.dependency 'Pod', 'bản'`. Dependency nội bộ viết có ngoặc để các regex đó không coi nó là pod third-party.
  s.default_subspecs = 'Core', 'MAX', 'AdMob'

  s.subspec 'Core' do |s|
    s.source_files        = 'FGSDK/**/*.{h,mm}', 'Bridge2x/*.{h,mm}'
    # AppController chỉ cần FGBridge2x.h. Header lõi có C++ (std::function, inline variable) —
    # để private cho khỏi lọt vào umbrella header khi build dạng framework.
    s.public_header_files = 'Bridge2x/*.h'

    s.resources = 'config/*.{json,plist}'

    # Có cờ này = build qua subspec: thiếu FGSDK_HAS_MAX / _ADMOB nghĩa là KHÔNG chọn, dù header có lọt vào search path.
    s.pod_target_xcconfig = { 'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) FGSDK_PODSPEC_SUBSPECS=1' }

    # Third-party — khớp FGSDK.podspec bản 3.x + funtap_global_sdk.podspec (sync-sdk.js đối chiếu).
    s.dependency 'GoogleUserMessagingPlatform', '3.1.0'        # consent UMP §6.1 — = Unity 4.1.0
    s.dependency 'FirebaseAnalytics', '12.10.0'                # tracking §9 — = Unity 4.1.0 (Firebase iOS 12.10.0)
    s.dependency 'FirebaseRemoteConfig', '12.10.0'             # remote config §10 — = Unity 4.1.0
    # AppsFlyer GHIM đúng bản Unity (AppsFlyerDependencies.xml): để trống CocoaPods kéo 7.x — major mới, code
    # ObjC++ viết cho 6.x, và Android đã dính cặp lệch làm connector chết lặng (mất af_purchase).
    s.dependency 'AppsFlyerFramework', '6.17.8'   # tracking §9.4
    s.dependency 'PurchaseConnector', '6.17.8'    # ROI360 af_purchase §11 (StoreKit 1)
  end

  s.subspec 'MAX' do |s|
    s.dependency('FGSDK/Core')
    s.dependency 'AppLovinSDK', '13.6.0'                       # ads MAX §7 — = Unity 4.1.0
    s.pod_target_xcconfig = { 'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) FGSDK_HAS_MAX=1' }
  end

  # Kèm subspec này thì Info.plist BẮT BUỘC có GADApplicationIdentifier — GMA dừng app ngay lúc mở nếu thiếu.
  s.subspec 'AdMob' do |s|
    s.dependency('FGSDK/Core')
    s.dependency 'Google-Mobile-Ads-SDK', '~> 13.0'            # AdMob §8 — = Unity 4.1.0
    s.pod_target_xcconfig = { 'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) FGSDK_HAS_ADMOB=1' }
  end
end
