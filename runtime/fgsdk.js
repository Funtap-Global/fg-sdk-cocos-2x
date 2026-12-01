// fgsdk.js — Wrapper JS gọi native FGSDK (Funtap Global SDK, logic = Unity 4.1.0) cho **Cocos Creator 2.4.x**.
//
// Khác bản 3.8 (dùng `jsb.bridge` — JsbBridge): Cocos 2.4 (cocos2d-x-lite) KHÔNG có JsbBridge.
// Giao tiếp ở đây qua:
//   JS→native : jsb.reflection.callStaticMethod(FGBridge2x, "send", json)  (Android/iOS)
//   native→JS : glue gọi window.__FGSDK_onNative(json) qua Cocos2dxJavascriptJavaBridge.evalString
//
// Protocol JSON GIỮ NGUYÊN như FGBridgeCore (native/android/.../bridge/FGBridgeCore.kt):
//   JS→native : { m, args, cb? }
//   native→JS :
//     { e:"ret", cb, v }                → kết quả getter / callback 1 lần
//     { e:"ret", cb, v, keep:true }     → kết quả chưa cuối (purchase Pending), giữ cb cho lần gọi sau
//     { e:"failed", cb, v:reason }      → callback thất bại (showRewarded → onFailed)
//     { e:"ad.<format>.<name>", info }  → ad event (info = FGAdsInfo | null); *.request có { args:[adUnitId] }
//     { e:"iap.<name>", args:[...] }    → iap callback
//     { e:"iap.purchaseHandler", args:[id, productId, orderId] } → hỏi handler của game, trả purchaseHandlerResult {id, granted}
//     { e:"sdk.ready" } · { e:"remoteconfig.fetched" }
//     { e:"attribution.user_source_resolved", args:[0|1|2] }
//     { e:"native.pause", paused }      → native full màn hiện/đóng → dừng/chạy lại game
//
// Dùng: const { FGSDK } = require('./fgsdk');  (CommonJS — asset script Cocos 2.4). Chi tiết từng API: fgsdk.d.ts.

'use strict';

// Version của WRAPPER/package Cocos 2.4 (≠ getSdkVersion() = version native SDK, vd "4.1.0").
// Đồng bộ tay với package.json "version" khi bump.
var FGSDK_COCOS_VERSION = "4.1.5";

// Class native theo platform.
// Android: JNI class name dạng slash. iOS: tên class ObjC, method có dấu ':' theo số tham số.
var ANDROID_CLASS = "com/funtap/global/sdk/bridge/cocos2x/FGBridge2x";
var IOS_CLASS = "FGBridge2x";

var cbSeq = 0;
var cbMap = {};                // id -> resolve fn
var failMap = {};              // id -> onFailed fn (showRewarded)
var listeners = {};            // event -> [handler,...]
var warned = false;
var installed = false;

var sdkReady = false;          // native chỉ bắn sdk.ready 1 lần, thường TRƯỚC khi script load → nhớ cờ + hỏi isInit
var sdkReadyProbing = false;
var pauseHandler = null;       // setNativePauseHandler
var pausedByDefault = false;
var purchaseHandler = null;    // setPurchaseHandler
// orderId handler đã trả true trong phiên. Gọi setPurchaseHandler lại khi câu trả lời còn trên đường về native thì native
// bỏ id cũ và hỏi lại cùng đơn với id mới: trả true luôn, không gọi handler lần 2 (cộng đồ 2 lần).
var grantedOrders = Object.create(null);

// Kết quả purchase (tên verbatim enum FGPurchaseStatus Unity 4.1.1). Giá trị chính là tên.
var FGPurchaseStatus = {
    Success: "Success",
    Pending: "Pending",
    Cancelled: "Cancelled",
    PaymentDeclined: "PaymentDeclined",
    AlreadyOwned: "AlreadyOwned",
    ProductNotFound: "ProductNotFound",
    StoreUnavailable: "StoreUnavailable",
    NotInitialized: "NotInitialized",
    Failed: "Failed"
};
if (Object.freeze) Object.freeze(FGPurchaseStatus);

function reflection() {
    // jsb.reflection chỉ có trên native (Android/iOS). Web/editor → undefined.
    return (typeof jsb !== "undefined" && jsb && jsb.reflection) ? jsb.reflection : null;
}

function isIOS() {
    return (typeof cc !== "undefined" && cc.sys && cc.sys.os === cc.sys.OS_IOS);
}

function available() {
    var ok = !!reflection();
    if (!ok && !warned) {
        warned = true;
        console.warn("[FGSDK] native not available (web/editor) — no-op, getter trả default.");
    }
    return ok;
}

function safe(fn, args) {
    try { fn.apply(null, args || []); }
    catch (err) { console.error("[FGSDK] listener error", err); }
}

function dispatchLocal(ev, payload) {
    var set = listeners[ev];
    if (!set || set.length === 0) return;
    // copy để handler tự huỷ đăng ký giữa chừng không vỡ vòng lặp
    var arr = set.slice();
    for (var i = 0; i < arr.length; i++) safe(arr[i], payload);
}

function fireSdkReady() {
    if (sdkReady) return;
    sdkReady = true;
    dispatchLocal("sdk.ready", []);
}

function toUserSource(n) {
    return n === 1 ? "Organic" : n === 2 ? "Campaign" : "Unknown";
}

// Tên lạ từ native (bản native mới hơn wrapper) thì coi là Failed, game không kẹt ở nhánh nào.
function toPurchaseStatus(s) {
    return (typeof s === "string" && Object.prototype.hasOwnProperty.call(FGPurchaseStatus, s)) ? s : FGPurchaseStatus.Failed;
}

// setPurchaseHandler: native hỏi qua event iap.purchaseHandler, wrapper trả lời bằng purchaseHandlerResult.
function handlePurchaseOrder(args) {
    var a = Array.isArray(args) ? args : [];
    var id = (a[0] === null || a[0] === undefined) ? "" : String(a[0]);
    var productId = typeof a[1] === "string" ? a[1] : "";
    var orderId = typeof a[2] === "string" ? a[2] : "";
    var granted = false;
    var h = purchaseHandler;
    if (orderId !== "" && grantedOrders[orderId] === true) {
        granted = true;
    } else if (h) {
        // Lỗi trong handler = chưa giao. SDK giữ đơn, chưa confirm, store trả lại ở lần mở app sau.
        try { granted = h(productId, orderId) === true; }
        catch (err) { console.error("[FGSDK] purchase handler error", err); }
        if (granted && orderId !== "") grantedOrders[orderId] = true;
    }
    voidCall("purchaseHandlerResult", { id: id, granted: granted });
}

// QD10: native full màn đang hiện → mặc định dừng director + tắt tiếng (như Unity timeScale=0 + AudioListener.pause).
function handleNativePause(paused) {
    var dir = (typeof cc !== "undefined" && cc.director) ? cc.director : null;
    var audio = (typeof cc !== "undefined" && cc.audioEngine) ? cc.audioEngine : null;
    if (paused) {
        if (pauseHandler) {
            safe(pauseHandler, [true]);
        } else if (dir && !dir.isPaused()) {
            // Game đã tự pause thì lúc đóng ad KHÔNG resume hộ (như Unity khôi phục timeScale cũ).
            dir.pause();
            if (audio) audio.pauseAll();
            pausedByDefault = true;
        }
    } else {
        if (pausedByDefault) {
            pausedByDefault = false;
            if (dir) dir.resume();
            if (audio) audio.resumeAll();
        }
        if (pauseHandler) safe(pauseHandler, [false]);
    }
    dispatchLocal("native.pause", [paused]);
}

// native → JS: nhận 1 chuỗi JSON event, route về callback/listener. Gắn global để glue gọi.
function onNative(jsonStr) {
    var msg;
    try { msg = JSON.parse(jsonStr || "{}"); } catch (e) { return; }
    var ev = msg.e;
    var fn;
    if (ev === "ret") {
        fn = cbMap[msg.cb];
        // keep:true = kết quả chưa cuối (purchase Pending). Giữ cb để lần sau cùng callback đó nhận Success.
        if (msg.keep !== true) { delete cbMap[msg.cb]; delete failMap[msg.cb]; }
        if (fn) fn(msg.v);
        return;
    }
    if (ev === "failed") {
        fn = failMap[msg.cb];
        delete cbMap[msg.cb]; delete failMap[msg.cb]; // Promise không bao giờ resolve (QD11) — bỏ tham chiếu
        if (fn) safe(fn, [String(msg.v)]);
        return;
    }
    if (ev === "sdk.ready") { fireSdkReady(); return; }
    if (ev === "native.pause") { handleNativePause(!!msg.paused); return; }
    if (ev === "iap.purchaseHandler") { handlePurchaseOrder(msg.args); return; }
    var payload = ("info" in msg) ? [msg.info] : (Array.isArray(msg.args) ? msg.args : []);
    dispatchLocal(ev, payload);
}

function ensureInstalled() {
    if (installed) return;
    installed = true;
    // cocos2d-x-lite định nghĩa `window` global; gắn cả globalThis làm dự phòng.
    var g = (typeof window !== "undefined") ? window
          : (typeof globalThis !== "undefined") ? globalThis : this;
    if (g) g.__FGSDK_onNative = onNative;
}

function send(m, args, cb) {
    ensureInstalled();
    var ref = reflection();
    if (!ref) return;
    var payload = JSON.stringify({ m: m, args: args || {}, cb: cb });
    if (isIOS()) {
        ref.callStaticMethod(IOS_CLASS, "send:", payload);
    } else {
        ref.callStaticMethod(ANDROID_CLASS, "send", "(Ljava/lang/String;)V", payload);
    }
}

/** Method void (không callback). No-op nếu native không có. */
function voidCall(m, args) {
    if (!available()) return;
    send(m, args);
}

/** Method có kết quả 1 lần (getter / show* / buy). Fallback → resolve `def`. */
function call(m, args, def, onFailed) {
    if (!available()) return Promise.resolve(def);
    return new Promise(function (resolve) {
        var id = String(++cbSeq);
        cbMap[id] = function (v) { resolve(v); };
        if (onFailed) failMap[id] = onFailed;
        send(m, args, id);
    });
}

/** Method mà native có thể trả nhiều lần cho cùng cb (`ret` có `keep:true`). Không có native thì gọi onUnavailable. */
function callEach(m, args, onValue, onUnavailable) {
    if (!available()) {
        Promise.resolve().then(function () { safe(onUnavailable); });
        return;
    }
    var id = String(++cbSeq);
    cbMap[id] = function (v) { safe(onValue, [v]); };
    send(m, args, id);
}

function subscribe(event, handler) {
    ensureInstalled();
    var set = listeners[event];
    if (!set) { set = []; listeners[event] = set; }
    set.push(handler);
    return function () {
        var idx = set.indexOf(handler);
        if (idx >= 0) set.splice(idx, 1);
    };
}

function assign() {
    var out = {};
    for (var i = 0; i < arguments.length; i++) {
        var src = arguments[i];
        if (!src) continue;
        for (var k in src) if (Object.prototype.hasOwnProperty.call(src, k)) out[k] = src[k];
    }
    return out;
}

/** Chỉ thêm key khi giá trị được truyền (khớp bản 3.x: tham số tuỳ chọn bỏ trống → không gửi key). */
function opt(base, extra) {
    var out = assign(base);
    for (var k in extra) {
        if (Object.prototype.hasOwnProperty.call(extra, k) && extra[k] !== undefined && extra[k] !== null) out[k] = extra[k];
    }
    return out;
}

function mrecArgs(base, position) {
    if (position == null) return base;
    if (typeof position === "number") return assign(base, { adPosition: position });
    return assign(base, { x: position.x, y: position.y });
}

function strOr(v, d) { return (v === undefined || v === null) ? d : v; }

var FGSDK = {
    // ── Core ──
    getSdkVersion: function () { return call("getSdkVersion", undefined, ""); },
    isInit: function () { return call("isInit", undefined, false); },
    // Gọi h đúng 1 lần khi SDK ready; đăng ký muộn → gọi ngay (bất đồng bộ). Web/editor → gọi ngay.
    onSDKReady: function (h) {
        if (sdkReady || !available()) {
            var active = true;
            Promise.resolve().then(function () { if (active) safe(h); });
            return function () { active = false; };
        }
        var un = subscribe("sdk.ready", h);
        if (!sdkReadyProbing) {
            sdkReadyProbing = true;
            call("isInit", undefined, false).then(function (v) { sdkReadyProbing = false; if (v) fireSdkReady(); });
        }
        return un;
    },
    getUserId: function () { return call("getUserId", undefined, ""); },
    isFromUACampaign: function () { return call("isFromUACampaign", undefined, false); },
    getUserSource: function () { return call("getUserSource", undefined, 0).then(toUserSource); },
    getMediaSource: function () { return call("getMediaSource", undefined, ""); },
    getCampaignName: function () { return call("getCampaignName", undefined, ""); },
    getFirstInterEcpm: function () { return call("getFirstInterEcpm", undefined, -1); },
    getFirstRewardEcpm: function () { return call("getFirstRewardEcpm", undefined, -1); },
    showPrivacyOptionsForm: function () { return call("showPrivacyOptionsForm", undefined, false); },
    isConsentFormAvailable: function () { return call("isConsentFormAvailable", undefined, false); },
    canRequestAds: function () { return call("canRequestAds", undefined, false); },
    hasConsentForAds: function () { return call("hasConsentForAds", undefined, false); },
    resetConsentState: function () { voidCall("resetConsentState"); },
    isRemoveAds: function () { return call("isRemoveAds", undefined, false); },
    // QA: mo Mediation Debugger cua AppLovin MAX (mirror MaxSdk.ShowMediationDebugger ben Unity).
    showMediationDebugger: function () { voidCall("showMediationDebugger"); },
    // QA: Ad Inspector cua AdMob (Android, test device).
    openAdInspector: function () { voidCall("openAdInspector"); },

    // ── Tracking ── providers bỏ trống = CHỈ Firebase (Android lẫn iOS). Tên lạ / "AppLovin" native bỏ; ["Facebook"] không
    // tới provider analytics nào nhưng mirror AppLovin (theo tên event, không xét providers) vẫn chạy — xem fgsdk.d.ts.
    logEvent: function (name, params, providers) {
        var a = { name: name };
        if (params) a.params = params;
        if (providers) a.providers = providers;
        voidCall("logEvent", a);
    },
    setUserProperties: function (props) { voidCall("setUserProperties", { props: props }); },
    logLevelStart: function (level, playCount, loseCount, playMode, extra) {
        voidCall("logLevelStart", assign({ level: level, playCount: playCount, loseCount: loseCount, playMode: playMode }, extra ? { extra: extra } : null));
    },
    logLevelEnd: function (level, playCount, loseCount, playMode, playDuration, success, reason, extra) {
        voidCall("logLevelEnd", assign({ level: level, playCount: playCount, loseCount: loseCount, playMode: playMode, playDuration: playDuration, success: success, reason: reason }, extra ? { extra: extra } : null));
    },
    logEarnResource: function (playMode, level, itemType, name, amount, earnPlacement, item, booster, balance, extra) {
        voidCall("logEarnResource", assign({ playMode: playMode, level: level, itemType: itemType, name: name, amount: amount, earnPlacement: earnPlacement, item: item, booster: booster, balance: balance }, extra ? { extra: extra } : null));
    },
    logSpendResource: function (playMode, level, itemType, name, amount, spendPlacement, spendReason, item, booster, balance, extra) {
        voidCall("logSpendResource", assign({ playMode: playMode, level: level, itemType: itemType, name: name, amount: amount, spendPlacement: spendPlacement, spendReason: spendReason, item: item, booster: booster, balance: balance }, extra ? { extra: extra } : null));
    },
    logTutorial: function (actionName, actionValue, extra) {
        voidCall("logTutorial", assign({ actionName: actionName, actionValue: actionValue }, extra ? { extra: extra } : null));
    },
    logShopEnter: function () { voidCall("logShopEnter"); },
    logLoadingStart: function (placement, extra) {
        voidCall("logLoadingStart", assign({ placement: placement }, extra ? { extra: extra } : null));
    },
    logLoadingEnd: function (placement, isLoad, loadTime, extra) {
        voidCall("logLoadingEnd", assign({ placement: placement, isLoad: isLoad, loadTime: loadTime }, extra ? { extra: extra } : null));
    },
    logIAPShow: function (playMode, level, location, type, productId, extra) {
        voidCall("logIAPShow", assign({ playMode: playMode, level: level, location: location, type: type, productId: productId }, extra ? { extra: extra } : null));
    },
    logIAPClick: function (playMode, level, location, type, productId, extra) {
        voidCall("logIAPClick", assign({ playMode: playMode, level: level, location: location, type: type, productId: productId }, extra ? { extra: extra } : null));
    },

    // ── Ads ── `group` (AdMob) luôn là tham số CUỐI.
    loadInterstitial: function (group) { voidCall("loadInterstitial", opt({}, { group: group })); },
    isInterstitialReady: function (group) { return call("isInterstitialReady", opt({}, { group: group }), false); },
    showInterstitial: function (placement, playMode, level, params, group) {
        return call("showInterstitial", opt({ placement: placement, playMode: playMode, level: level }, { params: params, group: group }), undefined);
    },
    loadRewarded: function () { voidCall("loadRewarded"); },
    isRewardedReady: function () { return call("isRewardedReady", undefined, false); },
    // Promise CHỈ resolve khi có thưởng; không thưởng → onFailed(reason).
    showRewarded: function (placement, playMode, level, params, onFailed) {
        return call("showRewarded", opt({ placement: placement, playMode: playMode, level: level }, { params: params }), undefined, onFailed);
    },
    loadAppOpen: function (group) { voidCall("loadAppOpen", opt({}, { group: group })); },
    isAppOpenReady: function (group) { return call("isAppOpenReady", opt({}, { group: group }), false); },
    showAppOpen: function (placement, playMode, level, params, group) {
        voidCall("showAppOpen", opt({ placement: placement, playMode: playMode, level: level }, { params: params, group: group }));
    },
    loadBanner: function () { voidCall("loadBanner"); },
    showBanner: function (placement, playMode, level, params) {
        voidCall("showBanner", opt({ placement: placement, playMode: playMode, level: level }, { params: params }));
    },
    hideBanner: function () { voidCall("hideBanner"); },
    loadMRec: function () { voidCall("loadMRec"); },
    showMRec: function (placement, playMode, level, params, position) {
        voidCall("showMRec", mrecArgs(opt({ placement: placement, playMode: playMode, level: level }, { params: params }), position));
    },
    updateMRecPosition: function (position) { voidCall("updateMRecPosition", mrecArgs({}, position)); },
    hideMRec: function () { voidCall("hideMRec"); },
    destroyMRec: function () { voidCall("destroyMRec"); },
    isMRecReady: function () { return call("isMRecReady", undefined, false); },
    getMRecSize: function () { return call("getMRecSize", undefined, { x: 0, y: 0 }); },
    removeAds: function () { voidCall("removeAds"); },

    // ── Native advance (Android; iOS: getter false, showNativeInter resolve ngay) ──
    isNativeAdsAvailable: function () { return call("isNativeAdsAvailable", undefined, false); },
    loadNativeAd: function (group) { voidCall("loadNativeAd", { group: group }); },
    isNativeAdReady: function (group) { return call("isNativeAdReady", { group: group }, false); },
    showNativeInter: function (group, playMode, level, placement) {
        return call("showNativeInter", { group: group, playMode: strOr(playMode, ""), level: strOr(level, 0), placement: strOr(placement, "") }, undefined);
    },
    showNativeInline: function (group, playMode, level, placement) {
        voidCall("showNativeInline", { group: group, playMode: strOr(playMode, ""), level: strOr(level, 0), placement: strOr(placement, "") });
    },
    hideNativeAd: function (group) { voidCall("hideNativeAd", { group: group }); },
    setNativeExpanded: function (group, expanded) { voidCall("setNativeExpanded", { group: group, expanded: expanded }); },
    isNativeExpanded: function (group) { return call("isNativeExpanded", { group: group }, false); },
    // null = mặc định cc.director.pause()/resume() + cc.audioEngine.pauseAll()/resumeAll().
    setNativePauseHandler: function (fn) { pauseHandler = fn || null; ensureInstalled(); },

    // ── RemoteConfig ──
    getRemoteConfigInt: function (key, def) { def = strOr(def, 0); return call("getRemoteConfigInt", { key: key, default: def }, def); },
    getRemoteConfigBool: function (key, def) { def = strOr(def, false); return call("getRemoteConfigBool", { key: key, default: def }, def); },
    getRemoteConfigString: function (key, def) { def = strOr(def, ""); return call("getRemoteConfigString", { key: key, default: def }, def); },
    getRemoteConfigValue: function (key, def) {
        return call("getRemoteConfigJson", { key: key }, null).then(function (raw) {
            if (raw === null || raw === undefined || raw === "") return def;
            try { var v = JSON.parse(raw); return (v === null || v === undefined) ? def : v; } catch (e) { return def; }
        });
    },
    isRemoteConfigReady: function () { return call("isRemoteConfigReady", undefined, false); },

    // ── IAP ──
    activateRemoveAds: function () { voidCall("activateRemoveAds"); },
    // callback(status, message), status là một giá trị FGPurchaseStatus. Pending chưa phải kết quả cuối: SDK giữ
    // callback, tiền về trong phiên thì cùng callback nhận Success. Web/editor: NotInitialized. Chi tiết: fgsdk.d.ts.
    // offerId (tuỳ chọn, cả ở buyProduct): bỏ trống = mua offer đang hiện ở getProductPrice / getProductInfo().price;
    // offer không có ⇒ ProductNotFound ("Offer not found"), SDK không lặng lẽ mua giá khác.
    purchase: function (productId, location, playMode, level, callback, offerId) {
        var deliver = function (status, message) { if (typeof callback === "function") callback(status, message); };
        var args = { productId: productId, location: location, playMode: playMode, level: level };
        if (offerId) args.offerId = offerId;
        callEach("purchase", args,
            function (v) {
                var a = Array.isArray(v) ? v : [];
                deliver(toPurchaseStatus(a[0]), (a[1] === null || a[1] === undefined) ? "" : String(a[1]));
            },
            function () { deliver(FGPurchaseStatus.NotInitialized, "IAP module not available"); });
    },
    // Đơn chờ thanh toán: Promise tiếp tục chờ, tiền về trong phiên thì resolve [true, tx].
    buyProduct: function (productId, location, playMode, level, offerId) {
        var args = { productId: productId, location: location, playMode: playMode, level: level };
        if (offerId) args.offerId = offerId;
        return call("buyProduct", args, [false, ""]);
    },
    // handler(productId, orderId) đồng bộ, trả true khi đã cộng đồ. Gọi 1 lần lúc khởi động sau khi load save; null = bỏ.
    setPurchaseHandler: function (handler) {
        purchaseHandler = (typeof handler === "function") ? handler : null;
        voidCall("setPurchaseHandler", { enabled: purchaseHandler !== null });
    },
    restorePurchases: function () { return call("restorePurchases", undefined, false); },
    productIsPurchased: function (productId) { return call("productIsPurchased", { productId: productId }, false); },
    getProductPurchaseCount: function (productId) { return call("getProductPurchaseCount", { productId: productId }, 0); },
    getProductTitle: function (productId) { return call("getProductTitle", { productId: productId }, ""); },
    getProductPrice: function (productId) { return call("getProductPrice", { productId: productId }, ""); },
    // Giá gốc + giá ưu đãi + offer, đọc trực tiếp từ store. null = chưa load store / không có product. Chi tiết: fgsdk.d.ts.
    getProductInfo: function (productId) { return call("getProductInfo", { productId: productId }, null); },

    // ── Deeplink ── [action, value] hoặc null.
    getDeeplinkResult: function () { return call("getDeeplinkResult", undefined, null); },

    // ── Event subscribe ── mọi hàm on* trả về hàm huỷ đăng ký.
    onAdEvent: function (format, name, h) { return subscribe("ad." + format + "." + name, h); },

    onInterstitialRequest: function (h) { return subscribe("ad.interstitial.request", h); },
    onInterstitialLoaded: function (h) { return subscribe("ad.interstitial.loaded", h); },
    onInterstitialFailedToLoad: function (h) { return subscribe("ad.interstitial.failed_to_load", h); },
    onInterstitialShown: function (h) { return subscribe("ad.interstitial.shown", h); },
    onInterstitialFailedToShow: function (h) { return subscribe("ad.interstitial.failed_to_show", h); },
    onInterstitialClicked: function (h) { return subscribe("ad.interstitial.clicked", h); },
    onInterstitialClosed: function (h) { return subscribe("ad.interstitial.closed", h); },

    onAppOpenRequest: function (h) { return subscribe("ad.app_open.request", h); },
    onAppOpenLoaded: function (h) { return subscribe("ad.app_open.loaded", h); },
    onAppOpenFailedToLoad: function (h) { return subscribe("ad.app_open.failed_to_load", h); },
    onAppOpenShown: function (h) { return subscribe("ad.app_open.shown", h); },
    onAppOpenFailedToShow: function (h) { return subscribe("ad.app_open.failed_to_show", h); },
    onAppOpenClicked: function (h) { return subscribe("ad.app_open.clicked", h); },
    onAppOpenClosed: function (h) { return subscribe("ad.app_open.closed", h); },

    onRewardedRequest: function (h) { return subscribe("ad.reward.request", h); },
    onRewardedLoaded: function (h) { return subscribe("ad.reward.loaded", h); },
    onRewardedFailedToLoad: function (h) { return subscribe("ad.reward.failed_to_load", h); },
    onRewardedShown: function (h) { return subscribe("ad.reward.shown", h); },
    onRewardedFailedToShow: function (h) { return subscribe("ad.reward.failed_to_show", h); },
    onRewardedClicked: function (h) { return subscribe("ad.reward.clicked", h); },
    onRewardedClosed: function (h) { return subscribe("ad.reward.closed", h); },
    onRewardedCompleted: function (h) { return subscribe("ad.reward.completed", h); },

    onBannerRequest: function (h) { return subscribe("ad.banner.request", h); },
    onBannerLoaded: function (h) { return subscribe("ad.banner.loaded", h); },
    onBannerFailedToLoad: function (h) { return subscribe("ad.banner.failed_to_load", h); },
    onBannerShown: function (h) { return subscribe("ad.banner.shown", h); },
    onBannerHidden: function (h) { return subscribe("ad.banner.hidden", h); },
    onBannerClicked: function (h) { return subscribe("ad.banner.clicked", h); },
    onBannerRevenuePaid: function (h) { return subscribe("ad.banner.revenue_paid", h); },

    onMRecRequest: function (h) { return subscribe("ad.mrec.request", h); },
    onMRecLoaded: function (h) { return subscribe("ad.mrec.loaded", h); },
    onMRecFailedToLoad: function (h) { return subscribe("ad.mrec.failed_to_load", h); },
    onMRecShown: function (h) { return subscribe("ad.mrec.shown", h); },
    onMRecHidden: function (h) { return subscribe("ad.mrec.hidden", h); },
    onMRecClicked: function (h) { return subscribe("ad.mrec.clicked", h); },
    onMRecRevenuePaid: function (h) { return subscribe("ad.mrec.revenue_paid", h); },

    onIAPInitialized: function (h) { return subscribe("iap.initialized", h); },
    onPurchaseProcessing: function (h) { return subscribe("iap.processing", h); },
    onPurchaseCompleted: function (h) { return subscribe("iap.completed", h); },
    onPurchaseFailed: function (h) { return subscribe("iap.failed", h); },
    onRestorePurchasesCompleted: function (h) { return subscribe("iap.restored", h); },

    // RC fetch ngay khi Firebase sẵn sàng (trước consent) nên thường xong trước khi script nghe: đã xong thì gọi h ngay (bất đồng bộ).
    onRemoteConfigFetched: function (h) {
        var delivered = false;
        var active = true;
        var un = subscribe("remoteconfig.fetched", function () { delivered = true; h(); });
        if (available()) {
            call("isRemoteConfigReady", undefined, false).then(function (v) {
                if (v && active && !delivered) { delivered = true; safe(h); }
            });
        }
        return function () { active = false; un(); };
    },
    onUserSourceResolved: function (h) {
        return subscribe("attribution.user_source_resolved", function (n) { h(toUserSource(n)); });
    },
    onNativePause: function (h) { return subscribe("native.pause", h); }
};

// Gắn sẵn receiver global ngay khi module load (không đợi lần gọi đầu) để callback native
// đến sớm vẫn có handler.
ensureInstalled();

module.exports = FGSDK;
module.exports.FGSDK = FGSDK;
module.exports.default = FGSDK;
module.exports.FGSDK_COCOS_VERSION = FGSDK_COCOS_VERSION;
module.exports.FGPurchaseStatus = FGPurchaseStatus;
