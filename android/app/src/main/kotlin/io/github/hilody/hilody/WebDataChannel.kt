package io.github.hilody.hilody

import android.util.Log
import android.webkit.CookieManager
import android.webkit.WebStorage
import androidx.webkit.CookieManagerCompat
import androidx.webkit.WebStorageCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Removes the data of every web page shown in the app (channel
 * `hilody/web_data`, method `clear`): cookies, storage, caches and service
 * workers. Answers true when done, false when the installed WebView cannot do
 * it (Dart then removes what the package can reach), and an error when it
 * failed. Calls arrive on the main thread, which the WebView API requires.
 *
 * `cookies(url)` and `setCookie(url, line)` pass raw cookie lines through; Dart
 * parses and builds them. Cookie values never go into a log or an error.
 */
object WebDataChannel {
    private const val CHANNEL = "hilody/web_data"

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "clear" -> clear(result)
                "clearSite" -> guarded(result) { clearSite(call.argument<String>("url")!!, result) }
                "cookies" -> guarded(result) { cookies(call.argument<String>("url")!!, result) }
                "setCookie" -> guarded(result) {
                    setCookie(call.argument<String>("url")!!, call.argument<String>("line")!!, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun guarded(result: MethodChannel.Result, block: () -> Unit) {
        try {
            block()
        } catch (e: RuntimeException) {
            // The type only: the message could carry a cookie.
            Log.w("WebDataChannel", "site call failed: ${e.javaClass.simpleName}")
            result.error("failed", null, null)
        }
    }

    private fun clearSite(url: String, result: MethodChannel.Result) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.DELETE_BROWSING_DATA)) {
            result.success(false)
            return
        }
        WebStorageCompat.deleteBrowsingDataForSite(WebStorage.getInstance(), url) { result.success(true) }
    }

    private fun cookies(url: String, result: MethodChannel.Result) {
        val manager = CookieManager.getInstance()
        result.success(
            if (WebViewFeature.isFeatureSupported(WebViewFeature.GET_COOKIE_INFO)) {
                CookieManagerCompat.getCookieInfo(manager, url)
            } else {
                manager.getCookie(url)?.split("; ") ?: emptyList()
            },
        )
    }

    private fun setCookie(url: String, line: String, result: MethodChannel.Result) {
        val manager = CookieManager.getInstance()
        manager.setCookie(url, line) {
            manager.flush()
            result.success(null)
        }
    }

    private fun clear(result: MethodChannel.Result) {
        try {
            if (!WebViewFeature.isFeatureSupported(WebViewFeature.DELETE_BROWSING_DATA)) {
                result.success(false)
                return
            }
            WebStorageCompat.deleteBrowsingData(WebStorage.getInstance()) { result.success(true) }
        } catch (e: RuntimeException) {
            // Also a missing or disabled WebView. The type only: no addresses.
            Log.w("WebDataChannel", "clear failed: ${e.javaClass.simpleName}")
            result.error("failed", null, null)
        }
    }
}
