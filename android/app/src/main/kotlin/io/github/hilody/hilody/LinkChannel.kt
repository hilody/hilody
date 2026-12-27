package io.github.hilody.hilody

import android.content.Context
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Opens a web link in the default handler (`open`) or offers it in the system
 * share sheet (`share`): channel `hilody/links`, argument `url`, answer
 * true/false.
 *
 * Registered with the application context: the engine can outlive the
 * activity, so the intent starts its own task. Only https links with a host
 * and no user info are taken; Dart checks the same rule. Always answers and
 * logs nothing (the link is not ours to write down).
 */
object LinkChannel {
    private const val CHANNEL = "hilody/links"

    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> result.success(start(context, call.argument<String>("url"), ::view))
                "share" -> result.success(start(context, call.argument<String>("url"), ::share))
                else -> result.notImplemented()
            }
        }
    }

    private fun view(uri: Uri): Intent =
        Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE)

    private fun share(uri: Uri): Intent = Intent.createChooser(
        Intent(Intent.ACTION_SEND)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, uri.toString()),
        null,
    )

    private fun start(context: Context, url: String?, intent: (Uri) -> Intent): Boolean {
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
            context.startActivity(intent(uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (e: RuntimeException) {
            // ActivityNotFoundException, SecurityException and a malformed
            // link all land here; the caller always gets an answer.
            false
        }
    }
}
