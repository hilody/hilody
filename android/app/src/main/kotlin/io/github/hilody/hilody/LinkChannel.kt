package io.github.hilody.hilody

import android.content.Context
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Opens a web link in the default handler (`open`) or offers it in the system
 * share sheet (`share`); `openExternal` opens a link the user was asked about.
 * Channel `hilody/links`, argument `url`, answer true/false.
 *
 * Registered with the application context: the engine can outlive the
 * activity, so the intent starts its own task. `open` and `share` take only
 * https links with a host and no user info; `openExternal` also takes http
 * ones and any tg link. Dart checks the same rules. Always answers and
 * logs nothing (the link is not ours to write down).
 */
object LinkChannel {
    private const val CHANNEL = "hilody/links"

    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> result.success(start(context, call.argument<String>("url"), ::isOpenable, ::view))
                "share" -> result.success(start(context, call.argument<String>("url"), ::isOpenable, ::share))
                "openExternal" -> result.success(start(context, call.argument<String>("url"), ::isExternal, ::view))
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

    private fun isOpenable(uri: Uri): Boolean =
        "https".equals(uri.scheme, ignoreCase = true) && hasPlainHost(uri)

    private fun isExternal(uri: Uri): Boolean =
        "tg".equals(uri.scheme, ignoreCase = true) ||
            isOpenable(uri) ||
            ("http".equals(uri.scheme, ignoreCase = true) && hasPlainHost(uri))

    private fun hasPlainHost(uri: Uri): Boolean =
        !uri.host.isNullOrEmpty() &&
            uri.userInfo == null &&
            uri.encodedAuthority?.contains('@') != true

    private fun start(
        context: Context,
        url: String?,
        allowed: (Uri) -> Boolean,
        intent: (Uri) -> Intent,
    ): Boolean {
        if (url == null) return false
        return try {
            val uri = Uri.parse(url)
            if (!allowed(uri)) return false
            context.startActivity(intent(uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (e: RuntimeException) {
            // ActivityNotFoundException, SecurityException and a malformed
            // link all land here; the caller always gets an answer.
            false
        }
    }
}
