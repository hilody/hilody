package io.github.hilody.hilody

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.OsConstants
import android.webkit.MimeTypeMap
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileNotFoundException
import java.io.InputStream
import java.io.OutputStream
import java.lang.ref.WeakReference
import java.security.MessageDigest
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.SynchronousQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/**
 * Single-document access through the Storage Access Framework (channel
 * `hilody/documents`): open and create dialogs, bounded read into memory or
 * into a file, write of bytes or of a file (read back), discard.
 *
 * This is a process-level object: the engine is cached and outlives any one
 * activity, so the pending dialog request lives here, not in an activity. The
 * activity is held weakly and replaced on every attach.
 */
object DocumentChannel {
    private const val CHANNEL = "hilody/documents"
    // Each dialog gets its own request code from this range, so the result of
    // an old picker can never answer a newer request.
    private const val REQUEST_BASE = 0x7000
    private const val REQUEST_RANGE = 0x0800
    private const val DEFAULT_MIME = "application/octet-stream"
    private const val ORPHAN_CHECK_MS = 2000L

    private const val PROVIDER_DEADLINE_MS = 30_000L
    // A whole document is copied, maybe from a slow provider.
    private const val COPY_DEADLINE_MS = 10 * 60_000L

    // No queue: a call never waits behind a stalled provider, and when every
    // thread is stuck the next one is refused at once.
    private val executor = ThreadPoolExecutor(0, 8, 30, TimeUnit.SECONDS, SynchronousQueue()) { r ->
        Thread(r, "hilody-documents").apply { isDaemon = true }
    }
    private val main = Handler(Looper.getMainLooper())

    // The dialog in flight. Touched on the main looper only.
    private var pending: Pending? = null
    private var activity: WeakReference<Activity>? = null
    private var requestCounter = 0

    // Application context kept from attach: it outlives every activity, so a
    // pick is still delivered when another instance's detach cleared `activity`.
    private var appContext: Context? = null

    // [owner] is the activity that launched the dialog.
    private class Pending(
        val requestCode: Int,
        val result: MethodChannel.Result,
        val owner: WeakReference<Activity>,
    )

    /** The request's activity was destroyed: only a re-created one can deliver its result. */
    private fun Pending.ownerGone(): Boolean = owner.get()?.isDestroyed ?: true

    /**
     * Called from every `configureFlutterEngine`; keeps only a weak activity.
     * [restored] is true when the activity was re-created from saved state.
     */
    fun attach(engine: FlutterEngine, activity: Activity, restored: Boolean) {
        this.activity = WeakReference(activity)
        appContext = activity.applicationContext
        // A dialog whose owner was destroyed may still deliver its result to
        // this restored activity, in the same main-looper message as its
        // creation. Give it a moment, then answer null so Dart never waits
        // forever. An owner that is still alive keeps its request (MainActivity is
        // singleTask, so a second live instance is not expected).
        val orphan = pending
        if (orphan != null && restored && orphan.ownerGone()) {
            main.postDelayed({
                if (pending === orphan) answerPending(null)
            }, ORPHAN_CHECK_MS)
        }
        val context = activity.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            handle(context, call, result)
        }
    }

    /** Called from `MainActivity.onDestroy` of [activity]. */
    fun detach(activity: Activity) {
        if (this.activity?.get() === activity) {
            this.activity = null
        }
        val open = pending ?: return
        // Destroyed for good (task swiped away): nobody can deliver the result.
        // Otherwise the request is kept for the re-created activity (see attach).
        if (open.owner.get() === activity && activity.isFinishing) answerPending(null)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val current = pending ?: return false
        if (current.requestCode != requestCode) return false
        pending = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        val context = appContext
        if (uri == null || context == null) {
            current.result.success(null)
            return true
        }
        // Resolving the display name can touch the provider: off the main thread.
        background(current.result, PROVIDER_DEADLINE_MS) { signal -> describe(context, uri, signal) }
        return true
    }

    private fun answerPending(value: Any?) {
        val current = pending ?: return
        pending = null
        current.result.success(value)
    }

    private fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> {
                val mimes = (call.argument<List<String>>("mimeTypes") ?: emptyList()).distinct()
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    if (mimes.isNotEmpty()) putExtra(Intent.EXTRA_MIME_TYPES, mimes.toTypedArray())
                }
                launch(intent, result)
            }
            "create" -> {
                val name = call.argument<String>("name") ?: "playlist.m3u8"
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mimeFor(name)
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                launch(intent, result)
            }
            "read", "readFile", "write", "writeFile", "discard" -> io(context, call, result)
            else -> result.notImplemented()
        }
    }

    /**
     * MIME type from the extension of [name]. A MIME whose default extension
     * differs from the name's makes the provider append its own
     * (`Mix.m3u8.m3u`), so the extension decides.
     */
    private fun mimeFor(name: String): String {
        val ext = name.substringAfterLast('.', "").lowercase()
        if (ext.isEmpty()) return DEFAULT_MIME
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: DEFAULT_MIME
    }

    private fun launch(intent: Intent, result: MethodChannel.Result) {
        val host = activity?.get()
        val open = pending
        if (open != null) {
            // A request whose owner is alive keeps the dialog; one whose owner
            // was destroyed is an orphan: it ends as cancelled and this one
            // proceeds.
            if (!open.ownerGone()) {
                result.error("busy", "another document dialog is open", null)
                return
            }
            answerPending(null)
        }
        if (host == null || host.isFinishing || host.isDestroyed) {
            result.success(null)
            return
        }
        val requestCode = REQUEST_BASE + (requestCounter++ % REQUEST_RANGE)
        val request = Pending(requestCode, result, WeakReference(host))
        pending = request
        try {
            host.startActivityForResult(intent, requestCode)
        } catch (e: Exception) {
            // Whatever the launch threw, the request is over and answered once.
            if (pending === request) pending = null
            result.error(if (e is ActivityNotFoundException) "unavailable" else "io", e.message, null)
        }
    }

    /**
     * Runs [work] off the main thread and answers [result] exactly once, from
     * the main looper: with its outcome, or with an error after [deadlineMs],
     * when the provider is also told to cancel.
     */
    private fun background(
        result: MethodChannel.Result,
        deadlineMs: Long?,
        work: (CancellationSignal) -> Any?,
    ) {
        val signal = CancellationSignal()
        var open: MethodChannel.Result? = result // main looper only
        fun answer(send: MethodChannel.Result.() -> Unit) {
            open?.send()
            open = null
        }
        val deadline = Runnable {
            if (open == null) return@Runnable
            answer { error("io", "the document provider did not answer", null) }
            // cancel() calls into the provider: not on the main thread.
            Thread { signal.cancel() }.start()
        }
        fun fail(code: String, e: Throwable) {
            main.post {
                main.removeCallbacks(deadline)
                // The class of the cause, for the log: never a path or a uri.
                answer { error(code, e.message, e.cause?.javaClass?.simpleName) }
            }
        }
        try {
            executor.execute {
                try {
                    val reply = work(signal)
                    main.post {
                        main.removeCallbacks(deadline)
                        answer { success(reply) }
                    }
                } catch (e: TooLarge) {
                    fail("too_large", e)
                } catch (e: Mismatch) {
                    fail("mismatch", e)
                } catch (e: NotOpened) {
                    fail("not_opened", e)
                } catch (e: FileNotFoundException) {
                    // A full storage can also show as a file that cannot be made.
                    fail(if (isNoSpace(e)) "no_space" else "not_found", e)
                } catch (e: SecurityException) {
                    fail("permission", e)
                } catch (e: Throwable) {
                    // Always answer: an unanswered call would hang the Dart future.
                    fail(if (isNoSpace(e)) "no_space" else "io", e)
                }
            }
        } catch (e: RejectedExecutionException) {
            answer { error("busy", "too many document calls are stuck", null) }
            return
        }
        if (deadlineMs != null) main.postDelayed(deadline, deadlineMs)
    }

    /**
     * {uri, name, displayName, authority, documentId, hadContent} of a picked
     * document. `hadContent` is false only for a document that says it is empty
     * and reads empty: the create dialog also answers an existing one the user chose to overwrite.
     */
    private fun describe(context: Context, uri: Uri, signal: CancellationSignal): Map<String, Any?> {
        var name: String? = null
        var size: Long? = null
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        // The dialog may already have made the document: a provider that fails
        // here must not cost its uri, or nobody can delete it.
        try {
            context.contentResolver.query(uri, columns, null, null, null, signal)?.use {
                if (it.moveToFirst()) {
                    val nameAt = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameAt >= 0) name = it.getString(nameAt)
                    val sizeAt = it.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeAt >= 0 && !it.isNull(sizeAt)) size = it.getLong(sizeAt)
                }
            }
        } catch (e: Exception) {
            // Name and size stay unknown, so the document counts as holding something.
        }
        val documentId = try {
            if (DocumentsContract.isDocumentUri(context, uri)) DocumentsContract.getDocumentId(uri) else null
        } catch (e: IllegalArgumentException) {
            null
        }
        return mapOf(
            "uri" to uri.toString(),
            "name" to name,
            "displayName" to name,
            "authority" to uri.authority,
            "documentId" to documentId,
            "hadContent" to (size != 0L || !readsEmpty(context, uri, signal)),
        )
    }

    /** A provider may report no size for a document that holds something. */
    private fun readsEmpty(context: Context, uri: Uri, signal: CancellationSignal): Boolean = try {
        context.contentResolver.openAssetFileDescriptor(uri, "r", signal)?.createInputStream()?.use { it.read() == -1 } ?: false
    } catch (e: Exception) {
        false
    }

    private fun io(context: Context, call: MethodCall, result: MethodChannel.Result) {
        val uri = call.argument<String>("uri")?.let { Uri.parse(it) }
        if (uri == null) {
            result.error("args", "missing uri", null)
            return
        }
        // A write or delete is not cut short: an error answer would not stop it.
        val deadline = when (call.method) {
            "read" -> PROVIDER_DEADLINE_MS
            "readFile" -> COPY_DEADLINE_MS
            else -> null
        }
        background(result, deadline) { signal ->
            when (call.method) {
                "read" -> readBounded(context, uri, (call.argument<Number>("max") ?: 0).toLong(), signal)
                "readFile" -> {
                    val path = call.argument<String>("path") ?: throw FileNotFoundException("missing path")
                    copyBounded(context, uri, File(path), (call.argument<Number>("max") ?: 0).toLong(), signal)
                    null
                }
                "write" -> {
                    val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                    openForWrite(context, uri).use { it.write(bytes) }
                    null
                }
                "writeFile" -> {
                    val path = call.argument<String>("path") ?: throw FileNotFoundException("missing path")
                    writeVerified(context, uri, File(path))
                    null
                }
                else -> DocumentsContract.deleteDocument(context.contentResolver, uri)
            }
        }
    }

    private fun openForWrite(context: Context, uri: Uri): OutputStream {
        // "wt" truncates: a shorter content must not keep an old tail.
        val stream = try {
            context.contentResolver.openOutputStream(uri, "wt")
        } catch (e: Exception) {
            // Some providers refuse "wt". Plain "w" is equivalent on an empty
            // document; on an existing one the read back of `writeFile` catches
            // an old tail.
            if (e is IllegalArgumentException || e is FileNotFoundException ||
                e is UnsupportedOperationException
            ) {
                context.contentResolver.openOutputStream(uri, "w")
            } else {
                throw e
            }
        }
        return stream ?: throw FileNotFoundException("no output stream")
    }

    /** Copies [source] to [uri], then reads [uri] again and compares SHA-256. */
    private fun writeVerified(context: Context, uri: Uri, source: File) {
        val written = beforeTarget { source.inputStream() }.use { input ->
            beforeTarget { openForWrite(context, uri) }.use { output -> digestOf(input, output) }
        }
        val stored = context.contentResolver.openInputStream(uri)
            ?: throw FileNotFoundException("no input stream")
        if (!MessageDigest.isEqual(written, stored.use { digestOf(it, null) })) {
            throw Mismatch()
        }
    }

    /** SHA-256 of [input], read 64 KiB at a time and copied to [output] if given. */
    private fun digestOf(input: InputStream, output: OutputStream?): ByteArray {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) return digest.digest()
            digest.update(buffer, 0, n)
            output?.write(buffer, 0, n)
        }
    }

    private fun isNoSpace(error: Throwable): Boolean = generateSequence(error) { it.cause }.any {
        (it is ErrnoException && (it.errno == OsConstants.ENOSPC || it.errno == OsConstants.EDQUOT)) ||
            it.message?.contains("ENOSPC") == true
    }

    private class TooLarge : Exception("document is larger than the limit")

    private class Mismatch : Exception("the document does not read back as written")

    /** A failure before the target was touched. */
    private class NotOpened(cause: Exception) : Exception(cause.message, cause)

    private fun <T> beforeTarget(open: () -> T): T = try {
        open()
    } catch (e: Exception) {
        throw NotOpened(e)
    }

    /** Copies [uri] into [target], at most [max] bytes, 64 KiB at a time. No half file stays. */
    private fun copyBounded(context: Context, uri: Uri, target: File, max: Long, signal: CancellationSignal) {
        var copied = false
        try {
            val stream = context.contentResolver.openAssetFileDescriptor(uri, "r", signal)?.createInputStream()
                ?: throw FileNotFoundException("no input stream")
            stream.use { input ->
                target.outputStream().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        signal.throwIfCanceled()
                        val n = input.read(buffer)
                        if (n < 0) break
                        total += n
                        if (total > max) throw TooLarge()
                        output.write(buffer, 0, n)
                    }
                }
            }
            copied = true
        } finally {
            if (!copied) target.delete()
        }
    }

    /** At most [max] bytes; one byte more is [TooLarge], so nothing bigger crosses the channel. */
    private fun readBounded(context: Context, uri: Uri, max: Long, signal: CancellationSignal): ByteArray {
        val stream = context.contentResolver.openAssetFileDescriptor(uri, "r", signal)?.createInputStream()
            ?: throw FileNotFoundException("no input stream")
        stream.use { input ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            var total = 0L
            while (true) {
                signal.throwIfCanceled()
                val n = input.read(buffer)
                if (n < 0) break
                total += n
                if (total > max) throw TooLarge()
                out.write(buffer, 0, n)
            }
            return out.toByteArray()
        }
    }
}
