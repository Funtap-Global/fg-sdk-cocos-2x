# fgsdk_podhelper.rb — helper CocoaPods cho FGSDK trên Cocos Creator 2.4.x (iOS).
#
# wire-fgsdk-2x-ios.js chép file này vào proj.ios_mac/fgsdk/ và chèn vào Podfile:
#   require_relative 'fgsdk/fgsdk_podhelper'
#   post_install   do |installer| fgsdk_post_install(installer)   end
#   post_integrate do |installer| fgsdk_post_integrate(installer) end
# Bản trong proj.ios_mac bị chép đè mỗi lần chạy wire — sửa ở package (native/ios/).

require 'pathname'

# = IOS_MIN của fg-build-defaults.js (sync-sdk --check đối chiếu). Firebase 12.10.0 (= Unity 4.1.0) cần iOS 15.0.
FGSDK_IOS_MIN = '15.0' unless defined?(FGSDK_IOS_MIN)

# Phần Xcode project của Unity FGIOSPostProcessBuild @4.1.0 (ModifyXcodeProject) áp lên target app — cùng dữ liệu
# với fg-build-defaults.js (IOS_LDFLAGS / IOS_CAPABILITIES). Framework thì podspec khai.
FGSDK_UNITY_LDFLAGS = %w[-ObjC -lxml2].freeze unless defined?(FGSDK_UNITY_LDFLAGS)
FGSDK_UNITY_CAPABILITIES = %w[com.apple.InAppPurchase].freeze unless defined?(FGSDK_UNITY_CAPABILITIES)

# Các key mà xcconfig của Pods cấp cho target app. Template Cocos 2.4 khai sẵn chúng ở target
# mà KHÔNG có $(inherited) → giá trị của Pods bị đè → link lỗi "Undefined symbols" (cả thư viện
# Swift mà Firebase kéo theo, vốn được tìm qua LIBRARY_SEARCH_PATHS của Pods).
FGSDK_INHERIT_KEYS = %w[
  OTHER_LDFLAGS
  HEADER_SEARCH_PATHS
  LIBRARY_SEARCH_PATHS
  FRAMEWORK_SEARCH_PATHS
  LD_RUNPATH_SEARCH_PATHS
].freeze unless defined?(FGSDK_INHERIT_KEYS)

def fgsdk_below_min?(version)
  v = version.to_s.strip
  return false unless v =~ /\A\d+(\.\d+)*\z/   # bỏ qua dạng $(RECOMMENDED_...)
  Gem::Version.new(v) < Gem::Version.new(FGSDK_IOS_MIN)
end

def fgsdk_inherits?(value)
  s = value.is_a?(Array) ? value.join(' ') : value.to_s
  s.include?('$(inherited)') || s.include?('${inherited}')
end

# Pod nào khai deployment target thấp hơn FGSDK_IOS_MIN → kéo lên. Xcode 14.3+ không còn libarclite cho
# target < 11 ("SDK does not contain libarclite") và Firebase 12 cần 15.0.
def fgsdk_post_install(installer)
  installer.pods_project.targets.each do |t|
    t.build_configurations.each do |c|
      cur = c.build_settings['IPHONEOS_DEPLOYMENT_TARGET']
      if cur.nil? || cur.to_s.strip.empty? || fgsdk_below_min?(cur)
        c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = FGSDK_IOS_MIN
      end
    end
  end
end

def fgsdk_flags_text(value)
  value.is_a?(Array) ? value.join(' ') : value.to_s
end

# Unity AddLdFlagIfMissing (U:FGIOSPostProcessBuild.cs:479-487): cờ đã có ở bất kỳ config nào thì thôi, chưa có
# thì thêm vào mọi config. Tạo mới kèm $(inherited) để không che OTHER_LDFLAGS của Pods.
def fgsdk_add_ldflag_if_missing(target, flag)
  return false if target.build_configurations.any? { |c| fgsdk_flags_text(c.build_settings['OTHER_LDFLAGS']).include?(flag) }
  target.build_configurations.each do |c|
    v = c.build_settings['OTHER_LDFLAGS']
    c.build_settings['OTHER_LDFLAGS'] =
      if v.nil? then ['$(inherited)', flag]
      elsif v.is_a?(Array) then v + [flag]
      else "#{v} #{flag}"
      end
  end
  true
end

# Capability (U:FGIOSPostProcessBuild.cs:471-473, #if UNITY_IAP_ENABLE) = TargetAttributes.SystemCapabilities.
def fgsdk_add_capability(project, target, cap)
  attrs = project.root_object.attributes
  ta = (attrs['TargetAttributes'] ||= {})
  t_attr = (ta[target.uuid] ||= {})
  caps = (t_attr['SystemCapabilities'] ||= {})
  return false if caps.key?(cap)
  caps[cap] = { 'enabled' => '1' }
  true
end

# Template Cocos 2.4 gắn base configuration RIÊNG cho target app (ios/UserConfigIOS.*.xcconfig) → CocoaPods không gắn
# được xcconfig của Pods (chỉ cảnh báo "did not set the base configuration of your project") → search path, -framework,
# PODS_ROOT… của Pods không vào app. $(inherited) ở cấp target KHÔNG cứu được vì Pods không nằm trong chuỗi kế thừa.
# Cách CocoaPods hướng dẫn: #include? xcconfig của Pods vào đầu xcconfig riêng đó (gặp thật ở 1.0.23).
def fgsdk_include_pods_xcconfig(agg, config)
  ref = config.base_configuration_reference
  return false if ref.nil?
  base = ref.real_path.to_s
  pods = agg.xcconfig_path(config.name).to_s
  return false if base.empty? || pods.empty? || File.expand_path(base) == File.expand_path(pods)
  return false unless File.file?(base)
  rel = Pathname.new(pods).relative_path_from(Pathname.new(base).dirname).to_s
  text = File.read(base)
  return false if text.include?(rel)
  File.write(base, "// FGSDK: setting cua CocoaPods (template dung xcconfig rieng nen Pods khong tu gan duoc)\n" \
                   "#include? \"#{rel}\"\n" + text)
  Pod::UI.puts "[FGSDK] #{File.basename(base)} += #include? xcconfig Pods (#{config.name})"
  true
end

# Chạy SAU khi CocoaPods đã ghi project của game → sửa thẳng target app:
#   - #include? xcconfig Pods vào xcconfig riêng của template (xem fgsdk_include_pods_xcconfig)
#   - thêm $(inherited) cho các key ở trên
#   - deployment target < 15.0 → 15.0 (pod build cho 15.0)
#   - tắt bitcode (pod hiện đại không còn bitcode; bật là lỗi link)
#   - phần Xcode của Unity 4.1.0: -ObjC/-lxml2, capability In-App Purchase, ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES
def fgsdk_post_integrate(installer)
  installer.aggregate_targets.each do |agg|
    project = agg.user_project
    next if project.nil?
    dirty = false
    agg.user_targets.each do |t|
      t.build_configurations.each do |c|
        fgsdk_include_pods_xcconfig(agg, c)   # sửa file .xcconfig, không phải project → không cần dirty
        bs = c.build_settings
        FGSDK_INHERIT_KEYS.each do |k|
          v = bs[k]
          next if v.nil? || fgsdk_inherits?(v)
          bs[k] = v.is_a?(Array) ? ['$(inherited)'] + v : "$(inherited) #{v}"
          dirty = true
        end
        if fgsdk_below_min?(bs['IPHONEOS_DEPLOYMENT_TARGET'])
          bs['IPHONEOS_DEPLOYMENT_TARGET'] = FGSDK_IOS_MIN
          dirty = true
        end
        if bs['ENABLE_BITCODE'].to_s == 'YES'
          bs['ENABLE_BITCODE'] = 'NO'
          dirty = true
        end
        # Unity ép YES ở target app (:443). Chỉ sửa khi target tự đặt khác YES: ghi YES cấp target khi chưa có làm
        # CocoaPods cảnh báo "overrides" mỗi lần pod install, còn xcconfig của Pods đã cấp YES khi có pod Swift.
        v = bs['ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES']
        if !v.nil? && v.to_s != 'YES'
          bs['ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES'] = 'YES'
          dirty = true
        end
      end
      next unless t.respond_to?(:product_type) && t.product_type == 'com.apple.product-type.application'
      FGSDK_UNITY_LDFLAGS.each { |f| dirty = true if fgsdk_add_ldflag_if_missing(t, f) }
      FGSDK_UNITY_CAPABILITIES.each { |cap| dirty = true if fgsdk_add_capability(project, t, cap) }
    end
    next unless dirty
    project.save
    Pod::UI.puts "[FGSDK] #{File.basename(project.path.to_s)}: target app += $(inherited), iOS >= #{FGSDK_IOS_MIN}, bitcode off, " \
                 "#{FGSDK_UNITY_LDFLAGS.join(' ')}, #{FGSDK_UNITY_CAPABILITIES.join(' ')}"
  end
end
