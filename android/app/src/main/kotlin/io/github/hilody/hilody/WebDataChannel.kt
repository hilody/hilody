package io.github.hilody.hilody

import android.util.Log
import android.webkit.WebStorage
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
 */
object WebDataChannel {
    private const val CHANNEL = "hilody/web_data"

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "clear") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            clear(result)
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
