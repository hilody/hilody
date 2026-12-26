package io.github.hilody.hilody

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/** What Dart wants the notice to show. */
data class BackgroundNotice(
    val channel: String,
    val title: String,
    val text: String?,
    val progress: Double?,
    val busy: Boolean,
    val action: String?,
)

/**
 * Keeps the app running through [BackgroundTaskService] (method channel
 * `hilody/background_task`: show, end, askForNotices; event channel
 * `hilody/background_task/events`: action, opened, timedOut).
 *
 * A process-level object, main thread only: the engine outlives its activity,
 * so an engine is registered once and the activity is held weakly. The task
 * stops when the engine that asked for it is destroyed.
 */
object BackgroundTaskChannel {
    private const val CHANNEL = "hilody/background_task"
    private const val EVENTS = "hilody/background_task/events"
    private const val OPENED_ACTION = "io.github.hilody.hilody.BACKGROUND_TASK_OPENED"
    // Permission requests of this channel only; DocumentChannel's 0x7000 range
    // is for activity results.
    private const val PERMISSION_REQUEST = 0x7801
    private const val PREFS = "background_task"
    private const val ASKED = "asked_for_notices"
    private const val ORPHAN_CHECK_MS = 2000L

    private val main = Handler(Looper.getMainLooper())
    private val engines = HashSet<FlutterEngine>()
    private val sinks = HashMap<FlutterEngine, EventChannel.EventSink>()

    /** The notice to show while the task should run; null once it ended. */
    var wanted: BackgroundNotice? = null
        private set

    /** The last notice asked for: a start that was ended at once still needs one. */
    var latest: BackgroundNotice? = null
        private set

    /** Set by the service once it is in the foreground. */
    var service: BackgroundTaskService? = null

    private var owner: FlutterEngine? = null
    private var starting = false
    private val waitingShows = ArrayList<MethodChannel.Result>()
    private val waitingAsks = ArrayList<MethodChannel.Result>()

    // A notice tapped before Dart listened (a start from the notice).
    private var pendingOpened = false
    private var activity: WeakReference<Activity>? = null
    private var asker: WeakReference<Activity>? = null

    /** Called from every `configureFlutterEngine`. */
    fun attach(engine: FlutterEngine, host: Activity) {
        activity = WeakReference(host)
        answerOrphanedAsk(host.applicationContext)
        if (!engines.add(engine)) return
        val app = host.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result -> handle(app, engine, call, result) }
        EventChannel(engine.dartExecutor.binaryMessenger, EVENTS).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    sinks[engine] = events
                    if (pendingOpened) {
                        pendingOpened = false
                        events.success("opened")
                    }
                }

                override fun onCancel(arguments: Any?) {
                    sinks.remove(engine)
                }
            },
        )
        engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() {}

            override fun onEngineWillDestroy() {
                engines.remove(engine)
                sinks.remove(engine)
                if (owner === engine) {
                    owner = null
                    waitingShows.clear()
                    stop()
                }
            }
        })
    }

    /** The intent of a tap on a notice of the task. */
    fun openIntent(context: Context): Intent =
        Intent(context, MainActivity::class.java)
            .setAction(OPENED_ACTION)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    fun onIntent(intent: Intent?) {
        if (intent?.action != OPENED_ACTION) return
        // Recents replays the intent that started a task: not a new tap.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        if (sinks.isEmpty()) pendingOpened = true else emit("opened")
    }

    fun emit(event: String) {
        for (sink in sinks.values.toList()) sink.success(event)
    }

    /** Ends the task, also one that is still starting. */
    fun stop() {
        wanted = null
        service?.finish()
    }

    /** The service answered the start: in the foreground, or refused. */
    fun started(ok: Boolean) {
        starting = false
        if (!ok) wanted = null
        for (result in waitingShows) result.success(ok)
        waitingShows.clear()
    }

    private fun handle(
        context: Context,
        engine: FlutterEngine,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        when (call.method) {
            "show" -> {
                val notice = noticeOf(call.arguments as? Map<*, *>)
                    ?: return result.error("bad_arguments", "missing notice", null)
                owner = engine
                show(context, notice, result)
            }
            "end" -> {
                stop()
                noticeOf(call.argument<Map<*, *>>("last"))?.let {
                    BackgroundTaskService.showLast(context, it)
                }
                result.success(true)
            }
            "askForNotices" -> askForNotices(context, result)
            else -> result.notImplemented()
        }
    }

    private fun noticeOf(map: Map<*, *>?): BackgroundNotice? {
        if (map == null) return null
        return BackgroundNotice(
            channel = map["channel"] as? String ?: return null,
            title = map["title"] as? String ?: return null,
            text = map["text"] as? String,
            progress = (map["progress"] as? Number)?.toDouble(),
            busy = map["busy"] as? Boolean ?: false,
            action = map["action"] as? String,
        )
    }

    private fun show(context: Context, notice: BackgroundNotice, result: MethodChannel.Result) {
        wanted = notice
        latest = notice
        BackgroundTaskService.cancelLast(context)
        service?.let {
            it.update()
            result.success(true)
            return
        }
        waitingShows.add(result)
        if (starting) return
        starting = true
        try {
            val name =
                context.startForegroundService(Intent(context, BackgroundTaskService::class.java))
            // Dropped without a word: the user restricted the app's battery use.
            if (name == null) started(false)
        } catch (e: IllegalStateException) {
            // ForegroundServiceStartNotAllowedException (API 31+): not on screen.
            refused(e)
        } catch (e: SecurityException) {
            refused(e)
        }
    }

    private fun refused(e: RuntimeException) {
        Log.w("BackgroundTask", "start refused: ${e.javaClass.simpleName}")
        started(false)
    }

    private fun askForNotices(context: Context, result: MethodChannel.Result) {
        val host = activity?.get()
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED ||
            prefs.getBoolean(ASKED, false) ||
            (waitingAsks.isEmpty() && (host == null || host.isFinishing || host.isDestroyed))
        ) {
            result.success(enabled(context))
            return
        }
        waitingAsks.add(result)
        if (waitingAsks.size > 1) return
        asker = WeakReference(host)
        host!!.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION_REQUEST)
    }

    /** False when the request is not one of this channel. */
    fun onRequestPermissionsResult(
        context: Context,
        requestCode: Int,
        permissions: Array<out String>,
    ): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        // Empty: the dialog never showed (another request was open), ask later.
        if (permissions.isNotEmpty()) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(ASKED, true).apply()
        }
        answerAsks(context)
        return true
    }

    /** Called from `MainActivity.onDestroy` of [host]. */
    fun detach(host: Activity) {
        // Destroyed for good: nobody delivers the result. Otherwise the
        // re-created activity gets it.
        if (asker?.get() === host && host.isFinishing) answerAsks(host.applicationContext)
        if (activity?.get() === host) activity = null
    }

    // The asking activity is gone and a new one attached: a result, if any,
    // comes right with its creation. After that, stop waiting.
    private fun answerOrphanedAsk(context: Context) {
        if (waitingAsks.isEmpty() || asker?.get()?.isDestroyed == false) return
        val orphan = waitingAsks.first()
        main.postDelayed({
            if (waitingAsks.firstOrNull() === orphan) answerAsks(context)
        }, ORPHAN_CHECK_MS)
    }

    private fun answerAsks(context: Context) {
        val on = enabled(context)
        for (result in waitingAsks) result.success(on)
        waitingAsks.clear()
    }

    private fun enabled(context: Context): Boolean =
        context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()
}
