package io.github.hilody.hilody

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log

/**
 * The foreground service behind [BackgroundTaskChannel], which holds the tasks.
 * One notice per task; the service is in the foreground with one of them, and
 * has the types of all of them. It holds a wake lock of [LOCK_MS], renewed by every update, and
 * never outlives the Flutter engine or the app's task.
 */
class BackgroundTaskService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var lock: PowerManager.WakeLock? = null

    /** The task whose notice keeps the service in the foreground. */
    private var shown: BackgroundTask? = null

    /** The service types last asked for, and those the system gave. */
    private var types = 0
    private var given = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when {
            intent == null -> stopSelf()
            intent.action?.startsWith(ACTION_BUTTON) == true -> {
                BackgroundTaskChannel.emit(intent.action!!.removePrefix(ACTION_BUTTON), "action")
                // With the id: a start that came meanwhile keeps the service.
                if (BackgroundTaskChannel.service !== this) stopSelf(startId)
            }
            else -> start()
        }
        return START_NOT_STICKY
    }

    // A started foreground service must call startForeground, also when every
    // task was ended meanwhile.
    private fun start() {
        val wanted = BackgroundTaskChannel.running()
        val first = wanted.firstOrNull()
            ?: BackgroundTaskChannel.latest
            ?: BackgroundTask("", 0)
        try {
            enterForeground(first)
        } catch (e: RuntimeException) {
            // SecurityException, or ForegroundServiceStartNotAllowedException
            // (the daily time is used up, or the app left the screen).
            Log.w("BackgroundTask", "not in foreground: ${e.javaClass.simpleName}")
            BackgroundTaskChannel.started(false)
            stopSelf()
            return
        }
        if (wanted.isEmpty()) {
            finish()
        } else {
            BackgroundTaskChannel.service = this
            holdAwake()
            // Only now: a refused start leaves the last notice in place.
            for (task in wanted) cancelLast(this, task)
            for (task in wanted.drop(1)) post(task)
        }
        BackgroundTaskChannel.started(true)
    }

    private fun typesOf(tasks: List<BackgroundTask>) =
        tasks.fold(0) { types, task -> types or task.work.serviceType }

    // Again with another task: the system swaps the notice, the service stays in
    // the foreground.
    private fun enterForeground(task: BackgroundTask) {
        val built = running(this, task)
        types = typesOf(BackgroundTaskChannel.running() + task)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(task.noticeId, built, types)
        } else {
            startForeground(task.noticeId, built)
        }
        given = types
        shown = task
        task.postedAt = SystemClock.uptimeMillis()
    }

    /**
     * A new notice of [task]: posted at most once a second, the last one always.
     * False when the system does not give the type its work needs.
     */
    fun update(task: BackgroundTask): Boolean {
        matchTypes()
        if ((given and task.work.serviceType) == 0) return false
        holdAwake()
        if (task.postQueued) return true
        val wait = task.postedAt + POST_EVERY_MS - SystemClock.uptimeMillis()
        if (wait <= 0) {
            post(task)
        } else {
            task.postQueued = true
            main.postDelayed(task.postLater, wait)
        }
        return true
    }

    fun post(task: BackgroundTask) {
        if (!task.wanted) return
        task.postedAt = SystemClock.uptimeMillis()
        manager(this).notify(task.noticeId, running(this, task))
    }

    /**
     * Work of another type started or ended next to what runs. Its time limit
     * counts only while the service has that type.
     */
    private fun matchTypes() {
        val kept = shown ?: return
        if (types == typesOf(BackgroundTaskChannel.running())) return
        try {
            enterForeground(kept)
        } catch (e: RuntimeException) {
            // The service stays in the foreground with the types it had.
            Log.w("BackgroundTask", "types not changed: ${e.javaClass.simpleName}")
        }
    }

    /** [task] ended: the others go on, or the service stops with the last one. */
    fun drop(task: BackgroundTask) {
        unschedule(task)
        val next = BackgroundTaskChannel.running().firstOrNull() ?: return finish()
        if (task === shown) {
            try {
                enterForeground(next)
            } catch (e: RuntimeException) {
                Log.w("BackgroundTask", "lost the foreground: ${e.javaClass.simpleName}")
                BackgroundTaskChannel.endAll()
                return
            }
        } else {
            matchTypes()
        }
        manager(this).cancel(task.noticeId)
    }

    private fun unschedule(task: BackgroundTask) {
        main.removeCallbacks(task.postLater)
        task.postQueued = false
        // The system removes a foreground notice a moment later: one posted
        // again at once would go with it.
        task.postedAt = SystemClock.uptimeMillis()
    }

    /** Leaves the foreground, removes the ongoing notices and stops. */
    fun finish() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        release()
        stopSelf()
    }

    private fun release() {
        if (BackgroundTaskChannel.service === this) {
            BackgroundTaskChannel.service = null
            for (task in BackgroundTaskChannel.tasks.values) {
                unschedule(task)
                manager(this).cancel(task.noticeId)
            }
        }
        lock?.let { if (it.isHeld) it.release() }
    }

    private fun holdAwake() {
        val held = lock ?: (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "hilody:background_task")
            .apply { setReferenceCounted(false) }
            .also { lock = it }
        held.acquire(LOCK_MS)
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        BackgroundTaskChannel.endAll()
    }

    override fun onDestroy() {
        release()
        super.onDestroy()
    }

    // API 34 calls the first, API 35+ (dataSync time limit) the second.
    override fun onTimeout(startId: Int) = timedOut()

    override fun onTimeout(startId: Int, fgsType: Int) = timedOut()

    // Only transfers have a time limit; other work goes on without that type.
    private fun timedOut() {
        val ended = BackgroundTaskChannel.running().filter { it.work == BackgroundWork.TRANSFER }
        for (task in ended) task.wanted = false
        for (task in ended) if (BackgroundTaskChannel.service === this) drop(task)
        // Android ends an app whose timed-out service stays: stop when the type
        // could not be given up, and when this instance is not the current one.
        val timed = (given and BackgroundWork.TRANSFER.serviceType) != 0
        if (BackgroundTaskChannel.service !== this) {
            finish()
        } else if (timed) {
            BackgroundTaskChannel.endAll()
        }
        for (task in ended) BackgroundTaskChannel.emit(task.id, "timedOut")
    }

    companion object {
        // Apart from audio_service's channel; one per task.
        private const val CHANNEL_ID = "io.github.hilody.hilody.background_task."
        private const val ACTION_BUTTON = "io.github.hilody.hilody.BACKGROUND_TASK_ACTION."
        // With the task's id as the tag, so a later run of the app still finds it.
        private const val LAST_ID = 2000
        private const val LOCK_MS = 11 * 60 * 1000L
        private const val POST_EVERY_MS = 1000L

        private fun manager(context: Context) =
            context.getSystemService(NotificationManager::class.java)

        /** The plain notice left after the task: swiped away or gone on tap. */
        fun showLast(context: Context, task: BackgroundTask, notice: BackgroundNotice) {
            manager(context).notify(
                task.id,
                LAST_ID,
                builder(context, task.id, notice).setAutoCancel(true).build(),
            )
        }

        fun cancelLast(context: Context, task: BackgroundTask) =
            manager(context).cancel(task.id, LAST_ID)

        /** Ongoing notices of a process that died: the system only removes the foreground one. */
        fun cancelStale(context: Context) {
            for (posted in manager(context).activeNotifications) {
                if (posted.isOngoing && posted.notification.channelId.startsWith(CHANNEL_ID)) {
                    manager(context).cancel(posted.tag, posted.id)
                }
            }
        }

        private fun running(context: Context, task: BackgroundTask): Notification {
            val notice = task.notice
            val builder = builder(context, task.id, notice).setOngoing(true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
            notice.action?.let {
                val press = PendingIntent.getService(
                    context,
                    0,
                    Intent(context, BackgroundTaskService::class.java)
                        .setAction(ACTION_BUTTON + task.id),
                    PendingIntent.FLAG_IMMUTABLE,
                )
                builder.addAction(Notification.Action.Builder(null, it, press).build())
            }
            return builder.build()
        }

        private fun builder(
            context: Context,
            id: String,
            notice: BackgroundNotice,
        ): Notification.Builder {
            // Low: no sound, no heads-up. An empty name would throw.
            val channel = NotificationChannel(
                CHANNEL_ID + id,
                notice.channel.ifBlank { context.applicationInfo.loadLabel(context.packageManager) },
                NotificationManager.IMPORTANCE_LOW,
            )
            channel.setSound(null, null)
            channel.enableVibration(false)
            manager(context).createNotificationChannel(channel)
            val tap = PendingIntent.getActivity(
                context,
                0,
                BackgroundTaskChannel.openIntent(context, id),
                PendingIntent.FLAG_IMMUTABLE,
            )
            val builder = Notification.Builder(context, CHANNEL_ID + id)
                .setSmallIcon(R.drawable.ic_stat_hilody)
                .setContentTitle(notice.title)
                .setContentText(notice.text)
                .setContentIntent(tap)
                .setOnlyAlertOnce(true)
            if (notice.busy) {
                builder.setProgress(0, 0, true)
            } else if (notice.progress != null) {
                builder.setProgress(1000, (notice.progress.coerceIn(0.0, 1.0) * 1000).toInt(), false)
            }
            return builder
        }
    }
}
