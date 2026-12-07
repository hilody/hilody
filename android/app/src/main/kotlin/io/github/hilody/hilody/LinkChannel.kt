package io.github.hilody.hilody

import android.content.Context
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Opens a web link in the default handler (channel `kanaru/links`, method
 * `open`, argument `url`, answer true/false).
 *
 * Registered with the application context: the engine can outlive the
 * activity, so the intent starts its own task. Only https links with a host
 * and no user info are opened; Dart checks the same rule. Always answers and
 * logs nothing (the link is not ours to write down).
 */
object LinkChannel {
    private const val CHANNEL = "kanaru/links"

    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "open") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            result.success(open(context, call.argument<String>("url")))
        }
    }

    private fun open(context: Context, url: String?): Boolean {
        if (url == null) return false
        return try {
            val uri = Uri.parse(url)
            if (!"https".equals(uri.scheme, ignoreCase = true) ||
                uri.host.isNullOrEmpty() ||
                uri.userInfo != null ||
                uri.encodedAuthority?.contains('@') == true
            ) {
                return false
            }
            val intent = Intent(Intent.ACTION_VIEW, uri)
                .addCategory(Intent.CATEGORY_BROWSABLE)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            true
        } catch (e: RuntimeException) {
            // ActivityNotFoundException, SecurityException and a malformed
            // link all land here; the caller always gets an answer.
            false
        }
    }
}
