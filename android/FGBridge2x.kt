package com.funtap.global.sdk.bridge.cocos2x

import android.app.Activity
import android.content.Intent
import org.cocos2dx.lib.Cocos2dxActivity
import org.cocos2dx.lib.Cocos2dxJavascriptJavaBridge
import com.funtap.global.sdk.FGSDK
import com.funtap.global.sdk.HandleDeepLinkIntent
import com.funtap.global.sdk.bridge.FGBridgeCore

/**
 * Glue MỎNG nối FGBridgeCore (cross-platform) vào kênh JS↔native của **Cocos Creator 2.4.x**
 * (cocos2d-x-lite). Tương đương FGBridgeAndroid của bản 3.8 nhưng dùng cơ chế 2.4:
 *   JS→native : jsb.reflection.callStaticMethod(FGBridge2x, "send", json)  → send(json)
 *   native→JS : Cocos2dxJavascriptJavaBridge.evalString("window.__FGSDK_onNative(<json>)") (GL thread)
 *
 * ⚠️ Đây là FILE GIAO HÀNG — copy vào project native Cocos 2.4:
 *      build/jsb-link/frameworks/runtime-src/proj.android-studio/app/src/com/funtap/global/sdk/bridge/cocos2x/
 *    (hoặc thư mục src app tương ứng). Cần Kotlin plugin trong app (SDK là Kotlin → đằng nào cũng cần
 *    kotlin-stdlib). Class org.cocos2dx.lib.* do engine 2.4 cấp sẵn.
 *
 * Cách dùng trong AppActivity (org.cocos2dx.javascript.AppActivity):
 *   override fun onCreate(savedInstanceState: Bundle?) {
 *       super.onCreate(savedInstanceState)
 *       FGBridge2x.install(this)
 *   }
 *   override fun onNewIntent(intent: Intent) {
 *       super.onNewIntent(intent)
 *       FGBridge2x.onNewIntent(intent)
 *   }
 */
object FGBridge2x {

    private var installed = false
    @Volatile private var glActivity: Cocos2dxActivity? = null

    /** Gọi 1 lần trong AppActivity.onCreate (sau super). */
    @JvmStatic
    fun install(activity: Activity) {
        if (installed) return
        installed = true
        glActivity = activity as? Cocos2dxActivity

        // 1) Khởi tạo SDK với Activity context.
        FGSDK.init(activity)

        // 2) native → JS: đẩy chuỗi JSON event về script qua evalString (GL thread).
        FGBridgeCore.emit = { json -> evalToScript(json) }

        // 3) Đăng ký forward mọi public event/callback → emit.
        FGBridgeCore.start()
    }

    /**
     * JS → native. Gọi từ JS: jsb.reflection.callStaticMethod(
     *   "com/funtap/global/sdk/bridge/cocos2x/FGBridge2x", "send", "(Ljava/lang/String;)V", json).
     */
    @JvmStatic
    fun send(json: String) {
        FGBridgeCore.handle(json)
    }

    /** Gọi trong AppActivity.onNewIntent để bắt AppsFlyer OneLink / deeplink (spec §12). */
    @JvmStatic
    fun onNewIntent(intent: Intent) {
        FGSDK.HandleDeepLinkIntent(intent)
    }

    private fun evalToScript(json: String) {
        val act = glActivity ?: return
        val code = "(function(){var f=(typeof window!=='undefined'&&window.__FGSDK_onNative)||" +
                "(typeof globalThis!=='undefined'&&globalThis.__FGSDK_onNative);if(f)f(" +
                jsStringLiteral(json) + ");})();"
        // evalString phải chạy trên GL thread của cocos2d-x.
        act.runOnGLThread { Cocos2dxJavascriptJavaBridge.evalString(code) }
    }

    /**
     * Escape 1 chuỗi thành JS string literal an toàn.
     * Xử lý riêng U+2028 (0x2028) / U+2029 (0x2029) — hợp lệ trong JSON nhưng làm VỠ JS literal.
     */
    private fun jsStringLiteral(s: String): String {
        val sb = StringBuilder(s.length + 2)
        sb.append('"')
        for (c in s) {
            val code = c.code
            when {
                c == '\\' -> sb.append("\\\\")
                c == '"' -> sb.append("\\\"")
                c == '\n' -> sb.append("\\n")
                c == '\r' -> sb.append("\\r")
                c == '\t' -> sb.append("\\t")
                code == 0x2028 -> sb.append("\\u2028")
                code == 0x2029 -> sb.append("\\u2029")
                code < 0x20 -> sb.append("\\u").append(code.toString(16).padStart(4, '0'))
                else -> sb.append(c)
            }
        }
        sb.append('"')
        return sb.toString()
    }
}
