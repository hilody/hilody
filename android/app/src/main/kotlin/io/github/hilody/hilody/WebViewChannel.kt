package io.github.hilody.hilody

import android.view.View
import android.view.ViewGroup
import com.pichillilorenzo.flutter_inappwebview_android.InAppWebViewFlutterPlugin
import com.pichillilorenzo.flutter_inappwebview_android.webview.in_app_webview.InAppWebView
import com.pichillilorenzo.flutter_inappwebview_android.webview.in_app_webview.InAppWebViewChromeClient
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Keeps a web page out of full screen, where it covers the app (channel
 * `hilody/web_view`, method `blockFullscreen` with the platform view id).
 * The package has no setting for it, so its chrome client is replaced by one
 * that never attaches the page's full screen view. Must be called before the
 * first load; answers an error when the view cannot be changed.
 */
object WebViewChannel {
    private const val CHANNEL = "hilody/web_view"

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            val id = call.arguments as? Int
            if (call.method != "blockFullscreen" || id == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val web = find(engine.platformViewsController.getPlatformViewById(id))
            val plugin = web?.plugin
            if (web == null || plugin == null) {
                result.error("no_view", null, null)
                return@setMethodCallHandler
            }
            val old = web.inAppWebViewChromeClient
            val client = NoFullscreenClient(plugin, web)
            // The package disposes the client in this field with the view.
            web.inAppWebViewChromeClient = client
            web.webChromeClient = client
            old?.dispose()
            result.success(null)
        }
    }

    private fun find(view: View?): InAppWebView? {
        if (view is InAppWebView) return view
        if (view !is ViewGroup) return null
        return (0 until view.childCount).firstNotNullOfOrNull { find(view.getChildAt(it)) }
    }

    private class NoFullscreenClient(
        plugin: InAppWebViewFlutterPlugin,
        view: InAppWebView,
    ) : InAppWebViewChromeClient(plugin, view, null) {
        override fun onShowCustomView(view: View, callback: CustomViewCallback) {
            callback.onCustomViewHidden()
        }
    }
}
