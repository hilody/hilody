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
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        DocumentChannel.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        DocumentChannel.detach(this)
        super.onDestroy()
    }
}
