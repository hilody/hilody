package io.github.hilody.hilody

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log

/**
 * The foreground service (type dataSync) behind [BackgroundTaskChannel], which
 * holds what it shows. It holds a wake lock of [LOCK_MS], renewed by every
 * update, and never outlives the Flutter engine or the app's task.
 */
class BackgroundTaskService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var lock: PowerManager.WakeLock? = null
    private var postedAt = 0L
    private var postQueued = false
    private val postLater = Runnable {
        postQueued = false
        post()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when {
            intent == null -> stopSelf()
            intent.action == ACTION_BUTTON -> {
                BackgroundTaskChannel.emit("action")
                // With the id: a start that came meanwhile keeps the service.
                if (BackgroundTaskChannel.service !== this) stopSelf(startId)
            }
            else -> start()
        }
        return START_NOT_STICKY
    }

    // A started foreground service must call startForeground, also when the
    // task was ended meanwhile.
    private fun start() {
        val wanted = BackgroundTaskChannel.wanted
        val notice = wanted ?: BackgroundTaskChannel.latest
            ?: BackgroundNotice("", "", null, null, false, null)
        try {
            val built = running(this, notice)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(ID, built, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(ID, built)
            }
        } catch (e: RuntimeException) {
            // SecurityException, or ForegroundServiceStartNotAllowedException
            // (the daily time is used up, or the app left the screen).
            Log.w("BackgroundTask", "not in foreground: ${e.javaClass.simpleName}")
            BackgroundTaskChannel.started(false)
            stopSelf()
            return
        }
        postedAt = SystemClock.uptimeMillis()
        if (wanted == null) {
            finish()
        } else {
            BackgroundTaskChannel.service = this
            holdAwake()
        }
        BackgroundTaskChannel.started(true)
    }

    /** A new notice: posted at most once a second, the last one always. */
    fun update() {
        holdAwake()
        if (postQueued) return
        val wait = postedAt + POST_EVERY_MS - SystemClock.uptimeMillis()
        if (wait <= 0) {
            post()
        } else {
            postQueued = true
            main.postDelayed(postLater, wait)
        }
    }

    private fun post() {
        val notice = BackgroundTaskChannel.wanted ?: return
        postedAt = SystemClock.uptimeMillis()
        manager(this).notify(ID, running(this, notice))
    }

    /** Leaves the foreground, removes the ongoing notice and stops. */
    fun finish() {
        release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun release() {
        if (BackgroundTaskChannel.service === this) BackgroundTaskChannel.service = null
        main.removeCallbacks(postLater)
        postQueued = false
        lock?.let { if (it.isHeld) it.release() }
    }

    private fun holdAwake() {
        val held = lock ?: (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "hilody:background_task")
            .apply { setReferenceCounted(false) }
            .also { lock = it }
        held.acquire(LOCK_MS)
    }

    override fun onTaskRemoved(rootIntent: Intent?) = BackgroundTaskChannel.stop()

    override fun onDestroy() {
        release()
        super.onDestroy()
    }

    // API 34 calls the first, API 35+ (dataSync time limit) the second.
    override fun onTimeout(startId: Int) = timedOut()

    override fun onTimeout(startId: Int, fgsType: Int) = timedOut()

    private fun timedOut() {
        BackgroundTaskChannel.stop()
        // Also when this instance is not the current one: Android ends an app
        // whose timed-out service stays.
        finish()
        BackgroundTaskChannel.emit("timedOut")
    }

    companion object {
        // Apart from audio_service's notification (1124) and its channel.
        private const val ID = 2001
        private const val LAST_ID = 2002
        private const val CHANNEL_ID = "io.github.hilody.hilody.background_task"
        private const val ACTION_BUTTON = "io.github.hilody.hilody.BACKGROUND_TASK_ACTION"
        private const val LOCK_MS = 11 * 60 * 1000L
        private const val POST_EVERY_MS = 1000L

        private fun manager(context: Context) =
            context.getSystemService(NotificationManager::class.java)

        /** The plain notice left after the task: swiped away or gone on tap. */
        fun showLast(context: Context, notice: BackgroundNotice) {
            manager(context).notify(LAST_ID, builder(context, notice).setAutoCancel(true).build())
        }

        fun cancelLast(context: Context) = manager(context).cancel(LAST_ID)

        private fun running(context: Context, notice: BackgroundNotice): Notification {
            val builder = builder(context, notice).setOngoing(true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
            notice.action?.let {
                val press = PendingIntent.getService(
                    context,
                    0,
                    Intent(context, BackgroundTaskService::class.java).setAction(ACTION_BUTTON),
                    PendingIntent.FLAG_IMMUTABLE,
                )
                builder.addAction(Notification.Action.Builder(null, it, press).build())
            }
            return builder.build()
        }

        private fun builder(context: Context, notice: BackgroundNotice): Notification.Builder {
            // Low: no sound, no heads-up. An empty name would throw.
            val channel = NotificationChannel(
                CHANNEL_ID,
                notice.channel.ifBlank { context.applicationInfo.loadLabel(context.packageManager) },
                NotificationManager.IMPORTANCE_LOW,
            )
            channel.setSound(null, null)
            channel.enableVibration(false)
            manager(context).createNotificationChannel(channel)
            val tap = PendingIntent.getActivity(
                context,
                0,
                BackgroundTaskChannel.openIntent(context),
                PendingIntent.FLAG_IMMUTABLE,
            )
            val builder = Notification.Builder(context, CHANNEL_ID)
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
