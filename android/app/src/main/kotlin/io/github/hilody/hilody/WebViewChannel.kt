package io.github.hilody.hilody

import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.view.View
import android.view.ViewGroup
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebView
import android.webkit.WebViewClient
import com.pichillilorenzo.flutter_inappwebview_android.webview.in_app_webview.InAppWebView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * What the package cannot do for a web view (channel `hilody/web_view`, both
 * methods take the platform view id). `terminateRenderer` ends a page that no
 * longer answers. `blockFullscreen` keeps the page out of full screen, where it
 * covers the app, and makes sure the view is destroyed with its platform view.
 * The package has no setting for it, so its chrome client is wrapped in one
 * without the full screen callbacks ([NoFullscreenChromeClient]). Must be called before the
 * first load; answers an error when the view cannot be changed.
 */
object WebViewChannel {
    private const val CHANNEL = "hilody/web_view"

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            val id = call.arguments as? Int
            val block = call.method == "blockFullscreen"
            if (id == null || !(block || call.method == "terminateRenderer")) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val web = find(engine.platformViewsController.getPlatformViewById(id))
            if (!block) {
                result.success(web != null && terminate(web))
                return@setMethodCallHandler
            }
            val client = web?.inAppWebViewChromeClient
            if (web == null || client == null) {
                result.error("no_view", null, null)
                return@setMethodCallHandler
            }
            // The package's client stays in its field, so it is disposed with the view.
            web.webChromeClient = NoFullscreenChromeClient(client)
            destroyWithPlatformView(web)
            result.success(null)
        }
    }

    /**
     * The package's `dispose` puts in a client that lets a dead render process
     * take the app down, and destroys the view only once an empty page loaded,
     * which a dead or busy process never does.
     *
     * The engine takes the view off the window and calls that `dispose` in one
     * main thread message, so the message put in front of the queue here runs
     * right after it, before any callback of the view.
     */
    private fun destroyWithPlatformView(web: InAppWebView) {
        web.addOnAttachStateChangeListener(
            object : View.OnAttachStateChangeListener {
                override fun onViewAttachedToWindow(view: View) = Unit

                override fun onViewDetachedFromWindow(view: View) {
                    val main = Handler(Looper.getMainLooper())
                    val destroy = Message.obtain(main) {
                        // Only `dispose` clears it: a view that left the window
                        // for another reason stays.
                        if (web.plugin != null) return@obtain
                        web.removeOnAttachStateChangeListener(this)
                        web.webViewClient = GoneHandled()
                        (web.parent as? ViewGroup)?.removeView(web)
                        web.destroy()
                    }
                    main.sendMessageAtFrontOfQueue(destroy)
                }
            },
        )
    }

    private fun terminate(web: WebView): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            web.webViewRenderProcess?.terminate() == true

    private class GoneHandled : WebViewClient() {
        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail) = true
    }

    private fun find(view: View?): InAppWebView? {
        if (view is InAppWebView) return view
        if (view !is ViewGroup) return null
        return (0 until view.childCount).firstNotNullOfOrNull { find(view.getChildAt(it)) }
    }
}
