package io.github.hilody.hilody

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRouter
import android.os.Build
import android.util.Log

/**
 * Reads and sets the media (music) stream of [AudioManager] and tells where
 * the sound goes. Every answer is the whole state as a map for
 * `SystemAudioState` in Dart; device names are never logged.
 */
class SystemAudioReader(private val context: Context) {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private val minIndex: Int
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            audio.getStreamMinVolume(STREAM)
        } else {
            0
        }

    fun read(): Map<String, Any?> = mapOf(
        "index" to audio.getStreamVolume(STREAM),
        "min" to minIndex,
        "max" to audio.getStreamMaxVolume(STREAM),
        "muted" to audio.isStreamMute(STREAM),
        "fixed" to audio.isVolumeFixed,
        "output" to output(),
    )

    /** Sets the step, clamped; unmutes when the result is above the minimum. */
    fun setVolume(index: Int): Map<String, Any?> {
        guarded("setVolume") {
            if (audio.isVolumeFixed) return@guarded
            val target = index.coerceIn(minIndex, maxOf(minIndex, audio.getStreamMaxVolume(STREAM)))
            audio.setStreamVolume(STREAM, target, 0)
            // Setting above the minimum unmutes by itself; a system that does not is helped.
            // Unmuting first would play the old level for a moment.
            if (target > minIndex && audio.isStreamMute(STREAM)) {
                audio.adjustStreamVolume(STREAM, AudioManager.ADJUST_UNMUTE, 0)
            }
        }
        return read()
    }

    /** Moves by [delta] steps; a muted stream is unmuted and moves from its level. */
    fun step(delta: Int): Map<String, Any?> {
        guarded("step") {
            if (audio.isVolumeFixed) return@guarded
            if (audio.isStreamMute(STREAM)) {
                audio.adjustStreamVolume(STREAM, AudioManager.ADJUST_UNMUTE, 0)
            }
            val current = audio.getStreamVolume(STREAM)
            val low = minIndex
            val high = maxOf(low, audio.getStreamMaxVolume(STREAM))
            val target = (current.toLong() + delta).coerceIn(low.toLong(), high.toLong()).toInt()
            if (target != current) audio.setStreamVolume(STREAM, target, 0)
        }
        return read()
    }

    fun setMuted(muted: Boolean): Map<String, Any?> {
        guarded("setMuted") {
            if (audio.isVolumeFixed) return@guarded
            audio.adjustStreamVolume(
                STREAM,
                if (muted) AudioManager.ADJUST_MUTE else AudioManager.ADJUST_UNMUTE,
                0,
            )
        }
        return read()
    }

    fun showPanel() {
        guarded("showPanel") {
            if (audio.isVolumeFixed) return@guarded
            audio.adjustStreamVolume(STREAM, AudioManager.ADJUST_SAME, AudioManager.FLAG_SHOW_UI)
        }
    }

    // The system may refuse a change (SecurityException under Do Not Disturb);
    // the state read back tells Dart what really happened.
    private fun guarded(what: String, block: () -> Unit) {
        try {
            block()
        } catch (e: RuntimeException) {
            Log.w(TAG, "$what failed: ${e.javaClass.simpleName}")
        }
    }

    private fun output(): Map<String, Any?> {
        val found = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) outputFromDevices() else outputFromRoute()
        } catch (e: RuntimeException) {
            Log.w(TAG, "output unreadable: ${e.javaClass.simpleName}")
            null
        }
        return found ?: mapOf("kind" to "speaker", "name" to null)
    }

    // Android 13+: where the media sound goes, first device that is not the phone's own speaker.
    private fun outputFromDevices(): Map<String, Any?>? {
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()
        val devices = audio.getAudioDevicesForAttributes(attributes)
        // Empty means the system could not tell, not "speaker": Android 15 does this
        // for Bluetooth when the app has no BLUETOOTH_CONNECT.
        if (devices.isEmpty()) return outputFromRoute(preferBluetooth = true)
        val device = devices.firstOrNull { kindOf(it.type) != "speaker" } ?: return null
        return describe(kindOf(device.type), device.productName)
    }

    // Android 12 and older, and when the device list is empty: the selected
    // live-audio route. A Bluetooth route has a name the system gives every app
    // without a permission; the default route is the phone, a headset or a cable.
    private fun outputFromRoute(preferBluetooth: Boolean = false): Map<String, Any?>? {
        val router = context.getSystemService(Context.MEDIA_ROUTER_SERVICE) as? MediaRouter
        val route = router?.getSelectedRoute(MediaRouter.ROUTE_TYPE_LIVE_AUDIO)
        if (route != null && route.deviceType == MediaRouter.RouteInfo.DEVICE_TYPE_BLUETOOTH) {
            return describe("bluetooth", route.name)
        }
        val devices = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        // An empty list on Android 13+ comes from hidden Bluetooth addresses, so
        // Bluetooth is the likely output there.
        val kinds = if (preferBluetooth) listOf("bluetooth", "wired", "usb", "hdmi") else listOf("wired", "usb", "hdmi")
        for (kind in kinds) {
            val device = devices.firstOrNull { kindOf(it.type) == kind } ?: continue
            return describe(kind, device.productName)
        }
        return null
    }

    private fun describe(kind: String, rawName: CharSequence?): Map<String, Any?> {
        val name = rawName?.toString()?.trim()
        val shown = if (name.isNullOrEmpty() || name == Build.MODEL) null else name
        return mapOf("kind" to kind, "name" to shown)
    }

    companion object {
        private const val TAG = "SystemAudio"
        private const val STREAM = AudioManager.STREAM_MUSIC

        /** The kind Dart knows for an [AudioDeviceInfo] type. */
        fun kindOf(type: Int): String = when (type) {
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER,
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER_SAFE,
            AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "speaker"
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_BLE_SPEAKER,
            AudioDeviceInfo.TYPE_BLE_BROADCAST,
            AudioDeviceInfo.TYPE_HEARING_AID,
            AudioDeviceInfo.TYPE_BLE_HEARING_AID -> "bluetooth"
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_LINE_ANALOG,
            AudioDeviceInfo.TYPE_LINE_DIGITAL,
            AudioDeviceInfo.TYPE_AUX_LINE -> "wired"
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_USB_ACCESSORY,
            AudioDeviceInfo.TYPE_USB_HEADSET -> "usb"
            AudioDeviceInfo.TYPE_HDMI,
            AudioDeviceInfo.TYPE_HDMI_ARC,
            AudioDeviceInfo.TYPE_HDMI_EARC -> "hdmi"
            else -> "other"
        }
    }
}
