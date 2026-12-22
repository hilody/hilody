package io.github.hilody.hilody

import android.content.Context
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Exposes the Android 12+ wallpaper accent color to Dart over method channel
 * `hilody/system_accent` (`getSystemAccent`) and event channel
 * `hilody/system_accent/events`.
 *
 * Registered once per `FlutterEngine` using `applicationContext`, and cleaned
 * up when the engine is destroyed. Activity re-creation / resume triggers
 * [refresh] so wallpaper RRO overlay changes are pushed and deduplicated.
 */
object SystemAccentChannel {
    private const val CHANNEL = "hilody/system_accent"
    private const val EVENTS = "hilody/system_accent/events"
    private const val TAG = "SystemAccent"

    // Main thread only. An entry leaves when its engine is destroyed.
    private val watchers = HashMap<FlutterEngine, Watcher>()

    fun register(engine: FlutterEngine, context: Context) {
        if (watchers.containsKey(engine)) return
        val app = context.applicationContext
        val reader = SystemAccentReader(app)
        val watcher = Watcher(reader)
        watchers[engine] = watcher
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result -> handle(reader, watcher, call, result) }
        EventChannel(engine.dartExecutor.binaryMessenger, EVENTS).setStreamHandler(watcher)
        engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() {}

            override fun onEngineWillDestroy() {
                watcher.stop()
                watchers.remove(engine)
            }
        })
    }

    /** Re-reads the accent for every engine currently listened to (activity resume). */
    fun refresh() {
        for (watcher in watchers.values.toList()) watcher.refresh()
    }

    private fun handle(
        reader: SystemAccentReader,
        watcher: Watcher,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        try {
            when (call.method) {
                "getSystemAccent" -> {
                    val payload = reader.read()
                    watcher.send(payload)
                    result.success(payload)
                }
                else -> result.notImplemented()
            }
        } catch (e: RuntimeException) {
            Log.w(TAG, "${call.method} failed: ${e.javaClass.simpleName}")
            result.error("failed", e.javaClass.simpleName, null)
        }
    }

    private class Watcher(
        private val reader: SystemAccentReader,
    ) : EventChannel.StreamHandler {
        private var sink: EventChannel.EventSink? = null
        private var last: Map<String, Any?>? = null

        override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
            stop()
            sink = events
            publish()
        }

        override fun onCancel(arguments: Any?) = stop()

        fun refresh() {
            if (sink != null) publish()
        }

        fun stop() {
            sink = null
            last = null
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

        fun send(now: Map<String, Any?>) {
            val events = sink ?: return
            if (now == last) return
            last = now
            events.success(now)
        }
    }
}
