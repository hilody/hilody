package io.github.hilody.hilody

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRouter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The phone's media volume and output for Dart: method channel
 * `kanaru/system_audio` (set, step, mute, panel, output switcher; each volume
 * call answers with the state read back) and event channel
 * `kanaru/system_audio/events` (the state as a map, as soon as Dart listens
 * and on every change).
 *
 * Everything runs on the application context and on the main thread. The
 * system is watched only while Dart listens. The engine outlives its activity
 * and `configureFlutterEngine` runs again for each new activity, so an engine
 * is registered once, and its watcher stops when the engine is destroyed.
 */
object SystemAudioChannel {
    private const val CHANNEL = "kanaru/system_audio"
    private const val EVENTS = "kanaru/system_audio/events"

    // Main thread only. An entry leaves when its engine is destroyed.
    private val watchers = HashMap<FlutterEngine, Watcher>()

    fun register(engine: FlutterEngine, context: Context) {
        if (watchers.containsKey(engine)) return
        val app = context.applicationContext
        val reader = SystemAudioReader(app)
        val watcher = Watcher(app, reader)
        watchers[engine] = watcher
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result -> handle(app, reader, watcher, call, result) }
        EventChannel(engine.dartExecutor.binaryMessenger, EVENTS).setStreamHandler(watcher)
        engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() {}

            override fun onEngineWillDestroy() {
                watcher.stop()
                watchers.remove(engine)
            }
        })
    }

    /** Reads the state again for every engine that is listened to (activity resume). */
    fun refresh() {
        for (watcher in watchers.values.toList()) watcher.refresh()
    }

    private fun handle(
        context: Context,
        reader: SystemAudioReader,
        watcher: Watcher,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        try {
            when (call.method) {
                "setVolume" -> {
                    val index = call.argument<Number>("index")?.toInt() ?: return badArguments(result)
                    result.success(reader.setVolume(index).also { watcher.send(it) })
                }
                "step" -> {
                    val delta = call.argument<Number>("delta")?.toInt() ?: return badArguments(result)
                    result.success(reader.step(delta).also { watcher.send(it) })
                }
                "setMuted" -> {
                    val muted = call.argument<Boolean>("muted") ?: return badArguments(result)
                    result.success(reader.setMuted(muted).also { watcher.send(it) })
                }
                "showVolumePanel" -> {
                    reader.showPanel()
                    result.success(null)
                }
                "openOutputSwitcher" -> result.success(OutputSwitcher.open(context))
                else -> result.notImplemented()
            }
        } catch (e: RuntimeException) {
            Log.w("SystemAudio", "${call.method} failed: ${e.javaClass.simpleName}")
            result.error("failed", e.javaClass.simpleName, null)
        }
    }

    private fun badArguments(result: MethodChannel.Result) =
        result.error("bad_arguments", "missing or wrong argument", null)

    /**
     * Sends the state to Dart while it listens. Sources: the volume,
     * mute and device broadcasts of the music stream; the audio device
     * callback; the media router (switching between two outputs that stay
     * connected adds or removes no device). Each event reads the whole state,
     * and a state equal to the last one sent is dropped.
     */
    private class Watcher(
        private val context: Context,
        private val reader: SystemAudioReader,
    ) : EventChannel.StreamHandler {
        private val main = Handler(Looper.getMainLooper())
        private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        private var sink: EventChannel.EventSink? = null
        private var last: Map<String, Any?>? = null
        private var receiver: BroadcastReceiver? = null
        private var deviceCallback: AudioDeviceCallback? = null
        private var routeCallback: MediaRouter.Callback? = null
        private var router: MediaRouter? = null

        // Routing settles a moment after its callback: read once more later.
        private val settle = Runnable { publish() }

        override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
            stop()
            sink = events
            publish()
            registerReceiver()
            registerDeviceCallback()
            registerRouteCallback()
        }

        override fun onCancel(arguments: Any?) = stop()

        fun refresh() {
            if (sink != null) publish()
        }

        fun stop() {
            sink = null
            last = null
            main.removeCallbacks(settle)
            receiver?.let { attempt("unregister receiver") { context.unregisterReceiver(it) } }
            receiver = null
            deviceCallback?.let { attempt("unregister devices") { audio.unregisterAudioDeviceCallback(it) } }
            deviceCallback = null
            routeCallback?.let { cb -> attempt("remove route callback") { router?.removeCallback(cb) } }
            routeCallback = null
            router = null
        }

        private fun publish() {
            if (sink == null) return
            val now = try {
                reader.read()
            } catch (e: RuntimeException) {
                Log.w(TAG, "read failed: ${e.javaClass.simpleName}")
                return
            }
            send(now)
        }

        /** Sends a state already read (a command's own): nothing when nobody listens or it equals the last. */
        fun send(now: Map<String, Any?>) {
            val events = sink ?: return
            if (now == last) return
            last = now
            events.success(now)
        }

        // After a device or route event: now, and once more when it has settled.
        private fun routingChanged() {
            publish()
            main.removeCallbacks(settle)
            main.postDelayed(settle, SETTLE_MS)
        }

        private fun registerReceiver() {
            val filter = IntentFilter().apply {
                addAction(VOLUME_CHANGED)
                addAction(MUTE_CHANGED)
                addAction(DEVICES_CHANGED)
            }
            val r = object : BroadcastReceiver() {
                override fun onReceive(c: Context, intent: Intent) {
                    if (intent.getIntExtra(EXTRA_STREAM_TYPE, -1) != AudioManager.STREAM_MUSIC) return
                    if (intent.action == DEVICES_CHANGED) routingChanged() else publish()
                }
            }
            attempt("register receiver") {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    context.registerReceiver(r, filter, Context.RECEIVER_NOT_EXPORTED)
                } else {
                    context.registerReceiver(r, filter)
                }
                receiver = r
            }
        }

        private fun registerDeviceCallback() {
            val cb = object : AudioDeviceCallback() {
                override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) = routingChanged()
                override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) = routingChanged()
            }
            attempt("register devices") {
                audio.registerAudioDeviceCallback(cb, main)
                deviceCallback = cb
            }
        }

        // android.media.MediaRouter registers one VOLUME_CHANGED receiver of its own
        // for the life of the process on first use; it is not ours and stays after cancel.
        private fun registerRouteCallback() {
            val cb = object : MediaRouter.SimpleCallback() {
                override fun onRouteSelected(r: MediaRouter, type: Int, info: MediaRouter.RouteInfo) = routingChanged()
                override fun onRouteUnselected(r: MediaRouter, type: Int, info: MediaRouter.RouteInfo) = routingChanged()
                override fun onRouteAdded(r: MediaRouter, info: MediaRouter.RouteInfo) = routingChanged()
                override fun onRouteRemoved(r: MediaRouter, info: MediaRouter.RouteInfo) = routingChanged()
                override fun onRouteChanged(r: MediaRouter, info: MediaRouter.RouteInfo) = routingChanged()
            }
            attempt("register route callback") {
                val mr = context.getSystemService(Context.MEDIA_ROUTER_SERVICE) as MediaRouter
                mr.addCallback(MediaRouter.ROUTE_TYPE_LIVE_AUDIO, cb)
                router = mr
                routeCallback = cb
            }
        }

        // One source failing must not break the others.
        private fun attempt(what: String, block: () -> Unit) {
            try {
                block()
            } catch (e: RuntimeException) {
                Log.w(TAG, "$what failed: ${e.javaClass.simpleName}")
            }
        }
    }

    private const val TAG = "SystemAudio"
    private const val SETTLE_MS = 500L
    private const val VOLUME_CHANGED = "android.media.VOLUME_CHANGED_ACTION"
    private const val MUTE_CHANGED = "android.media.STREAM_MUTE_CHANGED_ACTION"
    private const val DEVICES_CHANGED = "android.media.STREAM_DEVICES_CHANGED_ACTION"
    private const val EXTRA_STREAM_TYPE = "android.media.EXTRA_VOLUME_STREAM_TYPE"
}
