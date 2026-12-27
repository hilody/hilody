package io.github.hilody.hilody

import android.content.Intent
import android.media.AudioManager
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : AudioServiceActivity() {
    // Set before super.onCreate, which calls configureFlutterEngine.
    private var restored = false

    override fun onCreate(savedInstanceState: Bundle?) {
        restored = savedInstanceState != null
        super.onCreate(savedInstanceState)
        // The hardware keys move the media level also while nothing plays.
        volumeControlStream = AudioManager.STREAM_MUSIC
    }

    override fun onResume() {
        super.onResume()
        // The system broadcasts for volume changes are not public API: read again.
        SystemAudioChannel.refresh()
        SystemAccentChannel.refresh()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MediaStoreChannel.register(flutterEngine, applicationContext)
        LinkChannel.register(flutterEngine, applicationContext)
        NetworkCostChannel.register(flutterEngine, applicationContext)
        SystemAudioChannel.register(flutterEngine, applicationContext)
        SystemAccentChannel.register(flutterEngine, applicationContext)
        WebDataChannel.register(flutterEngine)
        WebViewChannel.register(flutterEngine)
        DocumentChannel.attach(flutterEngine, this, restored)
        BackgroundTaskChannel.attach(flutterEngine, this)
        SecureScreenChannel.attach(flutterEngine, this)
        // A re-created activity carries the intent already handled.
        if (!restored) BackgroundTaskChannel.onIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        BackgroundTaskChannel.onIntent(intent)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        // Not passed on: permission_handler loses count over a code it does not know.
        if (!BackgroundTaskChannel.onRequestPermissionsResult(
                applicationContext,
                requestCode,
                permissions,
            )
        ) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    // Back on the first page. Finishing would destroy the engine, and the
    // running tasks with it.
    override fun popSystemNavigator(): Boolean =
        BackgroundTaskChannel.running().isNotEmpty() && moveTaskToBack(true)

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        DocumentChannel.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        DocumentChannel.detach(this)
        BackgroundTaskChannel.detach(this)
        super.onDestroy()
    }
}
