package io.github.hilody.hilody

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.media.MediaRouter2
import android.os.Build
import android.provider.Settings
import android.util.Log

/**
 * Opens the system's output list. The order of tries comes from the version
 * and from what a system app answers; a try that fails falls to the next.
 */
object OutputSwitcher {
    private const val TAG = "OutputSwitcher"
    private const val SYSTEM_UI = "com.android.systemui"
    private const val SYSTEM_UI_ACTION = "com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG"
    private const val PANEL_ACTION = "com.android.settings.panel.action.MEDIA_OUTPUT"
    private const val PANEL_PACKAGE_EXTRA = "com.android.settings.panel.extra.PACKAGE_NAME"

    enum class Step {
        /** Android 14+: asks the system itself; false when the app is not in the foreground. */
        MEDIA_ROUTER_DIALOG,

        /** Android 12 and 13: broadcast to SystemUI, which shows the dialog. */
        SYSTEM_UI_BROADCAST,

        /** Android 11: a Settings panel. */
        SETTINGS_PANEL,

        /** Last resort on every version: the Bluetooth settings page. */
        BLUETOOTH_SETTINGS,
    }

    /**
     * The tries for [sdk], in order. [systemUiResolves] and [settingsPanelResolves]
     * say whether a system app answers that action. The Settings panel is not
     * tried on Android 12 and later: it can resolve and still crash Settings in
     * front of the user.
     */
    fun stepsFor(sdk: Int, systemUiResolves: Boolean, settingsPanelResolves: Boolean): List<Step> =
        buildList {
            if (sdk >= 34) add(Step.MEDIA_ROUTER_DIALOG)
            if (sdk in 31..33 && systemUiResolves) add(Step.SYSTEM_UI_BROADCAST)
            if (sdk == 30 && settingsPanelResolves) add(Step.SETTINGS_PANEL)
            add(Step.BLUETOOTH_SETTINGS)
        }

    /** True when one of the tries opened something. */
    fun open(context: Context): Boolean {
        val panelPackage = if (Build.VERSION.SDK_INT == 30) systemPanelPackage(context) else null
        val steps = stepsFor(
            Build.VERSION.SDK_INT,
            systemUiResolves = Build.VERSION.SDK_INT in 31..33 && resolvesBroadcast(context),
            settingsPanelResolves = panelPackage != null,
        )
        for (step in steps) {
            val opened = try {
                run(context, step, panelPackage)
            } catch (e: RuntimeException) {
                // ActivityNotFoundException, SecurityException and the like.
                Log.w(TAG, "$step failed: ${e.javaClass.simpleName}")
                false
            }
            if (opened) return true
        }
        return false
    }

    private fun run(context: Context, step: Step, panelPackage: String?): Boolean = when (step) {
        Step.MEDIA_ROUTER_DIALOG ->
            Build.VERSION.SDK_INT >= 34 && showRouterDialog(context)
        Step.SYSTEM_UI_BROADCAST -> {
            // A broadcast gives no answer: sent counts as opened.
            context.sendBroadcast(systemUiIntent(context))
            true
        }
        Step.SETTINGS_PANEL -> panelPackage != null &&
            startActivity(context, panelIntent(context).setPackage(panelPackage))
        Step.BLUETOOTH_SETTINGS -> startActivity(context, Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
    }

    // Kept apart so older versions never load MediaRouter2 here.
    private fun showRouterDialog(context: Context): Boolean =
        MediaRouter2.getInstance(context).showSystemOutputSwitcher()

    private fun startActivity(context: Context, intent: Intent): Boolean = try {
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: ActivityNotFoundException) {
        false
    }

    private fun systemUiIntent(context: Context) = Intent(SYSTEM_UI_ACTION)
        .setPackage(SYSTEM_UI)
        .putExtra("package_name", context.packageName)

    private fun panelIntent(context: Context) = Intent(PANEL_ACTION)
        .putExtra(PANEL_PACKAGE_EXTRA, context.packageName)

    private fun resolvesBroadcast(context: Context): Boolean = try {
        context.packageManager.queryReceivers(systemUiIntent(context)).any { isSystem(it) }
    } catch (e: RuntimeException) {
        false
    }

    // The package of the system app that answers the panel action, so only it is started.
    private fun systemPanelPackage(context: Context): String? = try {
        context.packageManager.queryActivities(panelIntent(context))
            .firstOrNull { isSystem(it) }?.activityInfo?.packageName
    } catch (e: RuntimeException) {
        null
    }

    private fun isSystem(info: ResolveInfo): Boolean {
        val app = (info.activityInfo ?: return false).applicationInfo ?: return false
        return app.flags and ApplicationInfo.FLAG_SYSTEM != 0
    }

    @Suppress("DEPRECATION")
    private fun PackageManager.queryReceivers(intent: Intent): List<ResolveInfo> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            queryBroadcastReceivers(intent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            queryBroadcastReceivers(intent, 0)
        }

    @Suppress("DEPRECATION")
    private fun PackageManager.queryActivities(intent: Intent): List<ResolveInfo> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            queryIntentActivities(intent, 0)
        }
}
