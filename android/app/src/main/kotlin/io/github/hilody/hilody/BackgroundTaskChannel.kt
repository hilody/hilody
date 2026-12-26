package io.github.hilody.hilody

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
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

/** What the system counts the work as; the one place a service type comes from. */
enum class BackgroundWork(val wire: String, val serviceType: Int) {
    TRANSFER("transfer", ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC),
    SERVE("serve", ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE),
}

/** Everything about one task; kept for the whole run, so its ids are stable. */
class BackgroundTask(val id: String, index: Int) {
    // Above audio_service's 1124.
    val noticeId = 2001 + index

    var work = BackgroundWork.TRANSFER

    /** The last notice asked for: a start that was ended at once still needs one. */
    var notice = BackgroundNotice("", "", null, null, false, null)

    /** True from `show` until the task ends. */
    var wanted = false

    var postedAt = 0L
    var postQueued = false
    val postLater = Runnable {
        postQueued = false
        BackgroundTaskChannel.service?.post(this)
    }
}

/**
 * Keeps the app running through [BackgroundTaskService] (method channel
 * `hilody/background_task`: show, end, askForNotices; event channel
 * `hilody/background_task/events`: {task, event} with action, opened,
 * timedOut). Each task has an id; one service serves them all.
 *
 * A process-level object, main thread only: the engine outlives its activity,
 * so an engine is registered once and the activity is held weakly. All tasks
 * end when the engine that asked last is destroyed.
 */
object BackgroundTaskChannel {
    private const val CHANNEL = "hilody/background_task"
    private const val EVENTS = "hilody/background_task/events"
    private const val OPENED_ACTION = "io.github.hilody.hilody.BACKGROUND_TASK_OPENED."
    // Permission requests of this channel only; DocumentChannel's 0x7000 range
    // is for activity results.
    private const val PERMISSION_REQUEST = 0x7801
    private const val PREFS = "background_task"
    private const val ASKED = "asked_for_notices"
    private const val ORPHAN_CHECK_MS = 2000L

    private val main = Handler(Looper.getMainLooper())
    private val engines = HashSet<FlutterEngine>()
    private val sinks = HashMap<FlutterEngine, EventChannel.EventSink>()

    /** By id, in the order first seen. */
    val tasks = LinkedHashMap<String, BackgroundTask>()

    /** The task of the last `show`. */
    var latest: BackgroundTask? = null
        private set

    /** Set by the service once it is in the foreground. */
    var service: BackgroundTaskService? = null

    private var owner: FlutterEngine? = null
    private var starting = false
    private val waitingShows = ArrayList<MethodChannel.Result>()
    private val waitingAsks = ArrayList<MethodChannel.Result>()

    // Notices tapped before Dart listened (a start from the notice).
    private val pendingOpened = LinkedHashSet<String>()
    private var activity: WeakReference<Activity>? = null
    private var asker: WeakReference<Activity>? = null

    /** Called from every `configureFlutterEngine`. */
    fun attach(engine: FlutterEngine, host: Activity) {
        activity = WeakReference(host)
        answerOrphanedAsk(host.applicationContext)
        if (!engines.add(engine)) return
        val app = host.applicationContext
        if (service == null && !starting) BackgroundTaskService.cancelStale(app)
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result -> handle(app, engine, call, result) }
        EventChannel(engine.dartExecutor.binaryMessenger, EVENTS).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    sinks[engine] = events
                    // Dart keeps each until its own task is listened to.
                    for (id in pendingOpened) events.success(event(id, "opened"))
                    pendingOpened.clear()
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
                    endAll()
                }
            }
        })
    }

    /** The intent of a tap on a notice of the task [id]. */
    fun openIntent(context: Context, id: String): Intent =
        Intent(context, MainActivity::class.java)
            // The id is in the action: it keeps the PendingIntents of the tasks
            // apart, and a data URI would be taken for a deep link.
            .setAction(OPENED_ACTION + id)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    fun onIntent(intent: Intent?) {
        val action = intent?.action ?: return
        if (!action.startsWith(OPENED_ACTION)) return
        // Recents replays the intent that started a task: not a new tap.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val id = action.removePrefix(OPENED_ACTION)
        if (sinks.isEmpty()) pendingOpened.add(id) else emit(id, "opened")
    }

    fun emit(id: String, name: String) {
        for (sink in sinks.values.toList()) sink.success(event(id, name))
    }

    private fun event(id: String, name: String) = mapOf("task" to id, "event" to name)

    /** The tasks that run or wait for the service. */
    fun running(): List<BackgroundTask> = tasks.values.filter { it.wanted }

    private fun taskOf(id: String) = tasks.getOrPut(id) { BackgroundTask(id, tasks.size) }

    /** Ends every task, also those still starting; returns the ones ended. */
    fun endAll(): List<BackgroundTask> {
        val ended = running()
        for (task in ended) task.wanted = false
        service?.finish()
        return ended
    }

    /** The service answered the start: in the foreground, or refused. */
    fun started(ok: Boolean) {
        starting = false
        if (!ok) for (task in tasks.values) task.wanted = false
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
                val id = call.argument<String>("id")
                val work = BackgroundWork.values()
                    .firstOrNull { it.wire == call.argument<String>("work") }
                val notice = noticeOf(call.arguments as? Map<*, *>)
                if (id == null || work == null || notice == null) {
                    return result.error("bad_arguments", "missing id, work or notice", null)
                }
                owner = engine
                val task = taskOf(id)
                task.work = work
                task.notice = notice
                show(context, task, result)
            }
            "end" -> {
                val id = call.argument<String>("id")
                    ?: return result.error("bad_arguments", "missing id", null)
                val task = taskOf(id)
                task.wanted = false
                service?.drop(task)
                val last = noticeOf(call.argument<Map<*, *>>("last"))
                if (last == null) {
                    BackgroundTaskService.cancelLast(context, task)
                } else {
                    BackgroundTaskService.showLast(context, task, last)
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

    private fun show(context: Context, task: BackgroundTask, result: MethodChannel.Result) {
        task.wanted = true
        latest = task
        service?.let {
            val ok = it.update(task)
            if (ok) {
                BackgroundTaskService.cancelLast(context, task)
            } else {
                // Its daily time is used up; what else runs goes on.
                task.wanted = false
                it.drop(task)
            }
            result.success(ok)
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
