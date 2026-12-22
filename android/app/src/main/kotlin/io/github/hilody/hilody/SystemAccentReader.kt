package io.github.hilody.hilody

import android.content.Context
import android.os.Build
import android.util.Log
import java.util.Locale

/**
 * Reads the system wallpaper accent color (`android.R.color.system_accent1_400`)
 * for Dart as `{"argb": Int?, "reason": String?}`.
 *
 * - API < 31: returns `needsAndroid12`.
 * - API 31..32 (Android 12 / 12L): checks the Apache-2.0
 *   `material-components-android` `DynamicColors` manufacturer/brand allowlist
 *   (accepting Samsung directly with no reflection) because OEM ROMs without
 *   Monet still return a default blue resource value.
 * - API 33+: always supported.
 * - Alpha 0 (Monet disabled) or resource lookup failure returns `unsupported`.
 */
class SystemAccentReader(private val context: Context) {
    fun read(): Map<String, Any?> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return mapOf("argb" to null, "reason" to REASON_NEEDS_ANDROID_12)
        }
        if (
            Build.VERSION.SDK_INT <= Build.VERSION_CODES.S_V2 &&
            !isSupportedOnApi31To32(Build.MANUFACTURER, Build.BRAND)
        ) {
            return mapOf("argb" to null, "reason" to REASON_UNSUPPORTED)
        }
        val color = try {
            context.resources.getColor(android.R.color.system_accent1_400, null)
        } catch (e: RuntimeException) {
            Log.w(TAG, "system_accent1_400 read failed: ${e.javaClass.simpleName}")
            return mapOf("argb" to null, "reason" to REASON_UNSUPPORTED)
        }
        if ((color ushr 24) == 0) {
            return mapOf("argb" to null, "reason" to REASON_UNSUPPORTED)
        }
        val opaque = color or 0xFF000000.toInt()
        return mapOf("argb" to opaque, "reason" to null)
    }

    companion object {
        private const val TAG = "SystemAccent"
        private const val REASON_NEEDS_ANDROID_12 = "needsAndroid12"
        private const val REASON_UNSUPPORTED = "unsupported"

        private val SUPPORTED_MANUFACTURERS_API_31_32 = setOf(
            "fcnt",
            "google",
            "hmd global",
            "infinix",
            "infinix mobility limited",
            "itel",
            "kyocera",
            "lenovo",
            "lge",
            "meizu",
            "motorola",
            "nothing",
            "oneplus",
            "oppo",
            "realme",
            "robolectric",
            "samsung",
            "sharp",
            "shift",
            "sony",
            "tcl",
            "tecno",
            "tecno mobile limited",
            "vivo",
            "wingtech",
            "xiaomi",
        )

        private val SUPPORTED_BRANDS_API_31_32 = setOf(
            "asus",
            "jio",
        )

        internal fun isSupportedOnApi31To32(manufacturer: String?, brand: String?): Boolean {
            val m = manufacturer?.lowercase(Locale.ROOT)
            if (m != null && m in SUPPORTED_MANUFACTURERS_API_31_32) return true
            val b = brand?.lowercase(Locale.ROOT)
            return b != null && b in SUPPORTED_BRANDS_API_31_32
        }
    }
}
