// KHÔNG thêm shebang (#!): worker build của Cocos 3.x require file này qua wrapper riêng, dòng #! thành lỗi cú pháp.
/*
 * fg-build-defaults.js — các thiết lập build mà Unity 4.1.0 TỰ ÁP lúc build app, dùng chung cho 3 engine:
 *   Cocos 3.x  (extension: plugins/tools/)   Cocos 2.x (fgsdk-native/tools/)   Flutter (funtap_global_sdk/tools/)
 * MASTER nằm ở native/tools/ — `node tools/sync-sdk.js` rải 3 bản copy; `--check` chặn lệch và khoá danh
 * sách SKAdNetwork (sha256). Sửa ở master, KHÔNG sửa bản copy.
 *
 * Nguồn (tag 4.1.0, Packages/com.funtap.global.sdk/):
 *   - Public/Editor/FGIOSPostProcessBuild.cs — Info.plist + Xcode project (PostProcessBuild(int.MaxValue)).
 *   - Analytics/Editor/FGSetupConfig.cs — đặt setting cho plugin AppLovin/GMA; plugin AppLovin của project mẫu
 *     (Assets/MaxSdk/.../AppLovinPostProcessAndroid.cs) từ đó ghi 2 cờ OPTIMIZE_* vào manifest Android.
 * Bảng đầy đủ + phần cố ý KHÔNG port: .claude/wiki/sources/impl-4.1.0/AG7b-buildpost.md §4.
 *
 * Node thuần (không npm install) — bản 2.x/Flutter chạy bằng node trơn trên máy dev game.
 *   node fg-build-defaults.js --print     # in tóm tắt (kiểm nhanh bản copy đang dùng)
 */
'use strict';

var UNITY_TAG = '4.1.0';

// iOS tối thiểu cho Podfile / pod / target app. Firebase 12.10.0 (ghim = Unity, QD13) khai minTargetSdk="15.0"
// (Unity: Assets/Firebase/Editor/AnalyticsDependencies.xml) — Podfile thấp hơn thì `pod install` dừng với
// "required a higher minimum deployment target". Project mẫu Unity 4.1.0 cũng để iOSTargetOSVersionString 15.0.
var IOS_MIN = '15.0';

// U:FGIOSPostProcessBuild.cs:239-393 — 152 ID, VERBATIM thứ tự Unity. Ở Unity đây là lưới an toàn bên cạnh
// phần plugin MAX (tải động) + GMA (XML) tự thêm; port không có 2 plugin đó nên đây là nguồn duy nhất
// (50 ID của GoogleMobileAdsSKAdNetworkItems.xml @4.1.0 đều nằm trong 152 ID này).
var SKADNETWORK_IDS = [
    '22mmun2rn5.skadnetwork', '238da6jt44.skadnetwork', '24t9a8vw3c.skadnetwork', '24zw6aqk47.skadnetwork',
    '252b5q8x7y.skadnetwork', '275upjj5gd.skadnetwork', '294l99pt4k.skadnetwork', '2fnua5tdw4.skadnetwork',
    '2u9pt9hc89.skadnetwork', '32z4fx6l9h.skadnetwork', '3l6bd9hu43.skadnetwork', '3qcr597p9d.skadnetwork',
    '3qy4746246.skadnetwork', '3rd42ekr43.skadnetwork', '3sh42y64q3.skadnetwork', '424m5254lk.skadnetwork',
    '4468km3ulz.skadnetwork', '44jx6755aq.skadnetwork', '44n7hlldy6.skadnetwork', '47vhws6wlr.skadnetwork',
    '488r3q3dtq.skadnetwork', '4dzt52r2t5.skadnetwork', '4fzdc2evr5.skadnetwork', '4mn522wn87.skadnetwork',
    '4pfyvq9l8r.skadnetwork', '4w7y6s5ca2.skadnetwork', '523jb4fst2.skadnetwork', '52fl2v3hgk.skadnetwork',
    '54nzkqm89y.skadnetwork', '578prtvx9j.skadnetwork', '5a6flpkh64.skadnetwork', '5l3tpt7t6e.skadnetwork',
    '5lm9lj6jb7.skadnetwork', '5tjdwbrq8w.skadnetwork', '6964rsfnh4.skadnetwork', '6g9af3uyq4.skadnetwork',
    '6p4ks3rnbw.skadnetwork', '6v7lgmsu45.skadnetwork', '6xzpu9s2p8.skadnetwork', '737z793b9f.skadnetwork',
    '74b6s63p6l.skadnetwork', '79pbpufp6p.skadnetwork', '7fmhfwg9en.skadnetwork', '7rz58n8ntl.skadnetwork',
    '7ug5zh24hu.skadnetwork', '84993kbrcf.skadnetwork', '89z7zv988g.skadnetwork', '8c4e2ghe7u.skadnetwork',
    '8m87ys6875.skadnetwork', '8r8llnkz5a.skadnetwork', '8s468mfl3y.skadnetwork', '97r2b46745.skadnetwork',
    '9b89h5y424.skadnetwork', '9nlqeag3gk.skadnetwork', '9rd848q2bz.skadnetwork', '9t245vhmpl.skadnetwork',
    '9vvzujtq5s.skadnetwork', '9yg77x724h.skadnetwork', 'a2p9lx4jpn.skadnetwork', 'a7xqa6mtl2.skadnetwork',
    'a8cz6cu7e5.skadnetwork', 'av6w8kgt66.skadnetwork', 'b9bk5wbcq9.skadnetwork', 'bxvub5ada5.skadnetwork',
    'c3frkrj4fj.skadnetwork', 'c6k4g5qg8m.skadnetwork', 'cg4yq2srnc.skadnetwork', 'cj5566h2ga.skadnetwork',
    'cp8zw746q7.skadnetwork', 'cs644xg564.skadnetwork', 'cstr6suwn9.skadnetwork', 'dbu4b84rxf.skadnetwork',
    'dkc879ngq3.skadnetwork', 'dzg6xy7pwj.skadnetwork', 'e5fvkxwrpn.skadnetwork', 'ecpz2srf59.skadnetwork',
    'eh6m2bh4zr.skadnetwork', 'ejvt5qm6ak.skadnetwork', 'f38h382jlk.skadnetwork', 'f73kdq92p3.skadnetwork',
    'f7s53z58qe.skadnetwork', 'feyaarzu9v.skadnetwork', 'g28c52eehv.skadnetwork', 'g2y4y55b64.skadnetwork',
    'g6gcrrvk4p.skadnetwork', 'ggvn48r87g.skadnetwork', 'glqzh8vgby.skadnetwork', 'gta8lk7p23.skadnetwork',
    'gta9lk7p23.skadnetwork', 'hb56zgv37p.skadnetwork', 'hdw39hrw9y.skadnetwork', 'hs6bdukanm.skadnetwork',
    'k674qkevps.skadnetwork', 'kbd757ywx3.skadnetwork', 'kbmxgpxpgc.skadnetwork', 'klf5c3l5u5.skadnetwork',
    'krvm3zuq6h.skadnetwork', 'lr83yxwka7.skadnetwork', 'ludvb6z3bs.skadnetwork', 'm297p6643m.skadnetwork',
    'm5mvw97r93.skadnetwork', 'm8dbw4sv7c.skadnetwork', 'mj797d8u6f.skadnetwork', 'mlmmfzh3r3.skadnetwork',
    'mls7yz5dvl.skadnetwork', 'mp6xlyr22a.skadnetwork', 'mqn7fxpca7.skadnetwork', 'mtkv5xtk9e.skadnetwork',
    'n38lu8286q.skadnetwork', 'n66cz3y3bx.skadnetwork', 'n6fk4nfna4.skadnetwork', 'n9x2a789qt.skadnetwork',
    'nzq8sh4pbs.skadnetwork', 'p78axxw29g.skadnetwork', 'ppxm28t8ap.skadnetwork', 'prcb7njmu6.skadnetwork',
    'pwa73g5rt2.skadnetwork', 'pwdxu55a5a.skadnetwork', 'qqp299437r.skadnetwork', 'qu637u8glc.skadnetwork',
    'r45fhb6rf7.skadnetwork', 'rvh3l7un93.skadnetwork', 'rx5hdcabgc.skadnetwork', 's39g8k73mm.skadnetwork',
    's69wq72ugq.skadnetwork', 'su67r6k2v3.skadnetwork', 't38b2kh725.skadnetwork', 'tl55sbb4fm.skadnetwork',
    'u679fj5vs4.skadnetwork', 'uw77j35x4d.skadnetwork', 'v4nxqhlyqp.skadnetwork', 'v72qych5uu.skadnetwork',
    'v79kvwwj4g.skadnetwork', 'v9wttpbfk9.skadnetwork', 'vcra2ehyfk.skadnetwork', 'vhf287vqwu.skadnetwork',
    'vutu7akeur.skadnetwork', 'w9q455wk68.skadnetwork', 'wg4vff78zm.skadnetwork', 'wzmmz9fp6w.skadnetwork',
    'x44k69ngh6.skadnetwork', 'x5l83yy675.skadnetwork', 'x8jxxk4ff5.skadnetwork', 'x8uqf25wch.skadnetwork',
    'xga6mpmplv.skadnetwork', 'xy9t38ct57.skadnetwork', 'y45688jllp.skadnetwork', 'y5ghdn5j9k.skadnetwork',
    'yclnxrl5pm.skadnetwork', 'ydx93a7ass.skadnetwork', 'zmvfpc5aq8.skadnetwork', 'zq492l623r.skadnetwork',
];

// U:FGIOSPostProcessBuild.cs:113-117 — dict có sẵn giữ các key khác (NSExceptionDomains…), 2 key này bị GHI ĐÈ.
var ATS_KEY = 'NSAppTransportSecurity';
var ATS_VALUES = [
    ['NSAllowsArbitraryLoads', true],
    ['NSAllowsArbitraryLoadsInWebContent', true],
];

// U:FGIOSPostProcessBuild.cs:119-142 — SetBoolean/SetString của Unity = GHI ĐÈ giá trị game tự đặt. Các nhánh
// #if (GOOGLE_MOBILE_ADS/APPLOVIN_MAX, FIREBASE_*, APPSFLYER_SDK_ENABLE) đều đúng với port: SDK luôn kèm đủ module.
var INFO_PLIST_VALUES = [
    ['GADIsAdManagerApp', true],                                                       // :122-124
    ['FirebaseAutomaticScreenReportingEnabled', false],                                // :127-130
    ['FirebaseAppStoreReceiptURLCheckEnabled', false],                                 // :127-130
    ['NSAdvertisingAttributionReportEndpoint', 'https://appsflyer-skadnetwork.com'],   // :135-136
    ['ITSAppUsesNonExemptEncryption', false],                                          // :142
];

// U:FGIOSPostProcessBuild.cs:447-460 — framework + linker flag Unity gắn vào target app. Port link SDK qua pod
// nên khai ở 3 podspec (s.frameworks / s.weak_frameworks / s.libraries) — sync-sdk --check đối chiếu.
var IOS_FRAMEWORKS = ['AppTrackingTransparency', 'AdServices', 'AdSupport', 'StoreKit', 'Security', 'UserNotifications'];
var IOS_WEAK_FRAMEWORKS = ['CoreTelephony'];   // :453 — weak như Unity (deprecated từ iOS 16)
var IOS_LIBRARIES = ['xml2'];                  // -lxml2
var IOS_LDFLAGS = ['-ObjC', '-lxml2'];         // :457-460 AddLdFlagIfMissing trên target app
// U:FGIOSPostProcessBuild.cs:471-473 (#if UNITY_IAP_ENABLE) — capability In-App Purchase của target app
// (pbxproj TargetAttributes.SystemCapabilities). Push + Background Modes ở :467-470 chỉ khi FIREBASE_MESSAGING_ENABLE:
// port iOS KHÔNG có FCM → không áp, y như build Unity không cài Firebase Messaging.
var IOS_CAPABILITIES = ['com.apple.InAppPurchase'];

// Manifest app Android — chỉ thêm khi CHƯA có, không sửa giá trị game đặt (AppLovinPostProcessAndroid.cs
// AddGoogleOptimizationFlagsIfNeeded; FGSetupConfig.cs:263-273 để GMA giữ tối ưu = bật).
var ANDROID_META_IF_MISSING = [
    ['com.google.android.gms.ads.flag.OPTIMIZE_INITIALIZATION', 'true'],
    ['com.google.android.gms.ads.flag.OPTIMIZE_AD_LOADING', 'true'],
];

/** Dict plist: object thường (lib `plist`) — loại mảng, giá trị bọc {__t,v} của parser tay, Date, Buffer. */
function isDict(x) {
    return !!x && typeof x === 'object' && !Array.isArray(x) && !x.__t &&
        !(x instanceof Date) && !(typeof Buffer !== 'undefined' && Buffer.isBuffer(x));
}
function same(a, b) { return JSON.stringify(a) === JSON.stringify(b); }

/**
 * Áp các key Info.plist của Unity lên dict gốc (dict → object, array → Array, string, boolean). Dùng được cho
 * lib `plist` (3.x) lẫn parser tay (2.x/Flutter). Unity chỉ chạy khi CÓ fg_main_config (OnPostProcessBuild
 * return sớm nếu null) → caller tự gate theo config. Trả danh sách key đã đổi (rỗng = không cần ghi file).
 */
function applyInfoPlist(root) {
    var changed = [];

    // Không phải dict → thay dict mới (Unity: `as PlistElementDict ?? CreateDict`).
    var atsBefore = JSON.stringify(root[ATS_KEY]);
    if (!isDict(root[ATS_KEY])) root[ATS_KEY] = {};
    ATS_VALUES.forEach(function (kv) { root[ATS_KEY][kv[0]] = kv[1]; });
    if (JSON.stringify(root[ATS_KEY]) !== atsBefore) changed.push(ATS_KEY);

    INFO_PLIST_VALUES.forEach(function (kv) {
        if (!same(root[kv[0]], kv[1])) { root[kv[0]] = kv[1]; changed.push(kv[0]); }
    });

    // U:FGIOSPostProcessBuild.cs:395-417 — mảng có sẵn giữ nguyên; so trùng KHÔNG phân biệt hoa thường
    // (OrdinalIgnoreCase) trên entry dict có SKAdNetworkIdentifier; ID thiếu nối cuối theo thứ tự Unity.
    if (!Array.isArray(root.SKAdNetworkItems)) root.SKAdNetworkItems = [];
    var items = root.SKAdNetworkItems, have = {}, added = 0;
    items.forEach(function (it) {
        if (isDict(it) && typeof it.SKAdNetworkIdentifier === 'string') have[it.SKAdNetworkIdentifier.toLowerCase()] = true;
    });
    SKADNETWORK_IDS.forEach(function (id) {
        if (have[id.toLowerCase()]) return;
        items.push({ SKAdNetworkIdentifier: id });
        have[id.toLowerCase()] = true;
        added++;
    });
    if (added) changed.push('SKAdNetworkItems(+' + added + ')');
    return changed;
}

/** '13.0' < '15.0' (so từng số). Giá trị không phải số (vd `$(RECOMMENDED_…)`) → false: không đụng. */
function iosVersionBelowMin(v, min) {
    var s = String(v == null ? '' : v).replace(/^"|"$/g, '').trim();
    if (!/^\d+(\.\d+)*$/.test(s)) return false;
    var a = s.split('.').map(Number), b = String(min || IOS_MIN).split('.').map(Number);
    for (var i = 0; i < Math.max(a.length, b.length); i++) {
        var x = a[i] || 0, y = b[i] || 0;
        if (x !== y) return x < y;
    }
    return false;
}

// ═══ Parser/serializer XML plist tự viết (chép từ fetch-config-flutter.js) ═════════════════
// <dict> → object (giữ thứ tự key), <array> → Array, <string> → string, <true/><false/> → boolean;
// integer/real/data/date bọc {__t,v} để ghi lại y nguyên.
function plistDecode(s) {
    return String(s).replace(/&lt;/g, '<').replace(/&gt;/g, '>')
        .replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, '&');
}
function plistEncode(s) {
    return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}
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

module.exports = {
    UNITY_TAG: UNITY_TAG,
    IOS_MIN: IOS_MIN,
    SKADNETWORK_IDS: SKADNETWORK_IDS,
    ATS_KEY: ATS_KEY,
    ATS_VALUES: ATS_VALUES,
    INFO_PLIST_VALUES: INFO_PLIST_VALUES,
    IOS_FRAMEWORKS: IOS_FRAMEWORKS,
    IOS_WEAK_FRAMEWORKS: IOS_WEAK_FRAMEWORKS,
    IOS_LIBRARIES: IOS_LIBRARIES,
    IOS_LDFLAGS: IOS_LDFLAGS,
    IOS_CAPABILITIES: IOS_CAPABILITIES,
    ANDROID_META_IF_MISSING: ANDROID_META_IF_MISSING,
    applyInfoPlist: applyInfoPlist,
    iosVersionBelowMin: iosVersionBelowMin,
    plistParse: plistParse,
    plistBuild: plistBuild,
};

if (require.main === module && process.argv.indexOf('--print') !== -1) {
    console.log('fg-build-defaults (Unity ' + UNITY_TAG + '): iOS >= ' + IOS_MIN + ', SKAdNetwork ' + SKADNETWORK_IDS.length +
        ' ID, plist ' + [ATS_KEY].concat(INFO_PLIST_VALUES.map(function (kv) { return kv[0]; })).join('/') +
        ', framework ' + IOS_FRAMEWORKS.join('/') + ' + weak ' + IOS_WEAK_FRAMEWORKS.join('/') +
        ', Android meta ' + ANDROID_META_IF_MISSING.map(function (kv) { return kv[0]; }).join(' / '));
}
