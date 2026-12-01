#!/usr/bin/env node
/*
 * wire-fgsdk-2x-ios.js — gắn SDK vào project iOS (FGSDK cho Cocos Creator 2.4.x).
 * Bản iOS của wire-fgsdk-2x.ps1 (Android). CHẠY TRÊN MAC, sau khi Build → iOS lần đầu
 * (đã sinh build/jsb-link/frameworks/runtime-src/proj.ios_mac).
 *
 *   cd <root project Cocos 2.4>
 *   node fgsdk-native/tools/wire-fgsdk-2x-ios.js
 *
 *   Tuỳ chọn:  --project <root>   --ios-proj <đường dẫn proj.ios_mac>   --target <Tên-mobile>
 *              --no-pod           (không tự chạy `pod install`)
 *              --test-ads         cờ FG_TEST_ADS: mọi ad unit AdMob = TEST ID của Google (CHỈ để test)
 *              --keep-sdk-log     GIỮ log SDK. Mặc định = DISABLE_SDK_DEBUGGER (tắt log FGSDK + verbose MAX)
 *              (cờ build QD12 — key Boolean trong Info.plist; mỗi lần chạy ghi đúng theo tham số, không
 *               truyền = gỡ key cũ)
 *
 * Làm gì:
 *   1. Chép pod FGSDK (lõi SDK + glue FGBridge2x + podspec + podhelper) → proj.ios_mac/fgsdk/
 *   2. Chép config (fg_main_config / fg_ads_config / iap_packs / GoogleService-Info.plist)
 *      → proj.ios_mac/fgsdk/config/ — pod đóng vào app bundle, nơi SDK đọc bằng [NSBundle mainBundle]
 *   3. Info.plist: AppsFlyer / ATT / AdMob / URL scheme (map = bản 3.x, Flutter) + key Unity 4.1.0
 *      (ATS, GADIsAdManagerApp, Firebase, endpoint SKAN, ITSAppUsesNonExemptEncryption, 152 SKAdNetwork — từ
 *      fg-build-defaults.js) + cờ build FG_TEST_ADS / DISABLE_SDK_DEBUGGER
 *   4. AppController.mm: import + [FGBridge2x installWithEvaluator:] + openURL
 *   5. Podfile: tạo mới hoặc vá (platform 15.0, pod FGSDK + :subspecs theo providers.ios, post_install /
 *      post_integrate). post_integrate (fgsdk_podhelper.rb) áp phần Xcode của Unity: -ObjC/-lxml2, capability
 *      In-App Purchase, iOS >= 15.0
 *   6. pod install (nếu máy có CocoaPods; ép LANG + LC_ALL UTF-8 khi locale hiệu lực không UTF-8) — Podfile.lock khoá
 *      pod third-party ở bản không thoả FGSDK.podspec (nâng từ 1.0.x) thì chạy `pod update <các pod lệch>` thay thế
 *   7. File BUILD INFO cạnh proj.ios_mac
 *
 * Mạng quảng cáo (Phase 21): `providers.ios` trong assets/resources/fg_ads_config.json chọn subspec của pod FGSDK
 * (Core luôn có; MAX; AdMob khi có admob hoặc native) — mạng bỏ thì pod SDK của nó không vào app. Thiếu / hỏng config
 * hoặc không có khối `providers` → kèm đủ + cảnh báo. Kèm AdMob thì Info.plist phải có GADApplicationIdentifier.
 *
 * An toàn: backup *.fgsdkbak lần đầu sửa; chạy lại không nhân đôi (marker FGSDK); không khớp
 * pattern thì CẢNH BÁO chứ không đoán. Node thuần — KHÔNG cần npm install.
 *
 * Chạy lại khi: re-fetch config (kể cả chỉ đổi providers.ios / admobAppId.ios), cập nhật SDK, hoặc xoá build/ để
 * Cocos sinh lại proj.ios_mac.
 */
'use strict';

var fs = require('fs');
var path = require('path');
var cp = require('child_process');

// Thiết lập build Unity 4.1.0 (key plist, 152 SKAdNetwork, iOS tối thiểu…) — MỘT nguồn cho 3 engine, nằm cạnh
// script này (sync-sdk rải từ native/tools). Phần Xcode project (linker flag, capability) do fgsdk_podhelper.rb làm.
var DEFAULTS = (function () {
    try { return require(path.join(__dirname, 'fg-build-defaults.js')); }
    catch (e) { console.error('[wire-ios] LOI: thieu ' + path.join(__dirname, 'fg-build-defaults.js') + ' -- cai lai SDK (install-fgsdk-cocos2x).'); process.exit(1); }
})();
var IOS_MIN = DEFAULTS.IOS_MIN;   // 15.0: Firebase 12.10.0 (= Unity) khai minTargetSdk 15.0
var MARK_BEGIN = '// FGSDK BEGIN';
var MARK_END = '// FGSDK END';
var POD_BEGIN = '  # --- FGSDK BEGIN (wire-fgsdk-2x-ios) ---';
var POD_END = '  # --- FGSDK END ---';
var CONFIG_FILES = ['fg_main_config.json', 'fg_ads_config.json', 'iap_packs.json', 'GoogleService-Info.plist'];
// Cờ build QD12 (thay define Unity) — key Boolean trong Info.plist, thiếu key = false.
var FLAG_TEST_ADS = 'FG_TEST_ADS';
var FLAG_NO_LOG = 'DISABLE_SDK_DEBUGGER';
// App id AdMob thử công khai của Google (iOS) — chỉ ghi khi kèm GMA mà config thiếu id (QD21.8), để app không dừng lúc mở.
var TEST_ADMOB_APP_ID_IOS = 'ca-app-pub-3940256099942544~1458002511';

var did = [], warns = [];
function info(m) { console.log('[wire-ios] ' + m); }
function ok(m) { did.push(m); console.log('[wire-ios] OK  ' + m); }
function warn(m) { warns.push(m); console.log('[wire-ios] !!  ' + m); }
function fail(m) { console.error('[wire-ios] LOI: ' + m); process.exit(1); }

function parseArgs(argv) {
    var o = {};
    for (var i = 2; i < argv.length; i++) {
        var a = argv[i];
        if (a === '--no-pod') o.noPod = true;
        else if (a === '--test-ads') o.testAds = true;
        else if (a === '--keep-sdk-log') o.keepSdkLog = true;
        else if (a === '--project') o.project = argv[++i];
        else if (a === '--ios-proj') o.iosProj = argv[++i];
        else if (a === '--target') o.target = argv[++i];
    }
    return o;
}

// ── file helpers (Node cũ cũng chạy: không dùng fs.cpSync / fs.rmSync) ────────
function read(f) { return fs.readFileSync(f, 'utf-8'); }
function backupOnce(f) {
    var b = f + '.fgsdkbak';
    if (fs.existsSync(f) && !fs.existsSync(b)) fs.copyFileSync(f, b);
}
/** Ghi nếu nội dung đổi (backup bản gốc trước). Trả true nếu có ghi. */
function save(f, s) {
    if (fs.existsSync(f) && read(f) === s) return false;
    backupOnce(f);
    fs.writeFileSync(f, s, 'utf-8');
    return true;
}
function rmrf(p) {
    if (!fs.existsSync(p)) return;
    if (fs.lstatSync(p).isDirectory()) {
        fs.readdirSync(p).forEach(function (e) { rmrf(path.join(p, e)); });
        fs.rmdirSync(p);
    } else fs.unlinkSync(p);
}
function copyDir(src, dst) {
    fs.mkdirSync(dst, { recursive: true });
    fs.readdirSync(src).forEach(function (e) {
        if (e === '.DS_Store' || /\.meta$/.test(e)) return;
        var s = path.join(src, e), d = path.join(dst, e);
        if (fs.statSync(s).isDirectory()) copyDir(s, d);
        else fs.copyFileSync(s, d);
    });
}
/** Tìm thư mục tên `name` dưới `root` (bỏ Pods/node_modules/thư mục ẩn), tối đa `depth` tầng. */
function findDirs(root, name, depth, out) {
    out = out || [];
    if (depth < 0 || !fs.existsSync(root)) return out;
    fs.readdirSync(root).forEach(function (e) {
        if (e === 'Pods' || e === 'node_modules' || e.charAt(0) === '.') return;
        var full = path.join(root, e);
        var st;
        try { st = fs.statSync(full); } catch (x) { return; }
        if (!st.isDirectory()) return;
        if (e === name) out.push(full);
        else findDirs(full, name, depth - 1, out);
    });
    return out;
}
function findFile(root, name, skip) {
    var hit = null;
    (function walk(dir) {
        if (hit) return;
        fs.readdirSync(dir).forEach(function (e) {
            if (hit || e.charAt(0) === '.' || skip.indexOf(e) !== -1) return;
            var full = path.join(dir, e), st = fs.statSync(full);
            if (st.isDirectory()) walk(full);
            else if (e === name) hit = full;
        });
    })(root);
    return hit;
}

// ═══ Info.plist ═══════════════════════════════════════════════════════════════
// Parser/serializer XML plist tự viết (Node thuần) — chép từ fetch-config-flutter.js.
// Chỉ đụng key của SDK, key khác giữ nguyên.
function plistDecode(s) {
    return String(s).replace(/&lt;/g, '<').replace(/&gt;/g, '>')
        .replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, '&');
}
function plistEncode(s) {
    return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}
// <dict> → object (giữ thứ tự key), <array> → Array, <string> → string, <true/><false/> → boolean;
// integer/real/data/date bọc {__t,v} để ghi lại y nguyên.
function plistParse(xml) {
    var i = 0;
    function skipJunk() {
        for (;;) {
            while (i < xml.length && /\s/.test(xml.charAt(i))) i++;
            if (xml.substr(i, 2) === '<?') { i = xml.indexOf('?>', i) + 2; continue; }
            if (xml.substr(i, 4) === '<!--') { i = xml.indexOf('-->', i) + 3; continue; }
            if (xml.substr(i, 2) === '<!') { i = xml.indexOf('>', i) + 1; continue; }
            break;
        }
    }
    function tag() {
        skipJunk();
        if (xml.charAt(i) !== '<') throw new Error('plist: mong doi tag tai ' + i);
        var end = xml.indexOf('>', i);
        if (end < 0) throw new Error('plist: tag khong dong');
        var raw = xml.slice(i + 1, end);
        i = end + 1;
        var self = raw.charAt(raw.length - 1) === '/';
        if (self) raw = raw.slice(0, -1);
        var close = raw.charAt(0) === '/';
        if (close) raw = raw.slice(1);
        return { name: raw.split(/\s/)[0], self: self, close: close };
    }
    function textUntil(name) {
        var at = xml.indexOf('</' + name, i);
        if (at < 0) throw new Error('plist: thieu </' + name + '>');
        var t = xml.slice(i, at);
        i = xml.indexOf('>', at) + 1;
        return t;
    }
    function value(t) {
        switch (t.name) {
            case 'dict': {
                var obj = {};
                if (t.self) return obj;
                for (;;) {
                    var k = tag();
                    if (k.close && k.name === 'dict') return obj;
                    if (k.name !== 'key') throw new Error('plist: trong <dict> phai la <key>');
                    var kn = plistDecode(k.self ? '' : textUntil('key'));
                    obj[kn] = value(tag());
                }
            }
            case 'array': {
                var arr = [];
                if (t.self) return arr;
                for (;;) {
                    var e = tag();
                    if (e.close && e.name === 'array') return arr;
                    arr.push(value(e));
                }
            }
            case 'string': return t.self ? '' : plistDecode(textUntil('string'));
            case 'true': case 'false':
                if (!t.self) textUntil(t.name);
                return t.name === 'true';
            default:
                return { __t: t.name, v: t.self ? '' : textUntil(t.name) };
        }
    }
    var root = tag();
    if (root.name !== 'plist') throw new Error('plist: khong thay <plist>');
    return value(tag());
}
function plistBuild(v) {
    function node(x, d) {
        var pad = new Array(d + 1).join('\t');
        if (x === true) return pad + '<true/>';
        if (x === false) return pad + '<false/>';
        if (typeof x === 'string') return pad + '<string>' + plistEncode(x) + '</string>';
        if (Array.isArray(x)) {
            if (!x.length) return pad + '<array/>';
            var items = x.map(function (e) { return node(e, d + 1); });
            return pad + '<array>\n' + items.join('\n') + '\n' + pad + '</array>';
        }
        if (x && typeof x === 'object' && x.__t) {
            return pad + '<' + x.__t + '>' + x.v + '</' + x.__t + '>';
        }
        var keys = Object.keys(x || {});
        if (!keys.length) return pad + '<dict/>';
        var body = keys.map(function (k) {
            return pad + '\t<key>' + plistEncode(k) + '</key>\n' + node(x[k], d + 1);
        });
        return pad + '<dict>\n' + body.join('\n') + '\n' + pad + '</dict>';
    }
    return [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
        '<plist version="1.0">',
        node(v, 0),
        '</plist>',
        ''
    ].join('\n');
}

// Field iOS từ config, đọc được cả v2 (4.1.0) lẫn v1 (3.2.6, QD2). AdMob app id: fg_ads_config.json
// admobAppId.ios trước, trống thì v1 main_ads_config.google_admob_app_id. Map = iosutils.ts::platformFields.
function iosFields(main, ads) {
    var o = { schema: 'none', appKey: '', afDevKey: '', afAppId: '', att: '', admobAppId: '' };
    var isObj = function (x) { return !!x && typeof x === 'object' && !Array.isArray(x); };
    if (main && main.configVersion === 2) {
        var app = main.app || {}, af = main.appsflyer || {}, pv = main.privacy || {};
        o.schema = 'v2'; o.appKey = app.appKey || '';
        o.afDevKey = af.devKey || ''; o.afAppId = af.iosAppId || ''; o.att = pv.trackingUsageDescription || '';
    } else if (main && (isObj(main.android) || isObj(main.ios))) {
        var p = main.ios || {}, afc = p.appsflyer_configs || {};
        o.schema = 'v1'; o.appKey = p.app_key || '';
        o.afDevKey = afc.DevKey || ''; o.afAppId = afc.AppId || '';
        o.att = (p.privacy_configs || {}).users_tracking_usage_description || '';
    }
    var fromAds = ads && ads.admobAppId ? String(ads.admobAppId.ios || '').trim() : '';
    var fromV1 = o.schema === 'v1' ? ((main.ios || {}).main_ads_config || {}).google_admob_app_id || '' : '';
    o.admobAppId = fromAds || fromV1;
    return o;
}

// ═══ Mạng quảng cáo (Phase 21) ════════════════════════════════════════════════
// Luật chung 3 engine (= fgsdk-deps.gradle + wire-fgsdk-2x.ps1 bản Android, build hook 3.x, podspec Flutter):
// tên trim + lowercase; thiếu file / JSON hỏng / không có khối `providers` → kèm ĐỦ (QD21.1, không để game bất ngờ mất
// ads); có `providers` mà list của nền này thiếu / rỗng → không mạng nào.
var PROVIDER_NAMES = {
    max: ['max', 'applovin', 'applovin_max'],
    admob: ['admob', 'google_admob'],
    native: ['native', 'nativeadvance']
};
/** raw = nội dung fg_ads_config.json (null = không có file); platform = 'ios' | 'android'. */
function adNetworks(raw, platform) {
    var full = function (why) { return { max: true, admob: true, native: true, full: true, why: 'KEM DU vi ' + why }; };
    if (raw === null || raw === undefined) return full('khong thay assets/resources/fg_ads_config.json (chua co trong fgsdk-config?)');
    var j;
    try { j = JSON.parse(String(raw).replace(/^﻿/, '')); } catch (e) { return full('fg_ads_config.json loi JSON'); }
    var isObj = function (x) { return !!x && typeof x === 'object' && !Array.isArray(x); };
    if (!isObj(j) || !isObj(j.providers)) return full('fg_ads_config.json khong co khoi providers');
    var list = j.providers[platform];
    if (!Array.isArray(list)) return { max: false, admob: false, native: false, full: false, why: 'khong co providers.' + platform };
    var names = list.filter(function (x) { return typeof x === 'string'; }).map(function (x) { return x.trim().toLowerCase(); });
    var has = function (k) { return names.some(function (n) { return PROVIDER_NAMES[k].indexOf(n) !== -1; }); };
    return { max: has('max'), admob: has('admob'), native: has('native'), full: false, why: 'providers.' + platform + ' = [' + names.join(', ') + ']' };
}
// Native ads iOS là no-op nhưng Unity (UsesAdmob) vẫn kéo GMA khi có native → subspec AdMob.
function iosSubspecs(nets) {
    var s = ['Core'];
    if (nets.max) s.push('MAX');
    if (nets.admob || nets.native) s.push('AdMob');
    return s;
}
/** Dòng log (rule chung): mạng nào được kèm + vì sao. */
function adNetworksLine(nets, subspecs) {
    var ads = subspecs.filter(function (x) { return x !== 'Core'; });
    return 'Mang quang cao iOS: ' + (ads.length ? ads.join(' + ') : 'khong co (chi Core)') + ' -- ' + nets.why +
        ' -> pod FGSDK :subspecs [' + subspecs.join(', ') + ']';
}
// Luật app id (chung 3 engine, = admobAppIdPlan bản 3.x): id thật trong config thì LUÔN ghi (UMP cũng đọc key này để lấy
// form consent). Config thiếu id mà kèm GMA: chỉ thay giá trị FGSDK tự ghi (trống / id thử / placeholder cũ) bằng id thử
// Google + cảnh báo to; giá trị game tự đặt — id thật, biến xcconfig `$(…)`, chuỗi khác — GIỮ + cảnh báo (đè = mất doanh
// thu AdMob im lặng). Không GMA, không id → chỉ gỡ id thử do lần wire trước ghi, giá trị khác để nguyên.
var REAL_APP_ID = /^ca-app-pub-\d+~\d+$/;
var OLD_PLACEHOLDER_ID = 'ca-app-pub-0000000000000000~0000000000';   // wire Android đời trước ghi khi config thiếu id
/** 'real' | 'var' (biến build $(…) / ${…}) | 'other' — loại giá trị game tự đặt mà wire giữ. */
function appIdKind(v) { return REAL_APP_ID.test(v) ? 'real' : /\$[({]/.test(v) ? 'var' : 'other'; }
/** Trả { action: 'set' | 'test' | 'keep' | 'remove' | 'none', value }. existing = giá trị GADApplicationIdentifier đang có. */
function admobPlistPlan(configId, gmaBundled, existing) {
    var id = String(configId || '').trim();
    var cur = typeof existing === 'string' ? existing.trim() : '';
    if (id) return { action: 'set', value: id };
    if (gmaBundled) {
        if (cur && cur !== TEST_ADMOB_APP_ID_IOS && cur !== OLD_PLACEHOLDER_ID) return { action: 'keep', value: cur };
        return { action: 'test', value: TEST_ADMOB_APP_ID_IOS };
    }
    if (cur === TEST_ADMOB_APP_ID_IOS) return { action: 'remove', value: '' };
    return { action: 'none', value: cur };
}
/** Áp plan vào dict Info.plist (đọc giá trị đang có từ chính dict). Trả plan đã áp. */
function applyAdmobAppId(data, configId, gmaBundled) {
    var plan = admobPlistPlan(configId, gmaBundled, data.GADApplicationIdentifier);
    if (plan.action === 'set' || plan.action === 'test') data.GADApplicationIdentifier = plan.value;
    else if (plan.action === 'remove') delete data.GADApplicationIdentifier;
    return plan;
}

// Map field VERBATIM với iosutils.ts::patchInfoPlist (3.x) và fetch-config-flutter.js — 3 engine
// ra cùng một Info.plist. Ý đồ map theo Unity FGIOSPostProcessBuild @4.1.0 (delta 3 §7.3).
// Facebook đã gỡ khỏi SDK (2026-10-08): KHÔNG ghi key Facebook / scheme fb<appId> / query fbapi… (lệch Unity có chủ ý);
// key build cũ đã ghi để nguyên — vô hại khi không có FB SDK, game có thể tự dùng plugin Facebook riêng.
// Cờ build + AdMob app id áp kể cả khi chưa có config (chưa có config = kèm đủ ⇒ có GMA ⇒ phải có app id).
function patchInfoPlist(file, main, ads, flags, gmaBundled) {
    var data;
    try { data = plistParse(read(file)); }
    catch (e) { warn('Doc Info.plist loi (' + e.message + ') -> sua tay'); return; }

    var f = iosFields(main, ads);
    if (f.schema === 'none') warn('Chua co fg_main_config.json (v2/v1) -> Info.plist chi ap co build + AdMob app id');
    if (f.schema !== 'none') patchConfigKeys(data, f);

    var ap = applyAdmobAppId(data, f.admobAppId, gmaBundled);
    if (ap.action === 'set') info('GADApplicationIdentifier = ' + ap.value + ' (config)');
    else if (ap.action === 'keep') {
        var kind = appIdKind(ap.value);
        if (kind === 'real') warn('Config khong co admobAppId.ios -- giu GADApplicationIdentifier dang co ' + ap.value + ' (kem AdMob nen bat buoc co id).');
        else if (kind === 'var') {
            warn('Config khong co admobAppId.ios -- giu GADApplicationIdentifier = ' + ap.value + ' (bien build, Xcode thay luc build nen wire khong de).' +
                ' Bien do phai ra AdMob app id that, khong thi app dung luc mo.');
        } else {
            console.log('[wire-ios] ################################################################');
            console.log('[wire-ios] #  Config khong co admobAppId.ios va GADApplicationIdentifier dang la "' + ap.value + '"');
            console.log('[wire-ios] #  -- khong phai AdMob app id (ca-app-pub-...~...). Wire khong de gia tri game tu dat,');
            console.log('[wire-ios] #  nhung kem AdMob ma id sai la app dung ngay luc mo.');
            console.log('[wire-ios] ################################################################');
            warn('GADApplicationIdentifier = "' + ap.value + '" khong phai AdMob app id -> sua tay, hoac dien app id tren web tool, fetch lai roi wire lai.');
        }
    } else if (ap.action === 'test') {
        console.log('[wire-ios] ################################################################');
        console.log('[wire-ios] #  Kem AdMob nhung config khong co admobAppId.ios -> GADApplicationIdentifier = app id THU');
        console.log('[wire-ios] #  cua Google ' + TEST_ADMOB_APP_ID_IOS + ' (thieu key la GMA dung app ngay luc mo).');
        console.log('[wire-ios] #  Ads AdMob that se KHONG chay. Dien app id tren web tool, fetch lai roi wire lai.');
        console.log('[wire-ios] ################################################################');
        warn('Kem AdMob nhung config khong co admobAppId.ios -> ghi GADApplicationIdentifier THU cua Google ' + TEST_ADMOB_APP_ID_IOS +
            '. Lay app id that tren web tool, fetch lai roi wire lai truoc khi phat hanh.');
    } else if (ap.action === 'remove') {
        info('Go GADApplicationIdentifier id thu cu -- khong kem AdMob, config khong co admobAppId.ios');
    } else {
        info('Khong kem AdMob, config khong co admobAppId.ios -> khong ghi GADApplicationIdentifier');
    }

    // Cờ build QD12: bật = <true/>; tắt = GỠ key (thiếu key = false).
    if (flags.testAds) data[FLAG_TEST_ADS] = true; else delete data[FLAG_TEST_ADS];
    if (flags.noLog) data[FLAG_NO_LOG] = true; else delete data[FLAG_NO_LOG];

    if (save(file, plistBuild(data))) ok('Info.plist <- AppsFlyer/ATT/AdMob/URL scheme/SKAdNetwork + co build');
    else info('Info.plist da du key (khong doi)');
}

function patchConfigKeys(data, f) {
    // URL scheme gl<appKey> (deeplink SDK §12). Thêm mới kèm CFBundleURLName như Unity AddUrlScheme
    // ("FGSDKDeepLink"); entry đã có thì giữ nguyên.
    if (!Array.isArray(data.CFBundleURLTypes)) data.CFBundleURLTypes = [];
    var hasScheme = function (scheme) {
        return data.CFBundleURLTypes.some(function (t) {
            return t && Array.isArray(t.CFBundleURLSchemes) && t.CFBundleURLSchemes.indexOf(scheme) !== -1;
        });
    };
    if (f.appKey && !hasScheme('gl' + f.appKey)) data.CFBundleURLTypes.push({ CFBundleURLName: 'FGSDKDeepLink', CFBundleURLSchemes: ['gl' + f.appKey] });

    // LSApplicationQueriesSchemes: gl<appKey> (deeplink outbound — Unity 4.1.0)
    if (f.appKey) {
        if (!Array.isArray(data.LSApplicationQueriesSchemes)) data.LSApplicationQueriesSchemes = [];
        if (data.LSApplicationQueriesSchemes.indexOf('gl' + f.appKey) === -1) data.LSApplicationQueriesSchemes.push('gl' + f.appKey);
    }

    // AppsFlyer (§9.4)
    if (f.afDevKey) data.AppsFlyerDevKey = f.afDevKey;
    if (f.afAppId) data.AppleAppID = f.afAppId;

    // ATT (§6.1/§6.2) — mô tả xin quyền tracking
    if (f.att) data.NSUserTrackingUsageDescription = f.att;

    // AdMob app id: applyAdmobAppId (theo việc có kèm GMA, Phase 21).

    // Background modes + Firebase/notification: giữ đúng giá trị proven của bản Cocos.
    // FirebaseAppDelegateProxyEnabled=false: Firebase KHÔNG swizzle AppDelegate — AppController tự
    // forward openURL (bước 4).
    if (!Array.isArray(data.UIBackgroundModes)) data.UIBackgroundModes = [];
    ['fetch', 'remote-notification'].forEach(function (m) {
        if (data.UIBackgroundModes.indexOf(m) === -1) data.UIBackgroundModes.push(m);
    });
    if (data.FirebaseCrashlyticsCollectionEnabled === undefined) data.FirebaseCrashlyticsCollectionEnabled = true;
    if (data.FirebaseAppDelegateProxyEnabled === undefined) data.FirebaseAppDelegateProxyEnabled = false;
    if (!data.UILocalNotificationSettings) data.UILocalNotificationSettings = ['alert', 'badge', 'sound'];
    if (!data.UIUserNotificationSettings) data.UIUserNotificationSettings = ['alert', 'badge', 'sound'];

    // Key Unity FGIOSPostProcessBuild @4.1.0 tự đặt (ATS, GADIsAdManagerApp, Firebase, endpoint SKAN AppsFlyer,
    // ITSAppUsesNonExemptEncryption, 152 SKAdNetwork — 2 ID seed cũ nằm trong đó). Unity GHI ĐÈ, port làm y vậy.
    var ch = DEFAULTS.applyInfoPlist(data);
    if (ch.length) info('Info.plist thiet lap Unity 4.1.0: ' + ch.join(', '));
}

// ═══ xcodeproj: chỉ ĐỌC (target app). Mọi sửa đổi project đi qua CocoaPods. ════════
function appTargets(pbx) {
    var out = [], re = /isa = PBXNativeTarget;/g, m;
    while ((m = re.exec(pbx)) !== null) {
        var end = pbx.indexOf('\n\t\t};', m.index);
        var block = pbx.slice(m.index, end < 0 ? undefined : end);
        var name = /\n\s*name = "?([^";\n]+?)"?;/.exec(block);
        var type = /productType = "([^"]+)";/.exec(block);
        if (name && type && type[1] === 'com.apple.product-type.application') out.push(name[1]);
    }
    return out;
}
function pickTarget(targets) {
    // Template 2.4 sinh cặp <Tên>-mobile (iOS) + <Tên>-desktop (macOS).
    var mobile = targets.filter(function (t) { return /-mobile$/.test(t); });
    if (mobile.length) return mobile[0];
    var rest = targets.filter(function (t) { return !/-desktop$/i.test(t) && !/mac/i.test(t); });
    return rest[0] || null;
}

// ═══ AppController.mm ═════════════════════════════════════════════════════════
var IMPORT_BLOCK = [
    MARK_BEGIN + ' import',
    '#if __has_include(<FGSDK/FGBridge2x.h>)',
    '#import <FGSDK/FGBridge2x.h>',
    '#else',
    '#import "FGBridge2x.h"',
    '#endif',
    '#include "cocos/scripting/js-bindings/jswrapper/SeApi.h"',
    MARK_END + ' import'
].join('\n');

var INSTALL_BLOCK = [
    '    ' + MARK_BEGIN + ' install — native→JS chạy qua engine JS của 2.4 (header chỉ app thấy)',
    '    [FGBridge2x installWithEvaluator:^(NSString *js) {',
    '        se::ScriptEngine *engine = se::ScriptEngine::getInstance();',
    '        if (engine != nullptr && engine->isValid()) engine->evalString(js.UTF8String);',
    '    }];',
    '    ' + MARK_END + ' install',
    ''
].join('\n');

// Comment marker bản cũ còn nhắc fb<app_id> (Facebook đã gỡ) — sửa tại chỗ; idempotent vẫn dựa vào tiền tố marker.
var OPENURL_OLD = MARK_BEGIN + ' openurl — deeplink gl<app_key> / fb<app_id> / OneLink (§12)';
var OPENURL_MARK = MARK_BEGIN + ' openurl — deeplink gl<app_key> / OneLink (§12)';

function patchAppController(file) {
    var src = read(file), out = src.split(OPENURL_OLD).join(OPENURL_MARK);

    // (a) import — sau dòng #import/#include cuối cùng trước @implementation.
    if (out.indexOf(MARK_BEGIN + ' import') === -1) {
        var implAt = out.indexOf('@implementation');
        var head = implAt < 0 ? out : out.slice(0, implAt);
        var reInc = /^[ \t]*#(?:import|include)[^\n]*$/gm, m, last = null;
        while ((m = reInc.exec(head)) !== null) last = m;
        if (last) {
            var at = last.index + last[0].length;
            out = out.slice(0, at) + '\n' + IMPORT_BLOCK + out.slice(at);
        } else {
            out = IMPORT_BLOCK + '\n' + out;
        }
    }

    // (b) install — trước `return YES;` đầu tiên TRONG didFinishLaunchingWithOptions (sau app->start()).
    if (out.indexOf(MARK_BEGIN + ' install') === -1) {
        var dfl = out.search(/didFinishLaunchingWithOptions\s*:[^{;]*\{/);
        var ret = dfl < 0 ? -1 : out.slice(dfl).search(/\n[ \t]*return\s+YES\s*;/);
        if (ret < 0) {
            warn('AppController.mm: khong thay "return YES;" trong didFinishLaunchingWithOptions -> them tay (xem README §4)');
        } else {
            var insertAt = dfl + ret + 1;   // đầu dòng `return YES;`
            out = out.slice(0, insertAt) + INSTALL_BLOCK + out.slice(insertAt);
        }
    }

    // (c) openURL — có sẵn method (kiểu mới hoặc kiểu cũ sourceApplication) thì chèn lời gọi vào đầu
    //     thân; chưa có thì thêm method kiểu mới. KHÔNG thêm kiểu mới khi đã có kiểu cũ: iOS chỉ gọi
    //     một trong hai, thêm vào là handler cũ của game (SDK khác) bị bỏ qua.
    if (out.indexOf(MARK_BEGIN + ' openurl') === -1) {
        // [^{;]* — dừng ở `;` để không ăn nhầm một dòng KHAI BÁO method sang thân method khác.
        var reOpen = /-\s*\(BOOL\)\s*application\s*:\s*\(UIApplication\s*\*\s*\)\s*\w+\s+openURL\s*:\s*\(NSURL\s*\*\s*\)\s*(\w+)[^{;]*\{/;
        var mo = reOpen.exec(out);
        if (mo) {
            var bodyAt = mo.index + mo[0].length;
            out = out.slice(0, bodyAt) +
                '\n    ' + MARK_BEGIN + ' openurl\n    [FGBridge2x handleOpenURL:' + mo[1] + '];\n    ' + MARK_END + ' openurl' +
                out.slice(bodyAt);
        } else {
            var endAt = out.lastIndexOf('@end');
            if (endAt < 0) {
                warn('AppController.mm: khong thay @end -> them openURL tay (xem README §4)');
            } else {
                var method = [
                    OPENURL_MARK,
                    // Tham số KHÔNG đặt tên `app`: template 2.4 có biến toàn cục `Application* app`.
                    '- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {',
                    '    [FGBridge2x handleOpenURL:url];',
                    '    return YES;',
                    '}',
                    MARK_END + ' openurl',
                    '',
                    ''
                ].join('\n');
                out = out.slice(0, endAt) + method + out.slice(endAt);
            }
        }
    }

    if (save(file, out)) ok('AppController.mm (import + installWithEvaluator + openURL)');
    else info('AppController.mm da wire truoc (khong doi)');
}

// ═══ Podfile ══════════════════════════════════════════════════════════════════
function podHook(kind, varName) {
    var fn = kind === 'post_install' ? 'fgsdk_post_install' : 'fgsdk_post_integrate';
    return POD_BEGIN + '\n  ' + fn + '(' + varName + ')\n' + POD_END;
}
function escapeRe(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }

// Firebase 12 gồm pod Swift (FirebaseCoreInternal…) phụ thuộc pod ObjC (GoogleUtilities…) không khai module →
// build thư viện TĨNH (không use_frameworks!) thì `pod install` dừng "does not define modules". Bật module header
// cho mọi pod là cách CocoaPods khuyên (gặp thật ở 1.0.23). Đã có use_frameworks! thì không cần.
var MODULAR_LINE = 'use_modular_headers!   # FGSDK: Firebase 12 (pod Swift) build tinh can module';
function needsModularHeaders(podfile) {
    return !/^[ \t]*use_frameworks!/m.test(podfile) && !/^[ \t]*use_modular_headers!/m.test(podfile);
}

// Luôn ghi :subspecs (kể cả đủ 3) để Podfile nói rõ app kèm mạng nào; 'Core' luôn có — là cách duy nhất để "không ads".
// options = tuỳ chọn game tự thêm vào câu pod FGSDK (`:inhibit_warnings => true`…) — giữ khi ghi lại.
function podLine(subspecs, options) {
    return "  pod 'FGSDK', :path => 'fgsdk', :subspecs => [" + subspecs.map(function (x) { return "'" + x + "'"; }).join(', ') + ']' +
        (options || []).map(function (o) { return ', ' + o; }).join('');
}

// ── Câu lệnh pod FGSDK trong Podfile (bản sao thuật toán của iosutils.ts bản 3.x — sửa thì sửa cả hai) ──
// Dòng MỞ câu (dòng comment không khớp vì phải bắt đầu bằng `pod`), kể cả dạng tay `pod 'FGSDK/MAX', …`.
var RE_POD_FGSDK = /^([ \t]*)pod[ \t]+(['"])FGSDK(?:\/[^'"]*)?\2/;
/** Bỏ comment `# …` cuối dòng Ruby (dấu # trong chuỗi giữ nguyên). */
function stripRubyComment(line) {
    var q = '';
    for (var i = 0; i < line.length; i++) {
        var c = line.charAt(i);
        if (q) { if (c === '\\') i++; else if (c === q) q = ''; }
        else if (c === "'" || c === '"') q = c;
        else if (c === '#') return line.slice(0, i);
    }
    return line;
}
/** Tách đối số theo dấu phẩy cấp ngoài cùng (phẩy trong [ ], { }, ( ) hay chuỗi không tách). */
function splitTopLevel(s) {
    var out = [], depth = 0, q = '', cur = '';
    for (var i = 0; i < s.length; i++) {
        var c = s.charAt(i);
        if (q) {
            cur += c;
            if (c === '\\' && i + 1 < s.length) cur += s.charAt(++i);
            else if (c === q) q = '';
            continue;
        }
        if (c === "'" || c === '"') q = c;
        else if ('([{'.indexOf(c) !== -1) depth++;
        else if (')]}'.indexOf(c) !== -1) depth--;
        if (c === ',' && depth === 0) { out.push(cur.trim()); cur = ''; continue; }
        cur += c;
    }
    if (cur.trim()) out.push(cur.trim());
    return out.filter(function (p) { return p !== ''; });
}
function podOptKey(p) {
    var m = /^:?["']?(\w+)["']?\s*(?:=>|:(?!:))/.exec(p);
    return m ? m[1] : null;
}
/** Tuỳ chọn game thêm vào câu pod FGSDK — bỏ :path / :subspecs (wire quyết) và chuỗi version (pod :path không dùng). */
function podOptions(statement) {
    var rest = statement.replace(/^\s*pod[ \t]+(['"])FGSDK(?:\/[^'"]*)?\1[ \t]*,?/, '');
    return splitTopLevel(rest).filter(function (p) {
        if (/^(['"])[^'"]*\1$/.test(p)) return false;
        var k = podOptKey(p);
        return k !== 'path' && k !== 'subspecs';
    });
}
/**
 * Câu lệnh pod FGSDK đang hoạt động: [{ first, last, indent, options, block }]. Ruby nối đối số xuống dòng dưới khi dòng
 * kết thúc bằng `,` hoặc `\` (dòng trống / chỉ comment ở giữa vẫn thuộc câu) ⇒ câu = dòng mở + dòng nối tiếp. block = khối
 * target gần nhất bao quanh (`target`/`abstract_target … do`; `do`/`def`/`if`… là khối thường thuộc target ngoài; `end` đóng).
 */
function podStatements(lines) {
    var out = [], stack = [], top = { id: 0 }, nextId = 1;
    for (var i = 0; i < lines.length; i++) {
        var code = stripRubyComment(lines[i]).trim();
        var m = RE_POD_FGSDK.exec(lines[i]);
        var owner = stack.length ? stack[stack.length - 1] : top;
        if (m) {
            var j = i, all = code, tail = code;
            while (/[,\\]$/.test(tail) && j + 1 < lines.length) {
                j++;
                var c = stripRubyComment(lines[j]).trim();
                if (!c) continue;
                all = all.replace(/\\$/, '') + ' ' + c;
                tail = c;
            }
            out.push({ first: i, last: j, indent: m[1], options: podOptions(all), block: owner.id });
            i = j;
            continue;
        }
        if (/^end\b/.test(code)) { stack.pop(); continue; }
        var isTarget = /^(?:abstract_)?target\b[\s(]*['"]/.test(code);
        if (/\bdo(\s*\|[^|]*\|)?$/.test(code) || /^(?:def|if|unless|case|while|until|begin|class|module)\b/.test(code)) {
            stack.push(isTarget ? { id: nextId++ } : owner);
        }
    }
    return out;
}
/**
 * Ghi lại mọi câu pod FGSDK: mỗi khối target giữ ĐÚNG 1 câu (câu đầu → dòng chuẩn, giữ thụt lề + tuỳ chọn game thêm của mọi
 * câu FGSDK trong khối; câu khác cùng khối bị gỡ cả dòng nối tiếp). Target khác (target test…) cũng được ghi lại cùng subspec,
 * không bị xoá. Dòng bị gỡ đi cùng dấu xuống dòng đứng trước nó — EOL của dòng còn lại giữ nguyên. seen = số câu tìm thấy.
 */
function rewriteFgsdkPods(src, subspecs) {
    var parts = src.split(/(\r?\n)/);
    var lines = parts.filter(function (_, k) { return k % 2 === 0; });
    var stmts = podStatements(lines);
    if (!stmts.length) return { out: src, seen: 0 };
    var groups = {}, order = [];
    stmts.forEach(function (s) {
        if (!groups[s.block]) { groups[s.block] = []; order.push(s.block); }
        groups[s.block].push(s);
    });
    var replace = {}, drop = {};
    order.forEach(function (b) {
        var g = groups[b], opts = [], keys = {};
        g.forEach(function (s) {
            s.options.forEach(function (o) {
                var k = podOptKey(o) || o;
                if (!keys[k]) { keys[k] = true; opts.push(o); }
            });
        });
        g.forEach(function (s, gi) {
            for (var l = s.first; l <= s.last; l++) if (gi > 0 || l > s.first) drop[l] = true;
        });
        replace[g[0].first] = g[0].indent + podLine(subspecs, opts).replace(/^[ \t]*/, '');
    });
    var out = [];
    for (var l = 0; l < lines.length; l++) {
        if (drop[l]) continue;
        if (out.length) out.push(parts[2 * l - 1]);
        out.push(Object.prototype.hasOwnProperty.call(replace, l) ? replace[l] : lines[l]);
    }
    return { out: out.join(''), seen: stmts.length };
}

function newPodfile(xcodeproj, target, subspecs) {
    return [
        '# Podfile — sinh boi wire-fgsdk-2x-ios.js (FGSDK, Cocos Creator 2.4).',
        '# Them pod khac thoai mai; giu nguyen cac dong/khoi co marker FGSDK.',
        "platform :ios, '" + IOS_MIN + "'",
        "project '" + xcodeproj + "'",
        "require_relative 'fgsdk/fgsdk_podhelper'   # FGSDK",
        MODULAR_LINE,
        '',
        "target '" + target + "' do",
        POD_BEGIN,
        podLine(subspecs),
        POD_END,
        'end',
        '',
        'post_install do |installer|',
        podHook('post_install', 'installer'),
        'end',
        '',
        'post_integrate do |installer|',
        podHook('post_integrate', 'installer'),
        'end',
        ''
    ].join('\n');
}

function patchPodfile(file, xcodeproj, target, subspecs, adapters) {
    var exists = fs.existsSync(file);
    var before = exists ? read(file) : null;
    var out = podfileText(before, xcodeproj, target, subspecs, adapters);
    var kept = applyAdapterPods(out, adapters || []).kept;
    if (kept.length) warn('Podfile da tu khai ' + kept.join(', ') + ' -> giu dong cua game (ban ghim FGSDK co the khac)');
    if (!exists) {
        fs.writeFileSync(file, out, 'utf-8');
        ok('Tao Podfile (target ' + target + ', pod FGSDK ' + subspecs.join('+') + ', iOS ' + IOS_MIN + ')');
        return;
    }
    if (/^\s*use_frameworks!/m.test(out)) {
        info('Podfile co use_frameworks! -> FGSDK van build static (podspec static_framework) nen config van vao app bundle');
    }
    if (save(file, out)) ok('Podfile (platform ' + IOS_MIN + ', pod FGSDK ' + subspecs.join('+') + ', post_install/post_integrate FGSDK)');
    else info('Podfile da wire truoc (khong doi)');
}

// ═══ Adapter MAX (Phase 25) ═══════════════════════════════════════════════════
// Danh mục = fg-max-adapters.json CẠNH script (sync-sdk rải từ master native/tools, = bản ghim Unity). Game chọn ở
// <root>/fgsdk-modules/max-adapters.json {"adapters": [id…]} (FGSDK Setup, mục Adapter MAX), chung Android + iOS. Pod adapter chỉ khi
// subspec MAX; có adapter mà không MAX ⇒ cảnh báo, bỏ qua. Adapter gma (google / googleadmanager) kéo GMA ⇒ Info.plist phải có app id.
// Dòng pod adapter ngay sau câu pod FGSDK, có dấu cuối dòng — bản sao thuật toán applyAdapterPods của adnetworks.ts (Cocos 3.x).
var MAX_ADAPTER_POD_MARK = '# FGSDK adapter MAX';
function maxAdapterCatalog() {
    try { return JSON.parse(read(path.join(__dirname, 'fg-max-adapters.json')).replace(/^\uFEFF/, '')).adapters || []; }
    catch (e) { return []; }
}
/** text = nội dung max-adapters.json (null = không có file) → { list, unknown, problem }. */
function maxAdapterSelection(text, catalog) {
    var o = { list: [], unknown: [], problem: '' };
    if (text === null || text === undefined) return o;
    var j;
    try { j = JSON.parse(String(text).replace(/^\uFEFF/, '')); } catch (e) { o.problem = 'JSON loi'; return o; }
    if (!j || typeof j !== 'object' || !Array.isArray(j.adapters)) { o.problem = 'khong co mang "adapters"'; return o; }
    var want = j.adapters.map(function (x) { return String(x == null ? '' : x).trim().toLowerCase(); }).filter(function (x) { return x; });
    o.list = catalog.filter(function (a) { return want.indexOf(a.id) !== -1; });
    want.forEach(function (x) {
        if (!catalog.some(function (a) { return a.id === x; }) && o.unknown.indexOf(x) === -1) o.unknown.push(x);
    });
    return o;
}
function adaptersPullGma(list) { return list.some(function (a) { return !!a.gma; }); }
/** Ghi lại dòng pod adapter (gỡ dòng có dấu cũ, thêm sau câu pod FGSDK đầu tiên). Pod game tự khai thì giữ (kept). */
function applyAdapterPods(src, list) {
    var parts = src.split(/(\r?\n)/);
    var lines = parts.filter(function (_, k) { return k % 2 === 0; });
    var eols = parts.filter(function (_, k) { return k % 2 === 1; });
    var eol = eols[0] || '\n';
    var keep = [], keepEols = [];
    lines.forEach(function (l, i) {
        if (/^[ \t]*pod[ \t]+['"][^'"]+['"].*#[ \t]*FGSDK adapter MAX\b.*$/.test(l)) return;
        keep.push(l);
        if (i < eols.length) keepEols.push(eols[i]);
    });
    var active = {};
    keep.forEach(function (l) {
        var m = /^[ \t]*pod[ \t]+(['"])([^'"]+)\1/.exec(l.replace(/^\s*#.*$/, ''));
        if (m) active[m[2]] = true;
    });
    var at = -1;
    for (var i = 0; i < keep.length; i++) if (/^[ \t]*pod[ \t]+(['"])FGSDK(?:\/[^'"]*)?\1/.test(keep[i])) { at = i; break; }
    var added = [], kept = [], ins = [];
    if (at !== -1) {
        var indent = /^([ \t]*)/.exec(keep[at])[1];
        list.forEach(function (a) {
            if (active[a.iosPod]) { kept.push(a.iosPod); return; }
            ins.push(indent + "pod '" + a.iosPod + "', '" + a.iosVersion + "'  " + MAX_ADAPTER_POD_MARK);
            added.push(a.iosPod);
        });
    }
    var outL = at === -1 ? keep : keep.slice(0, at + 1).concat(ins, keep.slice(at + 1));
    var outE = at === -1 ? keepEols : keepEols.slice(0, at).concat(ins.map(function () { return eol; }), keepEols.slice(at));
    var out = '';
    outL.forEach(function (l, k) { out += l; if (k < outE.length) out += outE[k]; });
    return { content: out, added: added, kept: kept, anchor: at !== -1 };
}

/** Nội dung Podfile sau khi vá (src null = tạo mới). Thuần — test được không cần file. adapters = pod adapter MAX (đã lọc theo MAX). */
function podfileText(src, xcodeproj, target, subspecs, adapters) {
    if (src === null || src === undefined) return applyAdapterPods(newPodfile(xcodeproj, target, subspecs), adapters || []).content;
    var out = src;

    // platform :ios >= IOS_MIN
    var reActive = /^([ \t]*)platform :ios, *['"]([0-9.]+)['"].*$/m;
    var reCommented = /^[ \t]*#[ \t]*platform :ios, *['"][0-9.]+['"].*$/m;
    var mA = reActive.exec(out);
    if (mA) {
        if (parseFloat(mA[2]) < parseFloat(IOS_MIN)) out = out.replace(reActive, mA[1] + "platform :ios, '" + IOS_MIN + "'");
    } else if (reCommented.test(out)) {
        out = out.replace(reCommented, "platform :ios, '" + IOS_MIN + "'");
    } else {
        out = "platform :ios, '" + IOS_MIN + "'\n" + out;
    }

    // helper Ruby — sau dòng platform
    if (out.indexOf('fgsdk/fgsdk_podhelper') === -1) {
        var mP = reActive.exec(out);
        var line = "require_relative 'fgsdk/fgsdk_podhelper'   # FGSDK";
        if (mP) out = out.slice(0, mP.index + mP[0].length) + '\n' + line + out.slice(mP.index + mP[0].length);
        else out = line + '\n' + out;
    }

    // use_modular_headers! (cấp Podfile, ngay sau helper) — xem MODULAR_LINE
    if (needsModularHeaders(out)) {
        var mH0 = /^.*fgsdk\/fgsdk_podhelper.*$/m.exec(out);
        if (mH0) out = out.slice(0, mH0.index + mH0[0].length) + '\n' + MODULAR_LINE + out.slice(mH0.index + mH0[0].length);
        else out = MODULAR_LINE + '\n' + out;
    }

    // pod 'FGSDK' — có rồi thì thay CẢ câu (kể cả dòng nối tiếp) bằng dòng chuẩn (:subspecs theo providers.ios lần này; dòng
    // cũ không :subspecs = đủ 3), giữ tuỳ chọn game thêm; câu FGSDK thừa cùng khối target bị gỡ.
    var pods = rewriteFgsdkPods(out, subspecs);
    out = pods.out;
    if (!pods.seen) {
        var podBlock = POD_BEGIN + '\n' + podLine(subspecs) + '\n' + POD_END;
        var reTarget = new RegExp("^[ \\t]*target\\s+['\"]" + escapeRe(target) + "['\"]\\s+do[^\\n]*$", 'm');
        var mT = reTarget.exec(out);
        if (mT) {
            var at = mT.index + mT[0].length;
            out = out.slice(0, at) + '\n' + podBlock + out.slice(at);
        } else {
            out = out.replace(/\s*$/, '\n') + "\ntarget '" + target + "' do\n" + podBlock + '\nend\n';
        }
    }

    // post_install / post_integrate — CocoaPods chỉ nhận MỘT block mỗi loại (khai lần 2 là đè lần 1)
    // → có sẵn thì chèn VÀO TRONG, chưa có mới thêm block mới.
    ['post_install', 'post_integrate'].forEach(function (kind) {
        var fn = kind === 'post_install' ? 'fgsdk_post_install' : 'fgsdk_post_integrate';
        if (out.indexOf(fn + '(') !== -1) return;
        var reHook = new RegExp('^[ \\t]*' + kind + '\\s+do\\s+\\|([A-Za-z_][A-Za-z0-9_]*)\\|[ \\t]*$', 'm');
        var mH = reHook.exec(out);
        if (mH) {
            var at2 = mH.index + mH[0].length;
            out = out.slice(0, at2) + '\n' + podHook(kind, mH[1]) + out.slice(at2);
        } else {
            out = out.replace(/\s*$/, '\n') + '\n' + kind + ' do |installer|\n' + podHook(kind, 'installer') + '\nend\n';
        }
    });
    return applyAdapterPods(out, adapters || []).content;
}

// ═══ pod install / pod update ═════════════════════════════════════════════════
// CocoaPods (Ruby) crash "Unicode Normalization not appropriate for ASCII-8BIT" khi locale HIỆU LỰC không phải UTF-8
// (gặp thật ở 1.0.23). Locale hiệu lực theo POSIX: LC_ALL > LC_CTYPE > LANG (rỗng = chưa đặt) → không UTF-8 thì đặt
// CẢ LANG lẫn LC_ALL (LC_ALL đè luôn LC_CTYPE đang sai). Lệnh in ra cho dev kèm sẵn cùng tiền tố.
var POD_ENV_PREFIX = 'LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8';
function podEnvFor(env) {
    var e = Object.assign({}, env);
    if (!/UTF-?8/i.test(e.LC_ALL || e.LC_CTYPE || e.LANG || '')) {
        e.LANG = 'en_US.UTF-8';
        e.LC_ALL = 'en_US.UTF-8';
    }
    return e;
}

// Mọi `s.dependency 'Ten', 'rang buoc'[, …]` của FGSDK.podspec — đọc từ podspec, không viết cứng tên/bản. Pod ở gốc
// luôn tính; pod trong `s.subspec 'X' do … end` chỉ tính khi X nằm trong `subspecs` (null = mọi subspec) — bỏ MAX thì
// AppLovinSDK khoá bản cũ trong Podfile.lock không còn là lý do `pod update` (pod install tự gỡ nó).
function podspecDeps(podspec, subspecs) {
    var out = [], cur = null, curIndent = -1;
    String(podspec || '').split(/\r?\n/).forEach(function (line) {
        var mS = /^([ \t]*)s\.subspec\s+(['"])([^'"]+)\2/.exec(line);
        if (mS) { cur = mS[3]; curIndent = mS[1].length; return; }
        var mE = /^([ \t]*)end\b/.exec(line);
        if (cur !== null && mE && mE[1].length === curIndent) { cur = null; return; }
        var m = /^[ \t]*s\.dependency\s+(['"])([^'"]+)\1([^\n#]*)/.exec(line);
        if (!m || (cur !== null && subspecs && subspecs.indexOf(cur) === -1)) return;
        var reqs = [], rq = /(['"])([^'"]*)\1/g, r;
        while ((r = rq.exec(m[3])) !== null) if (r[2].trim()) reqs.push(r[2].trim());
        out.push({ name: m[2], reqs: reqs });
    });
    return out;
}
// Bản đang khoá trong Podfile.lock: dòng cấp 1 của mục PODS (`  - AppLovinSDK (13.6.2)` / `  - "A/B (1.0)":`), không phải
// dòng phụ thuộc thụt sâu hơn (`    - AppLovinSDK (= 12.6.0)`).
function lockedPods(lock) {
    var out = {}, inPods = false;
    String(lock || '').split(/\r?\n/).forEach(function (line) {
        if (/^\S/.test(line)) inPods = /^PODS:\s*$/.test(line);
        if (!inPods) return;
        var m = /^ {2}- "?([^\s"(]+) \(([^)\s]+)\)"?:?\s*$/.exec(line);
        if (m && out[m[1]] === undefined) out[m[1]] = m[2];
    });
    return out;
}
function cmpVer(a, b) {
    var pa = String(a).split('.'), pb = String(b).split('.');
    for (var i = 0; i < Math.max(pa.length, pb.length); i++) {
        var x = pa[i] === undefined ? '0' : pa[i], y = pb[i] === undefined ? '0' : pb[i];
        if (/^\d+$/.test(x) && /^\d+$/.test(y)) {
            var d = parseInt(x, 10) - parseInt(y, 10);
            if (d) return d < 0 ? -1 : 1;
        } else if (x !== y) return x < y ? -1 : 1;
    }
    return 0;
}
// Ràng buộc kiểu CocoaPods/RubyGems: `x` / `= x` (đúng bản), `~> x.y` (>= x.y, < x+1), `~> x.y.z` (>= x.y.z, < x.y+1),
// >=, >, <=, <, !=.
function versionSatisfies(ver, req) {
    var m = /^(~>|>=|<=|!=|>|<|=)?\s*(\S+)$/.exec(String(req).trim());
    if (!m) return true;
    var op = m[1] || '=', base = m[2], c = cmpVer(ver, base);
    if (op === '=') return c === 0;
    if (op === '!=') return c !== 0;
    if (op === '>') return c > 0;
    if (op === '>=') return c >= 0;
    if (op === '<') return c < 0;
    if (op === '<=') return c <= 0;
    var segs = base.split('.');
    if (segs.length > 1) segs.pop();
    segs[segs.length - 1] = String(parseInt(segs[segs.length - 1], 10) + 1);
    return c >= 0 && cmpVer(ver, segs.join('.')) < 0;
}
// Pod Podfile.lock khoá ở bản KHÔNG thoả podspec (pod chưa có trong lock thì pod install tự thêm — không tính).
function podPinMismatches(lock, podspec, subspecs) {
    var locked = lockedPods(lock);
    return podspecDeps(podspec, subspecs).filter(function (d) {
        return d.reqs.length && locked[d.name] !== undefined &&
            !d.reqs.every(function (r) { return versionSatisfies(locked[d.name], r); });
    }).map(function (d) { return { name: d.name, locked: locked[d.name], req: d.reqs.join(', ') }; });
}
// Nâng 1.0.x → 4.1.0: Podfile.lock của game khoá AppLovinSDK 12.6.0 (1.0.24) / 13.x (1.0.23), Firebase / GMA / UMP theo
// bản kéo về lúc đó — podspec nay ghim đúng Unity 4.1.0. `pod install` chỉ mở khoá dev pod vừa đổi (FGSDK), pod
// third-party lệch vẫn bị khoá → dừng "In snapshot (Podfile.lock)" — mà bước 1 đã thay fgsdk/FGSDK nên Pods project cũ
// trỏ vào file đã xoá, KHÔNG được để pod hỏng. Lệch → `pod update <đúng các pod lệch>` (cách CocoaPods chỉ), pod khác
// của game giữ nguyên bản khoá.
function podPlan(lock, podspec, subspecs) {
    var bad = podPinMismatches(lock, podspec, subspecs);
    if (bad.length) {
        var names = bad.map(function (b) { return b.name; });
        return {
            args: ['update'].concat(names),
            cmd: POD_ENV_PREFIX + ' pod update ' + names.join(' '),
            reason: 'Podfile.lock dang khoa ' + bad.map(function (b) { return b.name + ' ' + b.locked + ' (podspec: ' + b.req + ')'; }).join(', ') +
                ' -> chay pod update ' + names.join(' ') + ' (pod install se dung o "In snapshot (Podfile.lock)")'
        };
    }
    return { args: ['install'], cmd: POD_ENV_PREFIX + ' pod install', reason: '' };
}

// ═══ fgsdk-config/ + wrapper JS (gói cài bằng git) ════════════════════════════
/** Gói cài bằng git có runtime/ trong fgsdk-native/ → chép wrapper vào assets/Script/fgsdk (installer làm việc này ở bản cũ). */
function syncRuntime(nativeDir, root) {
    var src = path.join(nativeDir, 'runtime');
    if (!fs.existsSync(path.join(src, 'fgsdk.js'))) return;
    var dst = path.join(root, 'assets', 'Script', 'fgsdk');
    ['fgsdk.js', 'fgsdk.d.ts'].forEach(function (f) {
        var s = path.join(src, f), d = path.join(dst, f);
        if (!fs.existsSync(s)) return;
        if (fs.existsSync(d) && fs.readFileSync(s).equals(fs.readFileSync(d))) return;
        fs.mkdirSync(dst, { recursive: true });
        fs.copyFileSync(s, d);
        ok(f + ' -> assets/Script/fgsdk/');
    });
}

/**
 * <root>/fgsdk-config/ → assets/resources (thay Fetch Config bằng API key). Đọc bằng fg-local-config.js (dùng chung 3
 * engine) — cùng luật với bước gắn Android (wire-fgsdk-2x.ps1). iOS không cần keystore.
 */
function importLocalConfig(root) {
    var L;
    try { L = require(path.join(__dirname, 'fg-local-config.js')); } catch (e) { warn('Khong load duoc fg-local-config.js: ' + e.message); return; }
    var ensured = L.ensureConfigDir(root);
    if (ensured.created) ok('Tao ' + L.CONFIG_DIR + '/ -- chep bo file config tai tu web tool vao day roi chay lai.');
    if (ensured.gitignore) ok('+ /' + L.CONFIG_DIR + '/ vao .gitignore');
    var r = L.readLocalBundle(root);
    if (!r) { info(L.CONFIG_DIR + '/ chua co file config -> dung config dang co trong assets/resources/.'); return; }
    r.log.forEach(function (l) { warn(l); });
    var res = path.join(root, 'assets', 'resources');
    fs.mkdirSync(res, { recursive: true });
    function put(name, data) {
        var p = path.join(res, name);
        if (fs.existsSync(p) && fs.readFileSync(p).equals(data)) return;
        fs.writeFileSync(p, data);
        ok(L.CONFIG_DIR + '/' + name + ' -> assets/resources/');
    }
    var f = r.bundle.files;
    if (f.mainConfig) put('fg_main_config.json', Buffer.from(JSON.stringify(f.mainConfig.json, null, 2), 'utf8'));
    if (f.adsConfig) put('fg_ads_config.json', Buffer.from(JSON.stringify(f.adsConfig.json, null, 2), 'utf8'));
    if (f.googleServices && f.googleServices.android) put('google-services.json', Buffer.from(f.googleServices.android.contentBase64, 'base64'));
    if (f.googleServices && f.googleServices.ios) put('GoogleService-Info.plist', Buffer.from(f.googleServices.ios.contentBase64, 'base64'));
    if (r.iapPacks !== undefined) put('iap_packs.json', Buffer.from(JSON.stringify(r.iapPacks, null, 2), 'utf8'));
    if (r.missing.indexOf('fg_ads_config.json') >= 0) warn(L.CONFIG_DIR + '/ thieu fg_ads_config.json -> game KHONG co quang cao (web tool: Main Config v4.x.x -> Save roi tai lai).');
}

// ═══ main ═════════════════════════════════════════════════════════════════════
function main() {
    var args = parseArgs(process.argv);
    var nativeDir = path.resolve(__dirname, '..');                    // <root>/fgsdk-native
    var root = path.resolve(args.project || path.resolve(nativeDir, '..'));

    // ── 0. đầu vào ────────────────────────────────────────────────────────────
    if (!fs.existsSync(path.join(root, 'assets'))) fail('Khong thay "assets" o ' + root + ' -- chay tu ROOT project Cocos 2.4 (hoac --project <root>).');
    var podSrc = path.join(nativeDir, 'ios');
    if (!fs.existsSync(path.join(podSrc, 'FGSDK', 'FGSDKIOS.mm'))) fail('Khong thay ' + path.join(podSrc, 'FGSDK') + ' -- cai lai SDK (install-fgsdk-cocos2x).');
    syncRuntime(nativeDir, root);
    importLocalConfig(root);

    var iosProj = args.iosProj ? path.resolve(args.iosProj) : null;
    if (!iosProj) {
        var found = findDirs(path.join(root, 'build'), 'proj.ios_mac', 6);
        if (!found.length) fail('Khong thay proj.ios_mac trong build/ -- Cocos: Build -> iOS lan dau truoc da.');
        // Nhiều bản (jsb-link + jsb-default) → lấy cái vừa build gần nhất.
        found.sort(function (a, b) { return fs.statSync(b).mtimeMs - fs.statSync(a).mtimeMs; });
        iosProj = found[0];
        if (found.length > 1) info('Co ' + found.length + ' proj.ios_mac -> dung ban moi nhat (doi bang --ios-proj)');
    }
    info('proj.ios_mac: ' + iosProj);

    var xcodeproj = fs.readdirSync(iosProj).filter(function (f) { return /\.xcodeproj$/.test(f) && f !== 'Pods.xcodeproj'; })[0];
    if (!xcodeproj) fail('Khong thay *.xcodeproj trong ' + iosProj);
    var pbxPath = path.join(iosProj, xcodeproj, 'project.pbxproj');
    var pbx = fs.existsSync(pbxPath) ? read(pbxPath) : '';
    var target = args.target || pickTarget(appTargets(pbx));
    if (!target) fail('Khong xac dinh duoc target iOS trong ' + xcodeproj + ' -- chay lai voi --target <Ten-mobile>.');
    info('xcodeproj: ' + xcodeproj + '  |  target: ' + target);

    var cfgPath = path.join(root, 'assets', 'resources', 'fg_main_config.json');
    var cfg = null;
    if (fs.existsSync(cfgPath)) {
        // Bỏ BOM như file ads: main v1 mang google_admob_app_id — đọc hỏng là coi config thiếu id ⇒ ghi id thử.
        try { cfg = JSON.parse(read(cfgPath).replace(/^\uFEFF/, '')); } catch (e) { warn('fg_main_config.json loi JSON (' + e.message + ')'); }
    }
    var adsPath = path.join(root, 'assets', 'resources', 'fg_ads_config.json');
    var adsCfg = null, adsRaw = fs.existsSync(adsPath) ? read(adsPath) : null;
    if (adsRaw !== null) {
        try { adsCfg = JSON.parse(adsRaw.replace(/^﻿/, '')); } catch (e) { warn('fg_ads_config.json loi JSON (' + e.message + ') -> SDK KHONG co ads'); }
    }
    // Mạng quảng cáo theo providers.ios → subspec pod FGSDK + AdMob app id (Phase 21).
    var nets = adNetworks(adsRaw, 'ios');
    var subspecs = iosSubspecs(nets);
    if (nets.full) {
        console.log('[wire-ios] ################################################################');
        console.log('[wire-ios] #  ' + nets.why + ' -> pod FGSDK kem DU AppLovin MAX + Google Mobile Ads.');
        console.log('[wire-ios] #  App nang hon va phai khai SDK quang cao tren App Store.');
        console.log('[wire-ios] ################################################################');
        warn('Kem DU MAX + AdMob vi ' + nets.why.replace(/^KEM DU vi /, '') + '. Chep fg_ads_config.json vao fgsdk-config roi wire lai de chi kem mang can dung.');
    }
    info(adNetworksLine(nets, subspecs));
    // Adapter MAX (Phase 25): pod adapter chỉ khi subspec MAX.
    var adSelPath = path.join(root, 'fgsdk-modules', 'max-adapters.json');
    var adSel = maxAdapterSelection(fs.existsSync(adSelPath) ? read(adSelPath) : null, maxAdapterCatalog());
    if (adSel.problem) warn('fgsdk-modules/max-adapters.json ' + adSel.problem + ' -> khong kem adapter MAX nao');
    if (adSel.unknown.length) warn('Adapter MAX: bo id la ' + adSel.unknown.join(', '));
    var adapters = subspecs.indexOf('MAX') !== -1 ? adSel.list : [];
    var adIds = adSel.list.map(function (a) { return a.id; }).join(', ');
    if (adSel.list.length && !adapters.length) warn('Co adapter MAX (' + adIds + ') nhung providers.ios khong co max -> bo qua adapter.');
    else if (adapters.length) info('Adapter MAX iOS: ' + adapters.map(function (a) { return a.id + ' ' + a.iosVersion; }).join(', '));
    var cfgV2 = !!cfg && cfg.configVersion === 2;
    if (cfg && !cfgV2) warn('fg_main_config.json la config v1 (SDK 3.2.6) -- SDK van doc duoc, nen bat v4 tren web tool roi fetch lai.');
    var flags = { testAds: !!args.testAds, noLog: !args.keepSdkLog };
    info('Co build: FG_TEST_ADS=' + (flags.testAds ? 'ON' : 'off') + ', DISABLE_SDK_DEBUGGER=' + (flags.noLog ? 'ON (tat log)' : 'off (giu log)'));
    if (flags.testAds) {
        console.log('[wire-ios] ################################################################');
        console.log('[wire-ios] #  FG_TEST_ADS = ON -- moi ad unit AdMob la TEST ID cua Google.');
        console.log('[wire-ios] #  App id + MAX giu nguyen. Chay lai KHONG co --test-ads truoc khi build phat hanh.');
        console.log('[wire-ios] ################################################################');
    }

    // ── 1. pod FGSDK → proj.ios_mac/fgsdk/ (xoá bản cũ trước: file SDK đã bỏ không được sót lại) ──
    var podDst = path.join(iosProj, 'fgsdk');
    rmrf(path.join(podDst, 'FGSDK'));
    rmrf(path.join(podDst, 'Bridge2x'));
    copyDir(path.join(podSrc, 'FGSDK'), path.join(podDst, 'FGSDK'));
    copyDir(path.join(podSrc, 'Bridge2x'), path.join(podDst, 'Bridge2x'));
    ['FGSDK.podspec', 'fgsdk_podhelper.rb'].forEach(function (f) {
        fs.copyFileSync(path.join(podSrc, f), path.join(podDst, f));
    });
    ok('Chep pod FGSDK (SDK + FGBridge2x + podspec + podhelper) -> proj.ios_mac/fgsdk/');

    // ── 2. config → fgsdk/config/ (pod resources → app bundle) ───────────────
    // File game ĐÃ tự thêm vào target Xcode thì không chép nữa: hai nơi cùng chép một tên vào bundle
    // là Xcode báo "Multiple commands produce".
    var cfgDst = path.join(podDst, 'config');
    fs.mkdirSync(cfgDst, { recursive: true });
    CONFIG_FILES.forEach(function (n) {
        var dst = path.join(cfgDst, n);
        if (pbx.indexOf('/* ' + n + ' in Resources */') !== -1) {
            if (fs.existsSync(dst)) fs.unlinkSync(dst);
            info(n + ' da co trong target Xcode cua game -> dung ban do, khong chep');
            return;
        }
        var src = [path.join(root, 'assets', 'resources', n), path.join(root, n)].filter(fs.existsSync)[0];
        if (src) { fs.copyFileSync(src, dst); ok('Config ' + n + ' -> fgsdk/config/'); return; }
        if (fs.existsSync(dst)) fs.unlinkSync(dst);   // nguồn đã xoá → không để bản cũ lọt vào app
        if (n === 'fg_main_config.json') warn('Thieu assets/resources/fg_main_config.json -> SDK se KHONG init. Chep bo file config vao fgsdk-config roi wire lai.');
        else if (n === 'fg_ads_config.json') {
            // QD2: main v1 + không có file ads → SDK dựng ads từ main v1; main v2 thì thiếu file = không có ads.
            if (cfgV2) warn('Thieu assets/resources/fg_ads_config.json -> ban build KHONG co ads. Chep fg_ads_config.json vao fgsdk-config (app o v4) roi wire lai.');
            else if (cfg) info('Khong co fg_ads_config.json -> SDK dung ads tu fg_main_config v1 (QD2)');
        }
        else if (n === 'iap_packs.json') warn('Thieu assets/resources/iap_packs.json -> IAP init false.');
        else warn('Thieu GoogleService-Info.plist (assets/resources hoac root) -> Firebase KHONG init. Chep GoogleService-Info.plist vao fgsdk-config roi wire lai.');
    });

    // ── 3. Info.plist ─────────────────────────────────────────────────────────
    var plistPath = path.join(iosProj, 'ios', 'Info.plist');
    if (!fs.existsSync(plistPath)) plistPath = findFile(iosProj, 'Info.plist', ['Pods', 'fgsdk', 'mac', 'build']);
    if (!plistPath) warn('Khong thay ios/Info.plist -> bo qua patch plist (ca co build)');
    else { info('Info.plist: ' + plistPath); patchInfoPlist(plistPath, cfg, adsCfg, flags, subspecs.indexOf('AdMob') !== -1 || adaptersPullGma(adapters)); }

    // ── 4. AppController.mm ───────────────────────────────────────────────────
    var appCtl = path.join(iosProj, 'ios', 'AppController.mm');
    if (!fs.existsSync(appCtl)) appCtl = findFile(iosProj, 'AppController.mm', ['Pods', 'fgsdk', 'mac', 'build']);
    if (!appCtl) warn('Khong thay AppController.mm -> goi [FGBridge2x installWithEvaluator:] tay (README §4)');
    else patchAppController(appCtl);

    // ── 5. Podfile ────────────────────────────────────────────────────────────
    patchPodfile(path.join(iosProj, 'Podfile'), xcodeproj, target, subspecs, adapters);

    // ── 6. pod install — hoặc pod update <pod lệch> khi Podfile.lock khoá lệch bản ghim (xem podPlan) ──
    var podEnv = podEnvFor(process.env);
    var lockPath = path.join(iosProj, 'Podfile.lock');
    var plan = podPlan(fs.existsSync(lockPath) ? read(lockPath) : '', read(path.join(podDst, 'FGSDK.podspec')), subspecs);
    var POD_CMD = plan.cmd;
    var podStep = 'pod ' + plan.args.join(' ');
    if (plan.reason) info(plan.reason);
    var podRan = false;
    if (args.noPod) {
        info('--no-pod: bo qua ' + podStep);
    } else if (process.platform !== 'darwin') {
        warn('Khong phai macOS -> bo qua ' + podStep + ' (chay tren Mac: cd proj.ios_mac && ' + POD_CMD + ')');
    } else if (cp.spawnSync('pod', ['--version'], { stdio: 'ignore', env: podEnv }).status !== 0) {
        warn('Khong thay CocoaPods (lenh pod) -> cai: sudo gem install cocoapods, roi: cd "' + iosProj + '" && ' + POD_CMD);
    } else {
        info(podStep + ' ... (lan dau tai Firebase/AppLovin/AdMob/AppsFlyer mat vai phut)');
        var r = cp.spawnSync('pod', plan.args, { cwd: iosProj, stdio: 'inherit', env: podEnv });
        if (r.status === 0) { podRan = true; ok(podStep); }
        else if (plan.args[0] === 'update') warn(podStep + ' loi -> thu lai: cd "' + iosProj + '" && ' + POD_CMD + ' --repo-update' +
            ' (van bao "In snapshot (Podfile.lock)" cho pod khac thi them ten pod do vao lenh pod update)');
        else warn('pod install loi -> thu: cd "' + iosProj + '" && ' + POD_CMD + ' --repo-update' +
            ' (loi "In snapshot (Podfile.lock): <Ten pod>" thi: ' + POD_ENV_PREFIX + ' pod update <Ten pod>)');
    }

    // ── 7. BUILD INFO (hỏng thì cảnh báo, không chặn wire) ───────────────────
    try {
        var biJs = path.join(__dirname, 'fg-build-info.js');
        if (fs.existsSync(biJs)) {
            var pkgVer = '';
            var rt = path.join(root, 'assets', 'Script', 'fgsdk', 'fgsdk.js');
            if (fs.existsSync(rt)) {
                var mv = /FGSDK_COCOS_VERSION\s*=\s*["']([^"']+)["']/.exec(read(rt));
                if (mv) pkgVer = 'funtap-global-sdk-cocos2x ' + mv[1];
            }
            var res = require(biJs).generate({
                project: root, engine: 'cocos2x', platform: 'ios',
                podlock: path.join(iosProj, 'Podfile.lock'),
                plist: plistPath || '', pbxproj: pbxPath,
                out: iosProj, pkgVersion: pkgVer,
                testAds: flags.testAds, disableSdkDebugger: flags.noLog
            });
            ok('BUILD INFO -> ' + path.relative(root, res.path));
        }
    } catch (e) { warn('BUILD INFO loi (bo qua): ' + e.message); }

    // ── tổng kết ──────────────────────────────────────────────────────────────
    var ws = xcodeproj.replace(/\.xcodeproj$/, '.xcworkspace');
    console.log('');
    console.log('============================================================');
    console.log('[wire-ios] XONG. Da lam:');
    did.forEach(function (d) { console.log('   + ' + d); });
    if (warns.length) {
        console.log('[wire-ios] CAN KIEM TAY:');
        warns.forEach(function (w) { console.log('   ! ' + w); });
    }
    console.log('[wire-ios] Backup file goc: *.fgsdkbak (canh file da sua).');
    console.log('[wire-ios] Co build: FG_TEST_ADS=' + (flags.testAds ? 'ON' : 'off') +
        ' | log SDK=' + (flags.noLog ? 'TAT (DISABLE_SDK_DEBUGGER)' : 'BAT'));
    if (flags.noLog) console.log('[wire-ios] Can doc log SDK khi debug: chay lai voi --keep-sdk-log');
    if (flags.testAds) console.log('[wire-ios] !! FG_TEST_ADS DANG BAT -- chay lai KHONG co --test-ads truoc khi build phat hanh.');
    console.log('[wire-ios] ' + adNetworksLine(nets, subspecs));
    console.log('[wire-ios] Doi providers.ios / admobAppId.ios: thay file trong fgsdk-config, chay lai script nay (pod install lai) roi build lai.');
    if (!podRan) console.log('[wire-ios] Con thieu: cd "' + iosProj + '" && ' + POD_CMD);
    console.log('[wire-ios] Mo  ' + path.join(iosProj, ws) + '  (KHONG mo .xcodeproj nua) roi build target ' + target + '.');
    console.log('============================================================');
}

module.exports = {
    adNetworks: adNetworks, iosSubspecs: iosSubspecs, adNetworksLine: adNetworksLine,
    admobPlistPlan: admobPlistPlan, applyAdmobAppId: applyAdmobAppId, TEST_ADMOB_APP_ID_IOS: TEST_ADMOB_APP_ID_IOS,
    appIdKind: appIdKind, OLD_PLACEHOLDER_ID: OLD_PLACEHOLDER_ID, podOptions: podOptions, rewriteFgsdkPods: rewriteFgsdkPods,
    podLine: podLine, podfileText: podfileText, podspecDeps: podspecDeps, podPinMismatches: podPinMismatches, podPlan: podPlan,
    plistParse: plistParse, plistBuild: plistBuild,
    maxAdapterCatalog: maxAdapterCatalog, maxAdapterSelection: maxAdapterSelection, adaptersPullGma: adaptersPullGma,
    applyAdapterPods: applyAdapterPods, MAX_ADAPTER_POD_MARK: MAX_ADAPTER_POD_MARK
};
if (require.main === module) main();
