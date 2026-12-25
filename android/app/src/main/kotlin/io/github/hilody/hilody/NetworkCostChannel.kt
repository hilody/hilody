package io.github.hilody.hilody

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

/**
 * Tells Dart whether the active network is metered (event channel
 * `hilody/network_cost`; every message is `unmetered`, `metered`, `offline`
 * or `unknown`).
 *
 * The level is sent as soon as Dart listens and again on every change of the
 * default network. The callback is registered only while Dart listens and is
 * unregistered when it stops or the engine is destroyed. The engine outlives
 * its activity and `configureFlutterEngine` runs again for each new activity,
 * so an engine is registered once: a second handler would leave the first
 * callback without anyone to unregister it. Reading the network state needs the
 * ACCESS_NETWORK_STATE permission; without it, or on any other failure, the
 * answer is `unknown` (Dart treats that like metered).
 */
object NetworkCostChannel {
    private const val CHANNEL = "hilody/network_cost"

    // Main thread only. An entry leaves when its engine is destroyed.
    private val watchers = HashMap<FlutterEngine, Watcher>()

    fun register(engine: FlutterEngine, context: Context) {
        if (watchers.containsKey(engine)) return
        val watcher = Watcher(context.applicationContext)
        watchers[engine] = watcher
        EventChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setStreamHandler(watcher)
        engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() {}

            override fun onEngineWillDestroy() {
                watcher.onCancel(null)
                watchers.remove(engine)
            }
        })
    }

    private class Watcher(context: Context) : EventChannel.StreamHandler {
        private val manager =
            context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        private val main = Handler(Looper.getMainLooper())
        private var callback: ConnectivityManager.NetworkCallback? = null

        override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
            send(events, level())
            val cm = manager ?: return
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) = send(events, level())
                override fun onLost(network: Network) = send(events, "offline")
                override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) =
                    send(events, level())
            }
            try {
                cm.registerDefaultNetworkCallback(cb, main)
                callback = cb
            } catch (e: RuntimeException) {
                // SecurityException without ACCESS_NETWORK_STATE, or too many
                // callbacks: the first answer stands.
                send(events, "unknown")
            }
        }

        override fun onCancel(arguments: Any?) {
            val cb = callback ?: return
            callback = null
            try {
                manager?.unregisterNetworkCallback(cb)
            } catch (e: RuntimeException) {
                // Already unregistered.
            }
        }

        // Callbacks run on the main looper, where EventSink may be used.
        private fun send(events: EventChannel.EventSink, level: String) {
            events.success(level)
        }

        private fun level(): String {
            val cm = manager ?: return "unknown"
            return try {
                val active = cm.activeNetwork ?: return "offline"
                if (cm.getNetworkCapabilities(active) == null) return "offline"
                if (cm.isActiveNetworkMetered) "metered" else "unmetered"
            } catch (e: RuntimeException) {
                "unknown"
            }
        }
    }
}
