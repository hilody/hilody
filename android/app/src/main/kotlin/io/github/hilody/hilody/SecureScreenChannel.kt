package io.github.hilody.hilody

import android.app.Activity
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * `FLAG_SECURE` of the app's window: channel `hilody/secure_screen`, method
 * `set` with `secure`.
 *
 * The flag belongs to a window, so the wish is kept here and put on the window
 * of a re-created activity. A new engine means new Dart code that holds
 * nothing, so it starts unblocked.
 */
object SecureScreenChannel {
    private const val CHANNEL = "hilody/secure_screen"

    private var engine = WeakReference<FlutterEngine>(null)
    private var activity = WeakReference<Activity>(null)
    private var secure = false

    fun attach(flutterEngine: FlutterEngine, host: Activity) {
        if (engine.get() !== flutterEngine) {
            engine = WeakReference(flutterEngine)
            secure = false
        }
        activity = WeakReference(host)
        apply()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "set") {
                secure = call.argument<Boolean>("secure") == true
                apply()
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun apply() {
        val window = activity.get()?.window ?: return
        if (secure) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }
}
