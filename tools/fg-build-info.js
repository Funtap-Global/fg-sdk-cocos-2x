// KHÔNG thêm shebang (#!): worker build của Cocos 3.x require file này qua wrapper riêng, dòng #! thành lỗi cú pháp.
/*
 * fg-build-info.js — sinh file BUILD INFO cạnh thư mục build, cho CẢ 3 engine
 * (Cocos 3.x · Cocos 2.x · Flutter) và CẢ 2 nền (Android · iOS).
 *
 * PORT từ Unity `Packages/com.funtap.global.sdk/Public/Editor/BuildInfo.cs` @4.1.0
 * (FGBuildInfoCollector). Giữ thứ tự section + tên section + căn cột của Unity để người soát
 * build đọc file của Unity và của Cocos/Flutter thấy như nhau.
 *
 * KHÁC Unity ở NGUỒN dữ liệu (bắt buộc, vì không có PlayerSettings/EDM4U/define symbol):
 *   - id / key / devkey      → fg_main_config.json (v2; v1 của 3.2.6 vẫn đọc — QD2)
 *                              + fg_ads_config.json (providers, maxSdkKey, admobAppId, max, admob)
 *   - version third-party    → Android: fgsdk-deps.gradle / app-build.gradle (bản pin trong package)
 *                              iOS: Podfile.lock (bản CocoaPods thật sự giải ra)
 *   - package name / version → build.gradle[.kts] | Info.plist | project.pbxproj | pubspec.yaml
 *   - define FG_TEST_ADS / DISABLE_SDK_DEBUGGER → cờ build QD12: caller truyền vào, không thì đọc
 *     meta-data `com.funtap.global.sdk.*` trong AndroidManifest app / key Boolean trong Info.plist
 *
 * Thêm so với Unity (cố ý): Engine/Platform, `Package (config)` đối chiếu package thật, tầng giá
 * MAX (floors), trạng thái AAR native fgnative, IAP/BILLING, CONSENT, khối ANDROID vs iOS, MẠNG QUẢNG CÁO
 * ĐÓNG GÓI (Phase 21: mạng nào vào app + lý do; dòng version ghi "không kèm" cho mạng bị bỏ). Luôn in
 * CẢ [Android] LẪN [iOS] dù build nền nào — lệch giữa 2 nền là thứ hay lọt nhất khi soát build.
 *
 * Dùng:
 *   node fg-build-info.js --project <root> --engine flutter|cocos3x|cocos2x
 *                         --platform android|ios [--out <file|dir>]
 *                         [--config <fg_main_config.json>] [--ads-config <fg_ads_config.json>]
 *                         [--deps <fgsdk-deps.gradle|app-build.gradle>] [--podlock <Podfile.lock>]
 *                         [--sdk-version 4.1.0] [--pkg-version 1.0.0] [--build-output <path>]
 *                         [--plist <Info.plist>] [--pbxproj <project.pbxproj>]   (iOS: bundle id / version)
 *                         [--manifest <AndroidManifest.xml>] [--fgnative <fgnative-lib-release.aar>]
 *                         [--test-ads on|off] [--disable-sdk-debugger on|off]  (bỏ trống = tự đọc)
 *                         [--app-name <ten>]   (dự phòng App Name khi manifest/Info.plist không cho tên thật)
 *                         [--app-gradle <app/build.gradle>]   (Cocos 2.x: module app đã gắn SDK, mặc định tự tìm)
 * Native Advance (AAR fgnative, cài riêng): đọc <project>/fgsdk-modules/native-advance/ (native-advance.json + AAR).
 */

'use strict';
var fs = require('fs');
var path = require('path');
var crypto = require('crypto');

var W = 63;                        // bề ngang kẻ ngang — khớp Unity ("─".PadRight(63))
var SDK_VERSION_DEFAULT = '4.1.0'; // verbatim Unity FGConstValue.SdkVersion @4.1.0
var CONFIG_VERSION = 2;            // FGConfigValidator.ExpectedVersion
var META_PREFIX = 'com.funtap.global.sdk.';   // QD12: tiền tố meta-data Android của cờ build
var FLAG_TEST_ADS = 'FG_TEST_ADS';
var FLAG_NO_LOG = 'DISABLE_SDK_DEBUGGER';
// sha256 AAR native đã biết → in version (khoá ở tools/sync-sdk.js, QD9). Bản khác: so với aarSha256 trong native-advance.json.
var FGNATIVE_KNOWN = { 'B0EFEA9473836AF62975D465022CC3A17F4F862E5707A9D2EDF92B3334C65B57': '0.11.0-dev' };
// Native Advance cài riêng (Phase 24, như gói UPM riêng của Unity): FGSDK Setup ghi AAR + native-advance.json vào đây.
var NATIVE_ADVANCE_DIR = ['fgsdk-modules', 'native-advance'];
var NATIVE_AAR = 'fgnative-lib-release.aar';
// Adapter MAX (Phase 25): danh mục = fg-max-adapters.json CẠNH script này (sync-sdk rải từ master native/tools, = bản ghim Unity);
// lựa chọn của game = <project>/fgsdk-modules/max-adapters.json {"adapters": [id…]}, chung Android + iOS. Adapter chỉ vào app khi
// nền đó kèm MAX. Adapter `gma` (google / googleadmanager) kéo Google Mobile Ads theo.
var MAX_ADAPTERS_FILE = 'max-adapters.json';
var MAX_ADAPTER_CATALOG = (function () {
    try { return JSON.parse(fs.readFileSync(path.join(__dirname, 'fg-max-adapters.json'), 'utf-8')).adapters || []; }
    catch (e) { return []; }
})();

// FGTestAdUnits (U:Config/FGTestAdUnits.cs:32-50) — VERBATIM. MRec dùng banner unit (AdMob không có test MREC).
var TEST_UNITS = {
    android: {
        banner: 'ca-app-pub-3940256099942544/6300978111', interstitial: 'ca-app-pub-3940256099942544/1033173712',
        rewarded: 'ca-app-pub-3940256099942544/5224354917', appOpen: 'ca-app-pub-3940256099942544/9257395921',
        native: 'ca-app-pub-3940256099942544/2247696110'
    },
    ios: {
        banner: 'ca-app-pub-3940256099942544/2934735716', interstitial: 'ca-app-pub-3940256099942544/4411468910',
        rewarded: 'ca-app-pub-3940256099942544/1712485313', appOpen: 'ca-app-pub-3940256099942544/5575463023'
    }
};

// ── tiện ích ─────────────────────────────────────────────────────────────────
function rule(ch) { return new Array(W + 1).join(ch || '─'); }
function pad(s, n) { s = String(s); return s + new Array(Math.max(1, n - s.length + 1)).join(' '); }
function empty(v) { return v === undefined || v === null || v === ''; }
function row(label, value) { return pad(label, 18) + ': ' + (empty(value) ? 'null' : value); }
// Khối FUNTAP GLOBAL SDK của Unity căn 19 cột ("Version            :").
function row19(label, value) { return pad(label, 19) + ': ' + (empty(value) ? 'null' : value); }
function readJson(p) { try { return JSON.parse(fs.readFileSync(p, 'utf-8')); } catch (e) { return null; } }
function readText(p) { try { return fs.readFileSync(p, 'utf-8'); } catch (e) { return ''; } }
function exists(p) { try { return !!p && fs.existsSync(p); } catch (e) { return false; } }
function isObj(o) { return !!o && typeof o === 'object' && !Array.isArray(o); }
function arr(a) { return Array.isArray(a) ? a : []; }
function blank(s) { return empty(s) || String(s).trim() === ''; }
function stamp(d) {
    function p2(n) { return (n < 10 ? '0' : '') + n; }
    return d.getFullYear() + '-' + p2(d.getMonth() + 1) + '-' + p2(d.getDate()) + ' ' +
        p2(d.getHours()) + ':' + p2(d.getMinutes()) + ':' + p2(d.getSeconds());
}
function firstExisting(list) {
    for (var i = 0; i < list.length; i++) if (exists(list[i])) return list[i];
    return '';
}
/** on|off|true|false|1|0 → boolean; trống → undefined (= tự đọc từ manifest/plist). */
function tri(v) {
    if (v === undefined || v === null || v === '') return undefined;
    if (typeof v === 'boolean') return v;
    v = String(v).trim().toLowerCase();
    return v === 'on' || v === 'true' || v === '1' || v === 'yes';
}

function parseArgs(argv) {
    var o = {}, map = {
        '--project': 'project', '--engine': 'engine', '--platform': 'platform', '--out': 'out',
        '--config': 'config', '--ads-config': 'adsConfig', '--deps': 'deps', '--podlock': 'podlock',
        '--sdk-version': 'sdkVersion', '--pkg-version': 'pkgVersion', '--build-output': 'buildOutput',
        '--plist': 'plist', '--pbxproj': 'pbxproj', '--manifest': 'manifest', '--fgnative': 'fgnative',
        '--test-ads': 'testAds', '--disable-sdk-debugger': 'disableSdkDebugger', '--app-name': 'appName',
        '--app-gradle': 'appGradle', '--native-advance': 'nativeAdvance', '--max-adapters': 'maxAdapters'
    };
    for (var i = 2; i < argv.length; i++) {
        var k = map[argv[i]];
        if (k) o[k] = argv[++i];
    }
    return o;
}

// ── version third-party ──────────────────────────────────────────────────────
// Android: đọc thẳng file deps đi kèm package — đây CHÍNH là version sẽ vào APK, vì AAR không gói
// kèm third-party. Nhận cả `implementation("g:a:v")` lẫn `implementation "g:a:v"`.
function androidDeps(depsPath) { return androidDepsText(readText(depsPath)); }
function androidDepsText(src) {
    var out = {};
    if (!src) return out;
    var re = /(?:implementation|api)\s*\(?\s*(?:platform\s*\(\s*)?["']([^"':]+):([^"':]+):?([^"']*)["']/g, m;
    while ((m = re.exec(src)) !== null) {
        out[m[1] + ':' + m[2]] = m[3] || '(theo BOM)';
    }
    return out;
}
function dep(map, key) { return map[key] || ''; }

// iOS: Podfile.lock là nơi biết version thật CocoaPods giải ra.
function iosPods(lockPath) { return iosPodsText(readText(lockPath)); }
function iosPodsText(src) {
    var out = {};
    if (!src) return out;
    var lines = src.split(/\r?\n/), inPods = false;
    for (var i = 0; i < lines.length; i++) {
        var l = lines[i];
        if (/^PODS:/.test(l)) { inPods = true; continue; }
        if (inPods && /^\S/.test(l)) break;               // hết khối PODS
        if (!inPods) continue;
        var m = /^\s{2}-\s+([^\s(]+)\s+\(([^)]+)\)/.exec(l); // "  - FirebaseAnalytics (11.6.0):"
        if (m) out[m[1]] = m[2];
    }
    return out;
}
function pod(map, name) {
    if (map[name]) return map[name];
    var keys = Object.keys(map);
    for (var i = 0; i < keys.length; i++) if (keys[i].indexOf(name + '/') === 0) return map[keys[i]];
    return '';
}
/** "Android: X, iOS: Y" — format Unity (GetGoogleMobileAdsVersion / GetAppsFlyerVersion...). */
function verPair(A, P, depKey, podName) {
    return 'Android: ' + (dep(A, depKey) || 'unknown') + ', iOS: ' + (pod(P, podName) || 'chưa pod install');
}

// ── mạng quảng cáo đóng gói (Phase 21) ───────────────────────────────────────
// Bản build chỉ mang thư viện của mạng có trong providers ⇒ dòng version không được báo AppLovin / GMA "có" khi không kèm.
// Luật CHUNG 3 engine (= adnetworks.ts bản 3.x, fgsdk-deps.gradle 2.x / Flutter, podspec, tool fetch / wire): tên trim + chữ
// thường, MAX ⇔ max|applovin|applovin_max, AdMob ⇔ admob|google_admob, native ⇔ native|nativeadvance (native chạy trên GMA;
// iOS là subspec AdMob). Thiếu file / JSON hỏng / không có khối providers → kèm ĐỦ; có providers mà list nền thiếu / rỗng →
// không mạng nào. Nguồn tin cậy nhất mỗi engine: 3.x = khối FGSDK hook vừa ghi / Podfile :subspecs; 2.x Android = config mà
// fgsdk-deps.gradle đọc (ext.fgsdkAdsConfig) + AAR fgnative; Flutter Android = config plugin đọc lúc build; iOS 2.x = Podfile
// :subspecs, Flutter = dòng đánh dấu Fetch ghi vào ios/Podfile (không có thì tính như podspec).
var AD_MAX = ['max', 'applovin', 'applovin_max'];
var AD_ADMOB = ['admob', 'google_admob'];
var AD_NATIVE = ['native', 'nativeadvance'];
var ADS_FILE = 'fg_ads_config.json';

/** Áp luật chung lên 1 file config: { max, admob, native, gma, names (null = kèm đủ), problem (null = theo providers) }. */
function adPlan(file, plat) {
    var full = { max: true, admob: true, native: true, gma: true, names: null, problem: null };
    var text;
    try { text = fs.readFileSync(file, 'utf-8'); } catch (e) { full.problem = 'chưa có ' + ADS_FILE; return full; }
    var cfg;
    try { cfg = JSON.parse(text.charAt(0) === '\uFEFF' ? text.slice(1) : text); } catch (e) { full.problem = ADS_FILE + ' lỗi JSON'; return full; }
    var prov = isObj(cfg) ? cfg.providers : null;
    if (!isObj(prov)) { full.problem = ADS_FILE + ' không có khối providers'; return full; }
    var names = arr(prov[plat]).map(function (n) { return String(n == null ? '' : n).trim().toLowerCase(); })
        .filter(function (n) { return n !== ''; });
    var has = function (set) { return names.some(function (n) { return set.indexOf(n) !== -1; }); };
    var o = { max: has(AD_MAX), admob: has(AD_ADMOB), native: has(AD_NATIVE), names: names, problem: null };
    o.gma = o.admob || o.native;
    return o;
}
function planReason(p, plat) {
    if (p.problem) return 'kèm đủ vì thiếu config (' + p.problem + ')';
    return 'theo providers.' + plat + (p.names.length ? ' = [' + p.names.join(', ') + ']' : ' rỗng');
}
/** b = { known, max, gma, admob, native, reason, note } — admob/native chỉ để ghi nhãn Android. */
function netLabel(b, plat) {
    var parts = [];
    if (b.max) parts.push('MAX');
    if (plat === 'ios') { if (b.gma) parts.push('AdMob'); }
    else {
        if (b.admob) parts.push('AdMob');
        if (b.native) parts.push('native');
        if (b.gma && !b.admob && !b.native) parts.push('Google Mobile Ads');
    }
    return parts.length ? parts.join(' + ') : 'không mạng nào (chỉ lõi SDK)';
}
function fullBundle(reason, note) {
    return { known: true, max: true, gma: true, admob: true, native: true, reason: reason, note: note || '' };
}
function fromPlan(p, plat, note) {
    return { known: true, max: p.max, gma: p.gma, admob: p.admob, native: p.native, reason: planReason(p, plat), note: note || '' };
}
function unknownBundle(reason) {
    return { known: false, max: true, gma: true, admob: true, native: true, reason: reason, note: '' };
}
function relTo(root, p) { return path.relative(root, p).replace(/\\/g, '/'); }

/** Khối "// FGSDK BEGIN … // FGSDK END" do extension 3.x ghi vào app/build.gradle mỗi lần Build. */
function cocos3xAndroidBundle(root, ctx) {
    var appDir = path.join(root, 'native', 'engine', 'android', 'app');
    var gradle = readText(path.join(appDir, 'build.gradle'));
    var b = gradle.indexOf('// FGSDK BEGIN'), e = b >= 0 ? gradle.indexOf('// FGSDK END', b) : -1;
    if (b < 0 || e < 0) return unknownBundle('chưa có khối FGSDK trong native/engine/android/app/build.gradle (chưa Build Android?)');
    var block = gradle.slice(b, e), deps = androidDepsText(block);
    var out = { known: true, max: !!deps['com.applovin:applovin-sdk'], gma: !!deps['com.google.android.gms:play-services-ads'], note: '' };
    var nativeLib = !!deps['androidx.constraintlayout:constraintlayout'];
    // Dòng hook ghi: "// mạng quảng cáo đóng gói: MAX + AdMob — providers.android = [max, admob]" (kèm đủ: "ĐỦ … — <lý do>").
    var cm = /\/\/\s*mạng quảng cáo đóng gói:\s*(.*)$/m.exec(block);
    if (cm) {
        var sep = cm[1].indexOf(' — ');
        var label = (sep >= 0 ? cm[1].slice(0, sep) : cm[1]).trim(), why = sep >= 0 ? cm[1].slice(sep + 3).trim() : '';
        var full = /^ĐỦ(\s|$)/.test(label);   // \b của JS không coi Đ/Ủ là chữ
        out.admob = out.gma && /\bAdMob\b/.test(label);
        out.native = nativeLib && /\bnative\b/.test(label);
        out.reason = full ? 'kèm đủ vì thiếu config (' + why + ')' : 'theo ' + why;
    } else {
        out.admob = out.gma;
        out.native = nativeLib;
        out.reason = 'khối FGSDK do extension bản cũ ghi (luôn kèm đủ)';
    }
    if (out.native && !exists(path.join(appDir, 'libs', NATIVE_AAR))) {
        out.native = false;
        out.note = ctx.nativeAdvance.installed ? 'thiếu app/libs/' + NATIVE_AAR + ' → native ads tắt' : NATIVE_MISSING_NOTE;
    }
    return out;
}
var NATIVE_MISSING_NOTE = 'chưa cài Native Advance, native ads tắt';

/** 2.x: Gradle đọc config qua ext.fgsdkAdsConfig (wire ghi vào app/build.gradle) mỗi lần build; AAR fgnative do wire chép. */
function cocos2xAndroidBundle(root, ctx, opts) {
    var appGradle = opts.appGradle || firstExisting(cocos2xProj(root, ['proj.android-studio', 'app', 'build.gradle']));
    var g = readText(appGradle);
    if (!g) return unknownBundle('chưa có proj.android-studio/app/build.gradle (chưa Build Android?)');
    if (g.indexOf('FGSDK auto-wire') === -1) return unknownBundle('chưa gắn SDK vào project Android (chạy wire-fgsdk-2x)');
    var appDir = path.dirname(appGradle);
    var depsText = readText(path.join(appDir, 'fgsdk-deps.gradle')) || readText(opts.deps || firstExisting(ENGINE.cocos2x.deps(root)));
    if (depsText.indexOf('fgsdkAdsConfig') === -1) return fullBundle('fgsdk-deps.gradle bản cũ luôn kèm đủ (cập nhật SDK rồi chạy lại wire-fgsdk-2x)');
    var m = /^\s*ext\.fgsdkAdsConfig\s*=\s*(['"])((?:\\.|(?!\1).)*)\1/m.exec(g), out;
    if (!m) out = fullBundle('kèm đủ vì chưa đặt ext.fgsdkAdsConfig (chạy lại wire-fgsdk-2x)');
    else {
        var rel = m[2].replace(/\\(['"\\])/g, '$1');
        out = fromPlan(adPlan(path.isAbsolute(rel) ? rel : path.join(appDir, rel), 'android'), 'android');
    }
    // Gradle chỉ thêm AAR app/libs khi file có VÀ (block wire có ext.fgsdkNativeAdvanceDir thì) thư mục cài còn AAR — thiếu là
    // native tắt dù config có.
    var naKnown = /^\s*ext\.fgsdkNativeAdvanceDir\s*=/m.test(g);
    if (out.native && (!exists(path.join(appDir, 'libs', NATIVE_AAR)) || (naKnown && !ctx.nativeAdvance.installed))) {
        out.native = false;
        out.note = ctx.nativeAdvance.installed ? 'thiếu app/libs/' + NATIVE_AAR + ' → native ads tắt, chạy lại wire-fgsdk-2x' : NATIVE_MISSING_NOTE;
    }
    return out;
}

/** Flutter: fgsdk-deps.gradle của plugin đọc android/app/src/main/assets/fg_ads_config.json mỗi lần build; AAR ở fgsdk-modules. */
function flutterAndroidBundle(root, ctx, opts) {
    var depsText = readText(opts.deps || firstExisting(ENGINE.flutter.deps(root)));
    if (!depsText) return unknownBundle('chưa có funtap_global_sdk/android/fgsdk-deps.gradle');
    if (depsText.indexOf('fgsdkAdNative') === -1) return fullBundle('plugin bản cũ luôn kèm đủ (cập nhật SDK)');
    var out = fromPlan(adPlan(ctx.adsFor('android'), 'android'), 'android');
    // Plugin chỉ khai AAR khi đã cài (fgsdk-deps.gradle đọc fgsdk-modules/native-advance). Plugin đời trước mang AAR trong gói.
    if (out.native && !ctx.nativeAdvance.installed && depsText.indexOf('native-advance') !== -1) {
        out.native = false;
        out.note = NATIVE_MISSING_NOTE;
    }
    return out;
}

/** Pod FGSDK trong Podfile: null = không có dòng nào; [] = có mà không ghi subspec (podspec mặc định = đủ). */
function podfileSubspecs(text) {
    var found = null;
    String(text || '').split(/\r?\n/).forEach(function (l) {
        var line = l.replace(/#.*$/, '');
        var m = /^\s*pod\s+['"]FGSDK(?:\/(\w+))?['"](.*)$/.exec(line);
        if (!m) return;
        found = found || [];
        if (m[1]) { if (found.indexOf(m[1]) === -1) found.push(m[1]); return; }
        var ss = /:subspecs\s*=>\s*\[([^\]]*)\]/.exec(m[2]);
        if (ss) (ss[1].match(/['"][^'"]+['"]/g) || []).forEach(function (q) {
            var n = q.slice(1, -1);
            if (found.indexOf(n) === -1) found.push(n);
        });
    });
    return found;
}
/** Pod đã cài (Podfile.lock): { max, gma } hoặc null khi lock chưa có pod FGSDK / funtap_global_sdk. */
function lockAds(lockText) {
    var pods = iosPodsText(lockText), keys = Object.keys(pods), sub = {}, root = false;
    keys.forEach(function (k) {
        var m = /^(FGSDK|funtap_global_sdk)(?:\/(\w+))?$/.exec(k);
        if (!m) return;
        if (m[2]) sub[m[2]] = true; else root = true;
    });
    if (sub.Core) return { max: !!sub.MAX, gma: !!sub.AdMob };
    // Pod bản trước Phase 21 (không subspec) kéo thẳng AppLovin + GMA.
    if (root) return { max: !!pods.AppLovinSDK, gma: !!pods['Google-Mobile-Ads-SDK'] };
    return null;
}
function iosSet(b) { return 'Core' + (b.max ? ' + MAX' : '') + (b.gma ? ' + AdMob' : ''); }

/**
 * Thư mục package Flutter: cài bằng FGSDK Setup / installer thì ở <root>/funtap_global_sdk/; cài bằng git (pubspec `git:`)
 * thì nằm trong pub-cache — đọc .dart_tool/package_config.json (flutter pub get ghi) để biết đường dẫn thật.
 */
function flutterPkgDir(root) {
    var local = path.join(root, 'funtap_global_sdk');
    if (fs.existsSync(path.join(local, 'pubspec.yaml'))) return local;
    try {
        var cfg = JSON.parse(readText(path.join(root, '.dart_tool', 'package_config.json')));
        var p = (cfg.packages || []).filter(function (x) { return x.name === 'funtap_global_sdk'; })[0];
        if (p && p.rootUri) {
            var uri = p.rootUri;
            var dir = /^file:\/\//.test(uri)
                ? decodeURIComponent(uri.replace(/^file:\/\/\/?/, process.platform === 'win32' ? '' : '/'))
                : path.resolve(root, '.dart_tool', uri);
            if (fs.existsSync(dir)) return dir;
        }
    } catch (e) { /* chưa pub get */ }
    return local;
}

function iosBundle(engineKey, root, ctx, opts) {
    var lockPath = opts.podlock || ENGINE[engineKey].podlock(root);
    var podDir = path.dirname(lockPath);
    var cfgPlan = adPlan(ctx.adsFor('ios'), 'ios');
    var out;
    if (engineKey === 'flutter') {
        var spec = readText(path.join(flutterPkgDir(root), 'ios', 'funtap_global_sdk.podspec'));
        if (spec && !/\bs\.subspec\b/.test(spec)) out = fullBundle('plugin bản cũ luôn kèm đủ (cập nhật SDK)');
        else {
            // Fetch ghi "# FGSDK pod quang cao (providers.ios): Core + MAX + AdMob (…)" theo đúng luật podspec.
            var mk = /^# FGSDK pod quang cao \(providers\.ios\): ([^(\r\n]*)/m.exec(readText(path.join(podDir, 'Podfile')));
            if (mk) {
                var set = mk[1];
                out = { known: true, max: /\bMAX\b/.test(set), gma: /\bAdMob\b/.test(set), note: '' };
                out.reason = (cfgPlan.problem ? planReason(cfgPlan, 'ios') : 'theo providers.ios') + ', dòng đánh dấu ios/Podfile';
            } else {
                out = fromPlan(cfgPlan, 'ios');
                out.reason += ', podspec chọn lúc pod install';
            }
        }
    } else {
        var podfile = readText(path.join(podDir, 'Podfile'));
        if (!podfile) return unknownBundle('chưa có ' + relTo(root, path.join(podDir, 'Podfile')) + ' (chưa build iOS trên Mac?)');
        var subs = podfileSubspecs(podfile);
        if (subs === null) return unknownBundle('Podfile chưa có pod FGSDK');
        if (!subs.length) {
            out = fullBundle(cfgPlan.problem ? planReason(cfgPlan, 'ios') : 'Podfile không ghi :subspecs (mặc định đủ)');
        } else {
            out = { known: true, max: subs.indexOf('MAX') !== -1, gma: subs.indexOf('AdMob') !== -1, note: '' };
            var same = out.max === cfgPlan.max && out.gma === cfgPlan.gma;
            out.reason = 'Podfile :subspecs [' + subs.join(', ') + ']' + (same ? ', ' + planReason(cfgPlan, 'ios')
                : ', khác ' + planReason(cfgPlan, 'ios').replace(/^theo /, '') + ' → ' +
                (engineKey === 'cocos2x' ? 'chạy lại wire-fgsdk-2x-ios.js' : 'build iOS lại'));
        }
    }
    var lockText = readText(lockPath);
    var inst = lockText ? lockAds(lockText) : null;
    if (!lockText) out.note = 'chưa pod install';
    else if (inst && (inst.max !== out.max || inst.gma !== out.gma)) out.note = 'Podfile.lock đang có ' + iosSet(inst) + ' → chạy pod install';
    return out;
}

// ── thông tin app theo engine ────────────────────────────────────────────────
// App Name: Facebook đã gỡ (2026-10-08) nên mất dự phòng facebook.appName — build Cocos Android/iOS thường ra `null`
// (Info.plist Cocos chỉ có ${PRODUCT_NAME}). Nguồn thay (port hotfix cocos2x 1.0.24): nhãn <application android:label>
// của module app (chuỗi thẳng hoặc @string/<tên> tra res/values/strings.xml) · Info.plist CFBundleDisplayName (build iOS)
// · opts.appName (Cocos 3.x: "Game Name" ở Build panel) · name trong pubspec.yaml · Cocos 2.x: title ở settings/builder.json.
var ANDROID_APPS = [   // { thư mục chứa AndroidManifest.xml, các thư mục res tra @string (ưu tiên trước) }
    { manifest: ['android', 'app', 'src', 'main'], res: [['android', 'app', 'src', 'main', 'res']] },                  // Flutter
    { manifest: ['native', 'engine', 'android', 'app'],                                                                 // Cocos 3.x
        res: [['build', 'android', 'proj', 'res'], ['native', 'engine', 'android', 'res'], ['native', 'engine', 'android', 'app', 'res']] },
    { manifest: ['build', 'jsb-link', 'frameworks', 'runtime-src', 'proj.android-studio', 'app'],                      // Cocos 2.x
        res: [['build', 'jsb-link', 'frameworks', 'runtime-src', 'proj.android-studio', 'app', 'res']] },
    { manifest: ['build', 'jsb-default', 'frameworks', 'runtime-src', 'proj.android-studio', 'app'],
        res: [['build', 'jsb-default', 'frameworks', 'runtime-src', 'proj.android-studio', 'app', 'res']] }
];
function xmlText(s) {
    return s.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'")
        .replace(/&amp;/g, '&').replace(/\\(['"@?])/g, '$1').trim().replace(/^"(.*)"$/, '$1');
}
function androidLabel(project) {
    function at(parts) { return path.join.apply(path, [project].concat(parts)); }
    for (var i = 0; i < ANDROID_APPS.length; i++) {
        var app = /<application\b[^>]*>/.exec(readText(path.join(at(ANDROID_APPS[i].manifest), 'AndroidManifest.xml')));
        var lb = app && /\bandroid:label\s*=\s*"([^"]*)"/.exec(app[0]);
        if (!lb || !lb[1]) continue;
        var ref = /^@string\/([A-Za-z0-9_.]+)$/.exec(lb[1]);
        if (!ref) return /^[@$]/.test(lb[1]) ? '' : xmlText(lb[1]);   // @mipmap…, ${placeholder} → không đoán
        var reStr = new RegExp('<string\\s+name="' + ref[1].replace(/\./g, '\\.') + '"[^>]*>([\\s\\S]*?)</string>');
        for (var j = 0; j < ANDROID_APPS[i].res.length; j++) {
            var sm = reStr.exec(readText(path.join(at(ANDROID_APPS[i].res[j]), 'values', 'strings.xml')));
            if (sm && sm[1].trim()) return xmlText(sm[1]);
        }
        return '';
    }
    return '';
}
// Dự phòng cuối cho Cocos 2.x: "Title" ở Build panel (settings/builder.json) — tên Cocos đặt cho app khi Build.
function cocos2xTitle(project) {
    var b = readJson(path.join(project, 'settings', 'builder.json'));
    return b && typeof b.title === 'string' ? b.title.trim() : '';
}

function appInfo(ctx) {
    var out = { packageName: '', appName: '', appVersion: '' };
    var isVar = function (s) { return /\$[({]/.test(s); };   // $(X) hoặc ${X}

    var gradle = readText(firstExisting([
        path.join(ctx.project, 'android', 'app', 'build.gradle.kts'),
        path.join(ctx.project, 'android', 'app', 'build.gradle'),
        path.join(ctx.project, 'native', 'engine', 'android', 'app', 'build.gradle'),
        path.join(ctx.project, 'build', 'android', 'proj', 'app', 'build.gradle'),
        path.join(ctx.project, 'build', 'jsb-link', 'frameworks', 'runtime-src', 'proj.android-studio', 'app', 'build.gradle'),
        path.join(ctx.project, 'build', 'jsb-default', 'frameworks', 'runtime-src', 'proj.android-studio', 'app', 'build.gradle')
    ]));
    if (gradle) {
        var m = /applicationId\s*=?\s*["']([^"']+)["']/.exec(gradle);
        if (m) out.packageName = m[1];
        var v = /versionName\s*=?\s*["']([^"']+)["']/.exec(gradle);
        if (v) out.appVersion = v[1];
    }

    var plist = readText(firstExisting([
        ctx.plistPath,
        path.join(ctx.project, 'ios', 'Runner', 'Info.plist'),
        path.join(ctx.project, 'build', 'ios', 'proj', 'Info.plist')
    ]));
    var pv = null;
    if (plist) {
        pv = /<key>CFBundleShortVersionString<\/key>\s*<string>([^<]*)<\/string>/.exec(plist);
        if (pv && !out.appVersion) out.appVersion = pv[1];
        var pn = /<key>CFBundleDisplayName<\/key>\s*<string>([^<]*)<\/string>/.exec(plist);
        if (pn) out.appName = pn[1];
    }

    // Build iOS: bundle id / version thật nằm ở xcodeproj — Info.plist thường chỉ ghi
    // $(PRODUCT_BUNDLE_IDENTIFIER) / $(MARKETING_VERSION).
    if (ctx.platform === 'ios') {
        var iosVer = pv && !isVar(pv[1]) ? pv[1] : '';
        var pbx = readText(ctx.pbxprojPath);
        var bid = /PRODUCT_BUNDLE_IDENTIFIER = "?([^";\n]+)"?;/.exec(pbx);
        var mver = /MARKETING_VERSION = "?([^";\n]+)"?;/.exec(pbx);
        if (bid && !isVar(bid[1])) out.packageName = bid[1];
        if (!iosVer && mver) iosVer = mver[1];
        if (iosVer) out.appVersion = iosVer;
    } else {
        // Build Android: nhãn Android đúng hơn tên hiển thị iOS (bản trước lấy CFBundleDisplayName của Info.plist iOS
        // nếu có — Cocos 3.x ra "${PRODUCT_NAME}", Flutter ra tên iOS).
        out.appName = androidLabel(ctx.project);
    }
    if (isVar(out.appName)) out.appName = '';
    if (!out.appName && ctx.appNameHint && !isVar(ctx.appNameHint)) out.appName = String(ctx.appNameHint).trim();

    var pubspec = readText(path.join(ctx.project, 'pubspec.yaml'));
    var pubName = '';
    if (pubspec) {
        var pm = /^version:\s*(.+)$/m.exec(pubspec);
        if (pm) out.appVersion = pm[1].trim();
        var nm = /^name:\s*(.+)$/m.exec(pubspec);
        if (nm) pubName = nm[1].trim();
    }
    // Dự phòng: title Build panel Cocos 2.x → (build iOS) nhãn Android của cùng game → name pubspec (tên package Dart).
    if (!out.appName) out.appName = cocos2xTitle(ctx.project);
    if (!out.appName && ctx.platform === 'ios') out.appName = androidLabel(ctx.project);
    if (!out.appName) out.appName = pubName;
    return out;
}

// ── config: main v2 / v1 + ads v2 ────────────────────────────────────────────
/** v2 = configVersion 2 (4.1.0) · v1 = schema 3.2.6 (nhánh android/ios) · bad = có file mà không ra schema nào. */
function mainSchema(main) {
    if (!main) return 'none';
    if (main.configVersion === CONFIG_VERSION) return 'v2';
    if (isObj(main.android) || isObj(main.ios)) return 'v1';
    return 'bad';
}

/** Field main theo nền — v2 là field chung, v1 lấy nhánh của nền đó (map delta 3 §7.2). */
function mainView(main, schema, plat) {
    var o = { packageName: '', gameCode: '', appKey: '', baseApi: '', afDevKey: '', afAppId: '', testDevices: [] };
    if (schema === 'v2') {
        var app = main.app || {}, af = main.appsflyer || {};
        o.packageName = (app.packageName || {})[plat] || '';
        o.gameCode = app.gameCode; o.appKey = app.appKey; o.baseApi = app.baseApiDomain;
        o.afDevKey = af.devKey; o.afAppId = af.iosAppId;
        o.testDevices = arr(main.testDevices);
    } else if (schema === 'v1') {
        var p = main[plat] || {}, afc = p.appsflyer_configs || {};
        o.packageName = p.package_name; o.gameCode = p.game_code; o.appKey = p.app_key; o.baseApi = p.base_api_domain;
        o.afDevKey = afc.DevKey; o.afAppId = ((main.ios || {}).appsflyer_configs || {}).AppId;
        o.testDevices = arr(main.listDevice);
    }
    return o;
}

/**
 * Nguồn ads mà runtime sẽ dùng (QD2): có fg_ads_config.json thì dùng nó (configVersion ≠ 2 thì
 * validator CHẶN ads — Blocking); không có mà main là v1 thì runtime dựng từ phần ads của main v1.
 */
function adsKind(ads, adsExists, schema) {
    if (ads && ads.configVersion === CONFIG_VERSION) return 'v2';
    if (ads) return 'bad';
    if (adsExists) return 'parse';
    return schema === 'v1' ? 'v1' : 'none';
}

/** AdMob app id tooling ghi vào manifest/plist: ads.admobAppId trước, trống thì v1 main (QD2). */
function admobAppIdFor(ctx, plat) {
    var a = ctx.ads && ctx.ads.admobAppId && ctx.ads.admobAppId[plat];
    if (!blank(a)) return a;
    if (ctx.schema === 'v1') {
        var mac = ((ctx.main || {})[plat] || {}).main_ads_config || {};
        return mac.google_admob_app_id || '';
    }
    return '';
}

/** Bản sao ads đã thay id AdMob bằng test id — mirror FGTestAdUnits.Apply (U:Config/FGTestAdUnits.cs:79-128). */
function applyTestUnits(ads) {
    var c = JSON.parse(JSON.stringify(ads));
    var ad = c.admob;
    if (!isObj(ad)) return c;
    function setUnit(u, a, i) {
        if (!isObj(u)) return;
        if (!blank(u.android)) u.android = a;
        if (!blank(u.ios)) u.ios = i;
    }
    function setEntries(list, a, i) { arr(list).forEach(function (e) { setUnit(e, a, i); }); }
    function setNative(list) { arr(list).forEach(function (e) { if (isObj(e) && !blank(e.id)) e.id = TEST_UNITS.android.native; }); }
    setUnit(ad.rewarded, TEST_UNITS.android.rewarded, TEST_UNITS.ios.rewarded);
    setUnit(ad.banner, TEST_UNITS.android.banner, TEST_UNITS.ios.banner);
    setUnit(ad.mrec, TEST_UNITS.android.banner, TEST_UNITS.ios.banner);
    setEntries(ad.interstitial, TEST_UNITS.android.interstitial, TEST_UNITS.ios.interstitial);
    setEntries(ad.appOpen, TEST_UNITS.android.appOpen, TEST_UNITS.ios.appOpen);
    if (isObj(ad.native)) { setNative(ad.native.fullscreen); setNative(ad.native.inline); }
    return c;
}

// ── cờ build QD12 ────────────────────────────────────────────────────────────
function manifestFlag(xml, name) {
    var re = /<meta-data\b[^>]*>/g, m;
    while ((m = re.exec(xml)) !== null) {
        if (m[0].indexOf('"' + META_PREFIX + name + '"') !== -1) return /android:value\s*=\s*"true"/.test(m[0]);
    }
    return false;
}
function plistFlag(xml, name) { return new RegExp('<key>' + name + '</key>\\s*<true\\s*/>').test(xml); }

function readFlags(ctx, opts, engine) {
    var out = { testAds: tri(opts.testAds), noLog: tri(opts.disableSdkDebugger), source: 'tham số build' };
    if (out.testAds !== undefined && out.noLog !== undefined) return out;
    var file, xml, isIos = ctx.platform === 'ios';
    if (isIos) file = firstExisting([ctx.plistPath].concat(engine.plist(ctx.project)));
    else file = firstExisting([opts.manifest].concat(engine.manifest(ctx.project)));
    xml = readText(file);
    if (out.testAds === undefined) out.testAds = xml ? (isIos ? plistFlag(xml, FLAG_TEST_ADS) : manifestFlag(xml, FLAG_TEST_ADS)) : false;
    if (out.noLog === undefined) out.noLog = xml ? (isIos ? plistFlag(xml, FLAG_NO_LOG) : manifestFlag(xml, FLAG_NO_LOG)) : false;
    out.source = xml ? (isIos ? 'Info.plist' : 'AndroidManifest.xml') + ' (' + file + ')'
        : 'KHÔNG tìm thấy ' + (isIos ? 'Info.plist' : 'AndroidManifest.xml') + ' → coi như tắt';
    return out;
}

// ── AAR native (fgnative, QD9) ───────────────────────────────────────────────
/** Native Advance đã cài trong project: { installed, version, aarVersion, aarSha256, dir }. */
function nativeAdvanceOf(root, dirOverride) {
    var dir = dirOverride || path.join.apply(path, [root].concat(NATIVE_ADVANCE_DIR));
    var j = null;
    try { j = JSON.parse(readText(path.join(dir, 'native-advance.json')).replace(/^\uFEFF/, '')); } catch (e) { /* thiếu / hỏng */ }
    if (!isObj(j)) j = {};
    var str = function (v) { return typeof v === 'string' ? v.trim() : ''; };
    return {
        dir: dir, installed: exists(path.join(dir, NATIVE_AAR)),
        version: str(j.version), aarVersion: str(j.aarVersion), aarSha256: str(j.aarSha256).toUpperCase()
    };
}
/** Adapter MAX game chọn: { file, exists, list (mục danh mục, thứ tự danh mục), unknown (id lạ), problem }. */
function maxAdapterSelection(root, fileOverride) {
    var file = fileOverride || path.join.apply(path, [root].concat(NATIVE_ADVANCE_DIR.slice(0, 1), [MAX_ADAPTERS_FILE]));
    var o = { file: file, exists: exists(file), list: [], unknown: [], problem: '' };
    if (!o.exists) return o;
    var j = null;
    try { j = JSON.parse(readText(file).replace(/^\uFEFF/, '')); } catch (e) { o.problem = 'JSON lỗi'; return o; }
    var ids = isObj(j) && Array.isArray(j.adapters) ? j.adapters : null;
    if (!ids) { o.problem = 'không có mảng "adapters"'; return o; }
    var want = ids.map(function (x) { return String(x == null ? '' : x).trim().toLowerCase(); }).filter(function (x) { return x; });
    o.list = MAX_ADAPTER_CATALOG.filter(function (a) { return want.indexOf(a.id) !== -1; });
    want.forEach(function (x) {
        if (!MAX_ADAPTER_CATALOG.some(function (a) { return a.id === x; }) && o.unknown.indexOf(x) === -1) o.unknown.push(x);
    });
    return o;
}
/** Bản Android của dep g:a:v ("[25.0.0.0]" → "25.0.0.0"). */
function specVersion(spec) { return (String(spec).split(':')[2] || '').replace(/[\[\]]/g, ''); }

/** Dòng BUILD INFO "Native Advance": <version> | chưa cài (+ nhắc cài khi providers.android có native). */
function nativeAdvanceLine(na, wantNative) {
    if (!na.installed) {
        return 'chưa cài' + (wantNative ? ' (providers.android có native: mở FGSDK Setup, mục Native Advance, bấm Cài)' : '');
    }
    return (na.version || '(không rõ version, thiếu native-advance.json)') + (na.aarVersion ? ' (AAR ' + na.aarVersion + ')' : '');
}
function fgnativeInfo(file, na) {
    if (!exists(file)) return 'KHÔNG có fgnative-lib-release.aar → native ads KHÔNG chạy';
    try {
        var h = crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex').toUpperCase();
        var ver = FGNATIVE_KNOWN[h];
        if (ver) return 'fgnative ' + ver + ' (sha256 khớp)';
        if (na && na.aarSha256 && na.aarSha256 === h) return 'fgnative ' + (na.aarVersion || '?') + ' (sha256 khớp native-advance.json)';
        return 'fgnative (sha256 LẠ ' + h.slice(0, 12) + '… — không khớp bản đã khoá / bản đã cài)';
    } catch (e) { return 'fgnative (không đọc được: ' + e.message + ')'; }
}

// ── khối ad unit (Unity 4.1.0) ───────────────────────────────────────────────
function enabled(fmt) { return isObj(fmt) && fmt.enabled === true ? 'ENABLED' : 'DISABLED'; }
function joinList(values) { values = arr(values); return values.length ? values.join(',') : '(rỗng)'; }
function show(v) { return blank(v) ? '(rỗng)' : v; }
function unitId(u, plat) { var id = isObj(u) ? u[plat] : ''; return empty(id) ? 'null' : id; }

// AppendMaxUnits (U:Public/Editor/BuildInfo.cs:950-974) + tầng giá (thêm so với Unity).
function maxUnitsV2(info, label, ads, plat) {
    info.push(label);
    if (!ads) { info.push('  (không có fg_ads_config.json)'); return; }
    // JsonUtility: thiếu khối `max` = object mặc định (unit null) — vẫn in đủ 5 dòng như Unity.
    var f = ads.formats || {}, mx = isObj(ads.max) ? ads.max : {};
    [['Interstitial', mx.interstitial, f.interstitial], ['Rewarded', mx.rewarded, f.rewarded],
        ['Banner', mx.banner, f.banner], ['AppOpen', mx.appOpen, f.appOpen], ['MRec', mx.mrec, f.mrec]]
        .forEach(function (r) { info.push('  ' + pad(r[0], 17) + ': ' + unitId(r[1], plat) + ' [' + enabled(r[2]) + ']'); });
    // Đã khai tầng thì MAX bỏ qua unit phẳng (U:Ads/Providers/Max) — in ra để người soát thấy id thật chạy.
    [['Inter floors', mx.interstitialFloors], ['Rewarded floors', mx.rewardedFloors]].forEach(function (r) {
        var floors = arr(r[1]).filter(isObj);
        if (!floors.length) return;
        // MaxFloorsOf bỏ tầng thiếu id ở nền hiện tại; không còn tầng nào thì MAX dùng unit phẳng.
        var withId = floors.filter(function (fl) { return !blank(fl[plat]); });
        if (!withId.length) {
            info.push('  ' + pad(r[0], 17) + ': ' + floors.length + ' tầng khai nhưng không tầng nào có id ở nền này → dùng unit phẳng');
            return;
        }
        info.push('  ' + pad(r[0], 17) + ': ' + withId.length + ' tầng (thứ tự load cao → thấp; unit phẳng bị bỏ qua)');
        withId.forEach(function (fl) {
            var id = blank(fl[plat]) ? 'null' : String(fl[plat]).trim();
            info.push('      ' + pad(blank(fl.floor) ? 'all' : String(fl.floor).trim(), 24) + ' ' + id);
        });
    });
}

// AppendAdmobUnits / AppendAdmobGroups (U:BuildInfo.cs:832-895).
function admobUnitsV2(info, label, ads, plat) {
    var admob = isObj(ads.admob) ? ads.admob : {};
    var f = ads.formats || {};
    info.push(label);
    groups('Interstitial', admob.interstitial, f.interstitial);
    groups('AppOpen', admob.appOpen, f.appOpen);
    simple('Rewarded', admob.rewarded, f.rewarded);
    simple('Banner', admob.banner, f.banner);
    simple('MRec', admob.mrec, f.mrec);

    function simple(name, unit, behavior) {
        var id = isObj(unit) ? unit[plat] : '';
        info.push('  ' + pad(name, 17) + ': ' + (empty(id) ? 'null' : id) + ' [' + enabled(behavior) + ']');
    }
    function groups(name, entries, behavior) {
        entries = arr(entries);
        if (!entries.length) { info.push('  ' + pad(name, 17) + ': (không có group nào) [' + enabled(behavior) + ']'); return; }
        info.push('  ' + pad(name, 17) + ': ' + entries.length + ' group [' + enabled(behavior) + ']');
        entries.forEach(function (e) {
            if (!isObj(e)) return;
            var id = empty(e[plat]) ? 'null' : e[plat];
            // JsonUtility: thiếu key = initializer C# → autoLoad/autoReloadAfterClose mặc định true.
            var on = e.enabled === true, autoLoad = e.autoLoad !== false, autoReload = e.autoReloadAfterClose !== false;
            var note = !on ? ' (tắt)' : '';
            if (on) {
                if (autoLoad) note += ' (nạp sẵn)';
                if (!autoReload) note += ' (không tự nạp lại)';
            }
            info.push('      ' + pad(show(e.group), 24) + ' ' + id + note);
        });
    }
}

// AppendNative (U:BuildInfo.cs:898-925).
function nativeV2(info, ads) {
    var admob = isObj(ads.admob) ? ads.admob : {};
    var native = isObj(admob.native) ? admob.native : {};
    info.push('[Native — Android only]  [' + enabled((ads.formats || {}).native) + ']');
    [['fullscreen', native.fullscreen], ['inline', native.inline]].forEach(function (r) {
        var list = arr(r[1]);
        if (!list.length) { info.push('  ' + pad(r[0], 17) + ': (không có entry nào)'); return; }
        info.push('  ' + pad(r[0], 17) + ': ' + list.length + ' entry');
        list.forEach(function (e) {
            if (!isObj(e)) return;
            info.push('      ' + pad(show(e.group), 24) + ' ' + (empty(e.id) ? 'null' : e.id) + (e.enabled === true ? '' : ' (tắt)'));
            info.push('      ' + pad('', 24) + ' layout: ' + show(e.layout));
        });
    });
}

// AppendTestAdsBanner (U:BuildInfo.cs:813-823) — VERBATIM.
function testAdsBanner(info, on) {
    if (!on) return;
    info.push('  ***********************************************************');
    info.push('  *  FG_TEST_ADS = ON                                       *');
    info.push('  *  Ad unit AdMob bên dưới là TEST ID của Google, KHÔNG     *');
    info.push('  *  phải id trong fg_ads_config.json.                       *');
    info.push('  *  App id và MAX giữ nguyên. TẮT trước khi phát hành.      *');
    info.push('  ***********************************************************');
}

// ── khối ad unit config v1 (3.2.6) — giữ cách in cũ, KHÔNG tự map sang v2 ──────
var V1_FORMATS = ['Interstitial', 'Rewarded', 'Banner', 'AppOpen', 'MRec'];
var V1_TEST_KEY = { Interstitial: 'interstitial', Rewarded: 'rewarded', Banner: 'banner', AppOpen: 'appOpen', MRec: 'banner' };
function maxUnitsV1(info, label, plat) {
    info.push(label);
    var ads = plat && plat.main_ads_config;
    if (!ads || !ads.primaryAdUnitConfig) { info.push('  (không có main_ads_config)'); return; }
    V1_FORMATS.forEach(function (f) {
        var u = ads.primaryAdUnitConfig[f] || {};
        info.push('  ' + pad(f, 17) + ': ' + (u.AdUnitID || 'null') + ' [' + (u.EnableAds ? 'ENABLED' : 'DISABLED') +
            (u.IsAutoLoad ? ', autoload' : '') + ']');
    });
}
function admobUnitsV1(info, label, plat, platName, testAds) {
    info.push(label);
    var ads = plat && plat.main_ads_config;
    if (!ads || !ads.backfillConfig) { info.push('  (không có backfillConfig)'); return; }
    V1_FORMATS.forEach(function (f) {
        var u = ads.backfillConfig[f] || {};
        var id = u.AdUnitID || 'null';
        if (testAds && u.AdUnitID && String(u.AdUnitID).trim()) id = TEST_UNITS[platName][V1_TEST_KEY[f]];
        info.push('  ' + pad(f, 17) + ': ' + id + ' [' + (u.Enable ? 'ENABLED' : 'DISABLED') +
            (u.IsAutoLoad ? ', autoload' : '') + ']');
    });
}

// ── ANDROID vs iOS (thêm so với Unity) ───────────────────────────────────────
function diffV1(diffs, and, ios) {
    function cmp(name, a, b) { if ((a || '') !== (b || '')) diffs.push(name); }
    var aa = (and && and.main_ads_config) || {}, ia = (ios && ios.main_ads_config) || {};
    cmp('max_sdk_key', aa.max_sdk_key, ia.max_sdk_key);
    cmp('MediationType', and && and.MediationType, ios && ios.MediationType);
    cmp('primaryProvider', aa.primaryProvider, ia.primaryProvider);
    cmp('app_key', and && and.app_key, ios && ios.app_key);
    cmp('game_code', and && and.game_code, ios && ios.game_code);
    cmp('appsflyer DevKey', (and && and.appsflyer_configs || {}).DevKey, (ios && ios.appsflyer_configs || {}).DevKey);
    V1_FORMATS.forEach(function (f) {
        var u1 = (aa.primaryAdUnitConfig || {})[f] || {}, u2 = (ia.primaryAdUnitConfig || {})[f] || {};
        if (!!u1.EnableAds !== !!u2.EnableAds) diffs.push('MAX ' + f + '.EnableAds');
        var b1 = (aa.backfillConfig || {})[f] || {}, b2 = (ia.backfillConfig || {})[f] || {};
        if (!!b1.Enable !== !!b2.Enable) diffs.push('AdMob ' + f + '.Enable');
    });
}
// v2: field chung 2 nền nằm 1 chỗ nên chỉ còn lệch ở field TÁCH theo nền — một nền có id, nền kia trống.
function diffV2(diffs, main, ads) {
    function oneSided(name, a, b) { if (blank(a) !== blank(b)) diffs.push(name); }
    var pn = ((main && main.app) || {}).packageName || {};
    if (!blank(pn.android) && !blank(pn.ios) && pn.android !== pn.ios) diffs.push('app.packageName');
    else oneSided('app.packageName', pn.android, pn.ios);
    if (!ads) return;
    var pv = ads.providers || {};
    if (joinList(pv.android) !== joinList(pv.ios)) diffs.push('providers');
    oneSided('admobAppId', (ads.admobAppId || {}).android, (ads.admobAppId || {}).ios);
    var mx = ads.max || {};
    ['interstitial', 'rewarded', 'banner', 'appOpen', 'mrec'].forEach(function (k) {
        oneSided('max.' + k, (mx[k] || {}).android, (mx[k] || {}).ios);
    });
    ['interstitialFloors', 'rewardedFloors'].forEach(function (k) {
        var a = arr(mx[k]).filter(function (f) { return isObj(f) && !blank(f.android); }).length;
        var i = arr(mx[k]).filter(function (f) { return isObj(f) && !blank(f.ios); }).length;
        if (a !== i) diffs.push('max.' + k + ' (' + a + ' vs ' + i + ' tầng có id)');
    });
    var ad = ads.admob || {};
    ['rewarded', 'banner', 'mrec'].forEach(function (k) { oneSided('admob.' + k, (ad[k] || {}).android, (ad[k] || {}).ios); });
    ['interstitial', 'appOpen'].forEach(function (k) {
        arr(ad[k]).forEach(function (e) { if (isObj(e)) oneSided('admob.' + k + '[' + show(e.group) + ']', e.android, e.ios); });
    });
}

// ── render ───────────────────────────────────────────────────────────────────
function render(ctx) {
    var main = ctx.main, schema = ctx.schema, kind = ctx.adsKind;
    var plat = ctx.platform === 'ios' ? 'ios' : 'android';
    var cur = mainView(main, schema, plat);
    var mvA = mainView(main, schema, 'android'), mvI = mainView(main, schema, 'ios');
    var A = ctx.androidDeps || {};
    var P = ctx.iosPods || {};
    var flags = ctx.flags || { testAds: false, noLog: false, source: '' };
    // FGTestAdUnits ghi đè id ngay lúc dựng runtime config nên Unity in id test (U:BuildInfo.cs:808-812).
    var ads = ctx.ads && flags.testAds ? applyTestUnits(ctx.ads) : ctx.ads;
    var v1A = schema === 'v1' ? main.android || null : null, v1I = schema === 'v1' ? main.ios || null : null;
    var info = [];

    info.push(rule('═'));
    info.push('BUILD INFO — ' + stamp(new Date()));
    info.push(rule('═'));
    info.push('');

    // ─── Basic Info ─────────────────────────────────────────────
    info.push('BASIC BUILD INFO');
    info.push(rule());
    info.push(row('Engine', ctx.engineLabel));
    info.push(row('Platform', plat === 'ios' ? 'iOS' : 'Android'));
    // `packageName` trong config là cái Funtap đăng ký (tracking/backend dựa vào), còn applicationId/
    // bundle id là cái APK/IPA mang đi — lệch là lỗi thật.
    var pkgBuild = ctx.app.packageName;
    var pkgConfig = cur.packageName;
    info.push(row('Package Name', pkgBuild || '(không đọc được từ build file)'));
    info.push(row('Package (config)', empty(pkgConfig) ? null : pkgConfig + (pkgBuild && pkgBuild !== pkgConfig
        ? '   ← LỆCH với package name của app' : '')));
    info.push(row('App Name', ctx.app.appName));
    info.push(row('App Version', ctx.app.appVersion));
    info.push(row('Build Type', plat === 'ios' ? 'iOS' : 'APK/AAB'));
    info.push(row('Build Date/Time', stamp(new Date())));
    if (ctx.buildOutput) info.push(row('Build Output', ctx.buildOutput));
    info.push(row('Config', !ctx.configPath ? '(KHÔNG tìm thấy fg_main_config.json)'
        : ctx.configPath + '  [' + ({
            v2: 'v2', bad: 'configVersion = ' + main.configVersion + ', cần 2 — runtime báo Blocking',
            v1: 'v1 (3.2.6) — SDK vẫn đọc (QD2); bật v4 trên web tool rồi Fetch lại'
        }[schema]) + ']'));
    info.push(row('Ads Config', ctx.adsPath ? ctx.adsPath + (kind === 'parse' ? '  [JSON LỖI → runtime không có ads]' : '')
        : (kind === 'v1' ? '(không có — runtime dựng ads từ main v1, QD2)' : '(không có fg_ads_config.json → KHÔNG có ads)')));
    info.push(row('Game Code', cur.gameCode));
    info.push(row('App Key', cur.appKey));
    info.push(row('Base API', cur.baseApi));
    info.push('');

    // ─── Mạng quảng cáo đóng gói (thêm so với Unity, Phase 21) ──
    // Unity luôn biết qua define; port chọn thư viện theo providers lúc build ⇒ ghi rõ bản này mang mạng nào và vì sao.
    var nets = ctx.adNets || {};
    var NA = nets.android || unknownBundle(''), NI = nets.ios || unknownBundle('');
    info.push(rule());
    info.push('MẠNG QUẢNG CÁO ĐÓNG GÓI');
    [['Android', NA, 'android'], ['iOS', NI, 'ios']].forEach(function (r) {
        var b = r[1];
        info.push(row(r[0], (b.known ? netLabel(b, r[2]) + ' — ' + b.reason : 'chưa rõ — ' + b.reason) + (b.note ? '; ' + b.note : '')));
    });
    // Adapter MAX (Phase 25): chỉ vào app khi nền đó kèm MAX.
    var MS = ctx.maxAdapters || { list: [], unknown: [], exists: false, problem: '' };
    var adList = MS.list.map(function (a) { return a.id; }).join(', ');
    info.push(row('Adapter MAX', MS.problem ? 'không đọc được ' + NATIVE_ADVANCE_DIR[0] + '/' + MAX_ADAPTERS_FILE + ' (' + MS.problem + ') → không adapter nào'
        : MS.list.length ? adList + ' (' + NATIVE_ADVANCE_DIR[0] + '/' + MAX_ADAPTERS_FILE + ')' + (MS.unknown.length ? '; bỏ id lạ: ' + MS.unknown.join(', ') : '')
        : 'không chọn (chỉ AppLovin Exchange)' + (MS.unknown.length ? '; bỏ id lạ: ' + MS.unknown.join(', ') : '')));
    var adAnd = MS.list.length && NA.max, adIos = MS.list.length && NI.max;
    if (MS.list.length) {
        info.push(row('Adapter Android', adAnd ? MS.list.map(function (a) { return a.id + ' ' + specVersion(a.android); }).join(', ')
            : 'không kèm (bản build Android không kèm MAX)'));
        info.push(row('Adapter iOS', adIos ? MS.list.map(function (a) { return a.id + ' ' + a.iosVersion; }).join(', ')
            : 'không kèm (bản build iOS không kèm MAX)'));
    }
    info.push('');
    // Adapter google / googleadmanager kéo GMA theo dù providers không có admob / native.
    var adGma = MS.list.some(function (a) { return a.gma; });
    // Mạng không kèm thì dòng version không được báo bản ghim như thể có trong app.
    var off = 'không kèm';
    var andGma = NA.known && !NA.gma ? (adAnd && adGma ? (dep(A, 'com.google.android.gms:play-services-ads') || 'unknown') + ' (qua adapter MAX google)' : off)
        : dep(A, 'com.google.android.gms:play-services-ads') || 'unknown';
    var iosGma = NI.known && !NI.gma ? (adIos && adGma ? (pod(P, 'Google-Mobile-Ads-SDK') || 'chưa pod install') + ' (qua adapter MAX google)' : off)
        : pod(P, 'Google-Mobile-Ads-SDK') || 'chưa pod install';
    var andMax = NA.known && !NA.max ? off : dep(A, 'com.applovin:applovin-sdk') || 'unknown';
    var iosMax = NI.known && !NI.max ? off : pod(P, 'AppLovinSDK') || 'chưa pod install';

    // ─── Google Mobile Ads ──────────────────────────────────────
    info.push(rule());
    info.push('GOOGLE MOBILE ADS');
    info.push(row('Version', 'Android: ' + andGma + ', iOS: ' + iosGma));
    info.push(pad('Android App ID', 18) + ': ' + admobAppIdFor(ctx, 'android'));
    info.push(pad('iOS App ID', 18) + ': ' + admobAppIdFor(ctx, 'ios'));
    info.push('Adapter Version   : ');
    adapters(A, P, 'com.google.ads.mediation:', 'GoogleMobileAdsMediation',
        '(không có) — package không khai adapter mediation của AdMob. ' +
        'AdMob chỉ fill được bằng kho của chính Google, không có Meta/Pangle/Mintegral…')
        .forEach(function (l) { info.push('- ' + l); });
    info.push('');

    // ─── AppLovin MAX ───────────────────────────────────────────
    info.push(rule());
    info.push('APPLOVIN MAX');
    info.push(row('SDK Version', 'Android ' + andMax + ', Ios ' + iosMax));
    if (kind === 'v1') {
        info.push(row('SDK Key [Android]', v1A && v1A.main_ads_config && v1A.main_ads_config.max_sdk_key));
        info.push(row('SDK Key [iOS]', v1I && v1I.main_ads_config && v1I.main_ads_config.max_sdk_key));
    } else {
        info.push(pad('SDK Key', 18) + ': ' + ((ads && ads.maxSdkKey) || ''));
    }
    // Unity in AdMob app id mà AppLovinSettings giữ; port: chính id tooling ghi vào manifest/plist.
    info.push(pad('Google Ads Android', 18) + ': ' + admobAppIdFor(ctx, 'android'));
    info.push(pad('Google Ads iOS', 18) + ': ' + admobAppIdFor(ctx, 'ios'));
    if (kind === 'v1') {
        maxUnitsV1(info, '[Android]', v1A);
        maxUnitsV1(info, '[iOS]', v1I);
    } else {
        maxUnitsV2(info, '[Android]', ads, 'android');
        maxUnitsV2(info, '[iOS]', ads, 'ios');
    }
    info.push('Adapter Version   : ');
    // Adapter đã chọn mà nền kèm MAX: Android theo bản ghim (deps file của package không liệt kê), iOS theo Podfile.lock (chưa
    // pod install thì bản ghim). Nền không kèm MAX thì adapter không có trong app — không liệt kê.
    var A2 = {}, P2 = {};
    Object.keys(A).forEach(function (k) { A2[k] = A[k]; });
    Object.keys(P).forEach(function (k) { P2[k] = P[k]; });
    MS.list.forEach(function (a) {
        var ga = a.android.split(':').slice(0, 2).join(':');
        if (adAnd && !A2[ga]) A2[ga] = specVersion(a.android);
        if (adIos && !P2[a.iosPod]) P2[a.iosPod] = a.iosVersion + ', chưa pod install';
        if (!adIos) delete P2[a.iosPod];
    });
    adapters(A2, P2, 'com.applovin.mediation:', 'AppLovinMediation',
        '(không có) — package không khai adapter mediation MAX nào (chỉ AppLovin Exchange).')
        .forEach(function (l) { info.push('- ' + l); });
    info.push('');

    // ─── Providers + ad unit AdMob (AppendAdsProviderInfo, U:BuildInfo.cs:775-805) ──
    info.push(rule());
    info.push('ADS PROVIDERS');
    if (kind === 'v2' || kind === 'bad') {
        if (kind === 'bad') info.push('  (fg_ads_config.json configVersion = ' + ctx.ads.configVersion + ', cần 2 → runtime CHẶN ads — Blocking)');
        info.push('  [Android] : ' + joinList((ads.providers || {}).android));
        info.push('  [iOS]     : ' + joinList((ads.providers || {}).ios));
        if (arr(ads.maxOnlyCountries).length) info.push('  max-only  : ' + joinList(ads.maxOnlyCountries));
        if (ads.enabled === false) info.push('  enabled   : false  ← công tắc tổng TẮT, không init ads');
        info.push('');
        info.push(rule());
        info.push('ADMOB AD UNITS');
        testAdsBanner(info, flags.testAds);
        admobUnitsV2(info, '[Android]', ads, 'android');
        admobUnitsV2(info, '[iOS]', ads, 'ios');
        nativeV2(info, ads);
    } else if (kind === 'v1') {
        info.push('  (config v1 — không có fg_ads_config.json; runtime dựng ads từ main v1 theo QD2)');
        info.push('  [Android] : MediationType=' + (v1A ? v1A.MediationType : 'null') + ', primaryProvider=' +
            (v1A && v1A.main_ads_config ? v1A.main_ads_config.primaryProvider : 'null'));
        info.push('  [iOS]     : MediationType=' + (v1I ? v1I.MediationType : 'null') + ', primaryProvider=' +
            (v1I && v1I.main_ads_config ? v1I.main_ads_config.primaryProvider : 'null'));
        if (arr(main.maxOnlyCountries).length) info.push('  max-only  : ' + joinList(main.maxOnlyCountries));
        info.push('');
        info.push(rule());
        info.push('ADMOB AD UNITS (backfill v1)');
        testAdsBanner(info, flags.testAds);
        admobUnitsV1(info, '[Android]', v1A, 'android', flags.testAds);
        admobUnitsV1(info, '[iOS]', v1I, 'ios', flags.testAds);
    } else {
        info.push(kind === 'parse' ? '  (fg_ads_config.json PARSE LỖI)' : '  (không có fg_ads_config.json)');
    }
    info.push('');

    // ─── Firebase ───────────────────────────────────────────────
    info.push(rule());
    info.push('FIREBASE MODULES');
    [['Analytics', 'firebase-analytics', 'FirebaseAnalytics'], ['Messaging', 'firebase-messaging', ''],
        ['RemoteConfig', 'firebase-config', 'FirebaseRemoteConfig']].forEach(function (m) {
        info.push('- Firebase ' + m[0] + ' - Android: ' + (dep(A, 'com.google.firebase:' + m[1]) || 'unknown') +
            ', iOS: ' + (m[2] ? (pod(P, m[2]) || 'chưa pod install') : '(không dùng)'));
    });
    info.push(row('google-services', ctx.googleServices));
    info.push('');

    // ─── AppsFlyer ──────────────────────────────────────────────
    info.push(rule());
    info.push('APPSFLYER');
    info.push(row('Version', verPair(A, P, 'com.appsflyer:af-android-sdk', 'AppsFlyerFramework')));
    if (schema === 'v1') {
        info.push(row('DevKey [Android]', mvA.afDevKey));
        info.push(row('DevKey [iOS]', mvI.afDevKey));
    } else {
        info.push(row('DevKey', cur.afDevKey));
    }
    info.push(row('App ID', cur.afAppId));
    info.push(row('ROI360 (Connector)', 'true (Android ' + (dep(A, 'com.appsflyer:purchase-connector') || 'unknown') +
        ', iOS ' + (pod(P, 'PurchaseConnector') || 'chưa pod install') + ')'));
    info.push('');

    // Không còn mục FACEBOOK SDK (Unity BuildInfo vẫn có): Facebook đã gỡ khỏi SDK (2026-10-08) — lệch có chủ ý.

    // ─── IAP / Consent (thêm so với Unity) ───────────────────────
    info.push(rule());
    info.push('IAP / BILLING');
    info.push(row('Version', 'Android ' + (dep(A, 'com.android.billingclient:billing-ktx') || 'unknown') + ', iOS StoreKit 1'));
    info.push(row('IAP packs', ctx.iapSummary));
    info.push('');
    info.push(rule());
    info.push('CONSENT (UMP)');
    info.push(row('Version', 'Android ' + (dep(A, 'com.google.android.ump:user-messaging-platform') || 'unknown') +
        ', iOS ' + (pod(P, 'GoogleUserMessagingPlatform') || 'chưa pod install')));
    info.push('');

    // ─── Funtap SDK ─────────────────────────────────────────────
    info.push(rule());
    info.push('FUNTAP GLOBAL SDK');
    info.push(row19('Version', ctx.sdkVersion));
    info.push(row19('Package', ctx.pkgLabel));
    var devices = cur.testDevices.length;
    info.push(row19('Test devices', devices + (devices ? '  ← testDevices trong config, XOÁ trước khi phát hành' : '')));
    // AppendTestAdsLine (U:BuildInfo.cs:660-664) — VERBATIM.
    info.push('TEST ADS (AdMob)   : ' + (flags.testAds ? 'true  ← AD UNIT ADMOB ĐANG LÀ TEST ID CỦA GOOGLE' : 'false'));
    info.push(row19('Tắt log SDK', flags.noLog ? 'true (DISABLE_SDK_DEBUGGER — log FGSDK + verbose MAX tắt)'
        : 'false  ← log SDK đang BẬT (bản phát hành nên tắt)'));
    info.push(row19('Native Advance', nativeAdvanceLine(ctx.nativeAdvance || { installed: false }, !!(NA.known && NA.native) || /chưa cài Native Advance/.test(NA.note || ''))));
    info.push(row19('Native ads AAR', plat === 'ios' ? 'không có trên iOS (native ads chỉ Android)'
        : NA.known && !NA.native && !NA.note ? 'không kèm (providers.android không có native)' : ctx.fgnative));
    info.push('');

    // ─── Cờ build (thay SCRIPTING DEFINE SYMBOLS) ───────────────
    info.push(rule());
    info.push('BUILD FLAGS (thay SCRIPTING DEFINE SYMBOLS — QD12)');
    var on = [];
    if (flags.noLog) on.push(FLAG_NO_LOG);
    if (flags.testAds) on.push(FLAG_TEST_ADS);
    on.sort();
    if (!on.length) info.push('  (không bật cờ nào)');
    on.forEach(function (s) { info.push('  + ' + s); });
    info.push('  (nguồn: ' + flags.source + ')');
    info.push('');

    // ─── ANDROID vs iOS (thêm so với Unity) ──────────────────────
    var diffs = [];
    if (schema === 'v1') diffV1(diffs, v1A, v1I);
    diffV2(diffs, schema === 'v2' ? main : null, kind === 'v2' || kind === 'bad' ? ctx.ads : null);
    info.push(rule());
    info.push('ANDROID vs iOS');
    if (!diffs.length) info.push('  (khớp nhau ở mọi field đối chiếu)');
    else {
        info.push('  Lệch: ' + diffs.join(', '));
        info.push('  → Cố ý thì bỏ qua; không cố ý thì sửa config rồi build lại.');
    }
    info.push('');
    info.push(rule('═'));
    info.push('');
    return info.join('\n');
}

/** Adapter mediation khai trong deps (Android) / Podfile.lock (iOS) — thay cho quét thư mục EDM4U của Unity. */
function adapters(A, P, depPrefix, podPrefix, none) {
    var out = [];
    Object.keys(A).forEach(function (k) { if (k.indexOf(depPrefix) === 0) out.push(k.split(':')[1] + ' (Android: ' + A[k] + ')'); });
    Object.keys(P).forEach(function (k) { if (k.indexOf(podPrefix) === 0 && k.indexOf('/') === -1) out.push(k + ' (iOS: ' + P[k] + ')'); });
    return out.length ? out : [none];
}

// ── thu thập + ghi file ──────────────────────────────────────────────────────
function iapSummary(p) {
    if (!exists(p)) return 'KHÔNG có iap_packs.json → IAP init false';
    var j = readJson(p);
    if (!j) return 'iap_packs.json PARSE LỖI';
    return (j.consumablePack || []).length + ' consumable / ' +
        (j.nonConsumablePack || []).length + ' non-consumable / ' +
        (j.subscriptionPack || []).length + ' subscription';
}

function cocos2xProj(r, sub) {
    return ['jsb-link', 'jsb-default'].map(function (t) {
        return path.join.apply(path, [r, 'build', t, 'frameworks', 'runtime-src'].concat(sub));
    });
}
/** Flutter: plugin khai thẳng AAR Native Advance đã cài (repo ivy cục bộ trỏ vào fgsdk-modules/native-advance). */
function flutterFgnative(r) {
    return [path.join.apply(path, [r].concat(NATIVE_ADVANCE_DIR, [NATIVE_AAR]))];
}

var ENGINE = {
    flutter: {
        label: 'Flutter',
        config: function (r, plat) {
            return plat === 'ios'
                ? path.join(r, 'ios', 'Runner', 'fg_main_config.json')
                : path.join(r, 'android', 'app', 'src', 'main', 'assets', 'fg_main_config.json');
        },
        iap: function (r, plat) {
            return plat === 'ios'
                ? path.join(r, 'ios', 'Runner', 'iap_packs.json')
                : path.join(r, 'android', 'app', 'src', 'main', 'assets', 'iap_packs.json');
        },
        deps: function (r) { return [path.join(flutterPkgDir(r), 'android', 'fgsdk-deps.gradle')]; },
        podlock: function (r) { return path.join(r, 'ios', 'Podfile.lock'); },
        gsvc: function (r, plat) {
            return plat === 'ios' ? path.join(r, 'ios', 'Runner', 'GoogleService-Info.plist')
                : path.join(r, 'android', 'app', 'google-services.json');
        },
        manifest: function (r) { return [path.join(r, 'android', 'app', 'src', 'main', 'AndroidManifest.xml')]; },
        plist: function (r) { return [path.join(r, 'ios', 'Runner', 'Info.plist')]; },
        fgnative: flutterFgnative,
        out: function (r, plat) {
            return plat === 'ios' ? path.join(r, 'build', 'ios')
                : path.join(r, 'build', 'app', 'outputs', 'flutter-apk');
        }
    },
    cocos3x: {
        label: 'Cocos Creator 3.x',
        config: function (r) { return path.join(r, 'assets', 'resources', 'fg_main_config.json'); },
        iap: function (r) { return path.join(r, 'assets', 'resources', 'iap_packs.json'); },
        // Bản 3.x khai deps trong payload app-build.gradle (extension chèn thẳng vào app).
        deps: function (r) {
            return ['funtap-global-sdk-cocos', 'fgsdk'].map(function (n) {
                return path.join(r, 'extensions', n, 'plugins', 'android', 'app-build.gradle');
            });
        },
        podlock: function (r) { return path.join(r, 'build', 'ios', 'proj', 'Podfile.lock'); },
        gsvc: function (r, plat) {
            return path.join(r, 'assets', 'resources', plat === 'ios' ? 'GoogleService-Info.plist' : 'google-services.json');
        },
        manifest: function (r) { return [path.join(r, 'native', 'engine', 'android', 'app', 'AndroidManifest.xml')]; },
        plist: function (r) { return [path.join(r, 'native', 'engine', 'ios', 'Info.plist'), path.join(r, 'build', 'ios', 'proj', 'Info.plist')]; },
        fgnative: function (r) { return [path.join(r, 'native', 'engine', 'android', 'app', 'libs', 'fgnative-lib-release.aar')]; },
        out: function (r, plat) { return path.join(r, 'build', plat === 'ios' ? 'ios' : 'android'); }
    },
    cocos2x: {
        label: 'Cocos Creator 2.4.x',
        config: function (r) { return path.join(r, 'assets', 'resources', 'fg_main_config.json'); },
        iap: function (r) { return path.join(r, 'assets', 'resources', 'iap_packs.json'); },
        deps: function (r) { return [path.join(r, 'fgsdk-native', 'android', 'fgsdk-deps.gradle')]; },
        podlock: function (r) { return path.join(r, 'build', 'jsb-link', 'frameworks', 'runtime-src', 'proj.ios_mac', 'Podfile.lock'); },
        gsvc: function (r, plat) {
            return path.join(r, 'assets', 'resources', plat === 'ios' ? 'GoogleService-Info.plist' : 'google-services.json');
        },
        manifest: function (r) { return cocos2xProj(r, ['proj.android-studio', 'app', 'AndroidManifest.xml']); },
        plist: function (r) { return cocos2xProj(r, ['proj.ios_mac', 'ios', 'Info.plist']); },
        fgnative: function (r) { return cocos2xProj(r, ['proj.android-studio', 'app', 'libs', 'fgnative-lib-release.aar']); },
        out: function (r, plat) {
            return plat === 'ios'
                ? path.join(r, 'build', 'jsb-link', 'frameworks', 'runtime-src', 'proj.ios_mac')
                : path.join(r, 'build', 'jsb-link', 'frameworks', 'runtime-src', 'proj.android-studio');
        }
    }
};

function generate(opts) {
    var root = String(opts.project || process.cwd()).replace(/^"+|"+$/g, '').replace(/[\\/]+"?$/, '');
    var engine = ENGINE[opts.engine] || ENGINE.flutter;
    var platform = opts.platform === 'ios' ? 'ios' : 'android';

    var configPath = opts.config || engine.config(root, platform);
    var main = readJson(configPath);
    var schema = mainSchema(main);
    // fg_ads_config.json nằm cạnh fg_main_config.json ở mọi engine (runtime đọc cùng chỗ).
    var adsPath = opts.adsConfig || path.join(path.dirname(configPath), 'fg_ads_config.json');
    var ads = readJson(adsPath);
    if (ads && !isObj(ads)) ads = null;
    var adsExists = exists(adsPath);

    var ctx = {
        project: root,
        platform: platform,
        engineLabel: engine.label,
        pkgLabel: opts.pkgVersion || '(không rõ version package)',
        sdkVersion: opts.sdkVersion || SDK_VERSION_DEFAULT,
        main: main,
        schema: schema,
        configPath: main ? configPath : '',
        ads: ads,
        adsPath: adsExists ? adsPath : '',
        adsKind: adsKind(ads, adsExists, schema),
        androidDeps: androidDeps(opts.deps || firstExisting(engine.deps(root))),
        iosPods: iosPods(opts.podlock || engine.podlock(root)),
        iapSummary: iapSummary(engine.iap(root, platform)),
        googleServices: exists(engine.gsvc(root, platform)) ? 'có' : 'KHÔNG có (Firebase sẽ không init)',
        buildOutput: opts.buildOutput || '',
        plistPath: opts.plist || '',
        pbxprojPath: opts.pbxproj || '',
        appNameHint: opts.appName || ''   // Cocos 3.x: options.name (Game Name ở Build panel)
    };
    ctx.app = appInfo(ctx);
    ctx.flags = readFlags(ctx, opts, engine);
    ctx.nativeAdvance = nativeAdvanceOf(root, opts.nativeAdvance);
    ctx.maxAdapters = maxAdapterSelection(root, opts.maxAdapters);
    ctx.fgnative = fgnativeInfo(opts.fgnative || firstExisting(engine.fgnative(root)), ctx.nativeAdvance);
    // Config của từng nền (Flutter tách android / ios); --ads-config chỉ thay bản của nền đang build.
    ctx.adsFor = function (plat) {
        if (opts.adsConfig && plat === platform) return opts.adsConfig;
        return path.join(path.dirname(engine.config(root, plat)), ADS_FILE);
    };
    var engineKey = ENGINE[opts.engine] ? opts.engine : 'flutter';
    ctx.adNets = {};
    try {
        ctx.adNets.android = engineKey === 'cocos3x' ? cocos3xAndroidBundle(root, ctx)
            : engineKey === 'cocos2x' ? cocos2xAndroidBundle(root, ctx, opts) : flutterAndroidBundle(root, ctx, opts);
        ctx.adNets.ios = iosBundle(engineKey, root, ctx, opts);
    } catch (e) {
        // Báo cáo không được làm hỏng build: đọc lỗi thì ghi "chưa rõ" và giữ dòng version như cũ.
        ctx.adNets = { android: unknownBundle('không đọc được: ' + e.message), ios: unknownBundle('không đọc được: ' + e.message) };
    }

    var text = render(ctx);

    // Đích ghi: --out là file thì dùng thẳng; là thư mục (hoặc bỏ trống) thì
    // <thư mục build>/<tên>_BUILD_INFO.txt — Unity cũng đặt cạnh sản phẩm build.
    var dest = opts.out || engine.out(root, platform);
    if (!/\.txt$/i.test(dest)) {
        var name = (ctx.app.packageName || ctx.app.appName || 'APP').replace(/[^A-Za-z0-9_.-]/g, '_');
        var ver = (ctx.app.appVersion || '0').replace(/[^A-Za-z0-9_.+-]/g, '_');
        dest = path.join(dest, name + '_' + ver + '_' + platform.toUpperCase() + '_BUILD_INFO.txt');
    }
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    fs.writeFileSync(dest, text, 'utf-8');
    return { path: dest, text: text, hasConfig: !!main, hasAdsConfig: !!ads, schema: schema, flags: ctx.flags, adNetworks: ctx.adNets,
        nativeAdvance: ctx.nativeAdvance };
}

module.exports = {
    generate: generate, render: render, adPlan: adPlan, podfileSubspecs: podfileSubspecs, lockAds: lockAds,
    nativeAdvanceOf: nativeAdvanceOf, NATIVE_ADVANCE_DIR: NATIVE_ADVANCE_DIR, maxAdapterSelection: maxAdapterSelection,
    MAX_ADAPTER_CATALOG: MAX_ADAPTER_CATALOG
};

if (require.main === module) {
    // Không chặn --help thì tool chạy luôn với mặc định và ghi file thật vào cwd.
    if (process.argv.indexOf('--help') !== -1 || process.argv.indexOf('-h') !== -1) {
        console.log([
            'Cach dung: node fg-build-info.js [--project <dir>] [--engine cocos3x|cocos2x|flutter] [--platform android|ios]',
            '  [--out <dir>] [--config <fg_main_config.json>] [--ads-config <fg_ads_config.json>]',
            '  [--deps <gradle>] [--podlock <Podfile.lock>] [--plist <Info.plist>] [--pbxproj <project.pbxproj>]',
            '  [--manifest <AndroidManifest.xml>] [--fgnative <aar>] [--sdk-version <v>] [--pkg-version <v>]',
            '  [--build-output <dir>] [--test-ads on|off] [--disable-sdk-debugger on|off] [--app-name <ten>]',
            '  [--app-gradle <app/build.gradle>] [--native-advance <fgsdk-modules/native-advance>]',
            '  [--max-adapters <fgsdk-modules/max-adapters.json>]'
        ].join('\n'));
        process.exit(0);
    }
    var args = parseArgs(process.argv);
    try {
        var r = generate(args);
        console.log('[build-info] -> ' + r.path);
        if (!r.hasConfig) console.log('[build-info] !! khong tim thay fg_main_config.json — file chi co phan version');
        if (r.flags && r.flags.testAds) console.log('[build-info] !! FG_TEST_ADS = ON — ad unit AdMob la TEST ID cua Google. TAT truoc khi phat hanh.');
        process.exit(0);
    } catch (e) {
        console.error('[build-info] LOI: ' + e.message);
        process.exit(1);
    }
}
