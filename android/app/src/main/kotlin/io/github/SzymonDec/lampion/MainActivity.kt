package io.github.SzymonDec.lampion

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Takes a file that the user taps or shares in another app, such as WhatsApp. */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var file: Uri? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Android repeats the old file when it starts the app again by itself.
        val fromHistory = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !fromHistory) file = fileIn(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        file = fileIn(intent) ?: return
        channel?.invokeMethod("arrived", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lampion/files")
        channel?.setMethodCallHandler { _, result -> take(result) }
    }

    /** Gives the file to the app, only once. Null if there is none. */
    private fun take(result: MethodChannel.Result) {
        val uri = file ?: return result.success(null)
        file = null
        // A map can be large, so the screen must not wait for it.
        thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                runOnUiThread { result.success(bytes) }
            } catch (e: Exception) {
                runOnUiThread { result.error("file", e.message, null) }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun fileIn(intent: Intent): Uri? = when (intent.action) {
        Intent.ACTION_VIEW -> intent.data
        Intent.ACTION_SEND -> intent.getParcelableExtra(Intent.EXTRA_STREAM)
        else -> null
    }?.takeIf { it.scheme == "content" }
}
