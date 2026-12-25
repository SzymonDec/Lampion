package io.github.SzymonDec.lampion

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lampion/files")
        channel?.setMethodCallHandler { _, result -> take(result) }
    }

    override fun onResume() {
        super.onResume()
        if (OpenActivity.waiting != null) channel?.invokeMethod("arrived", null)
    }

    /** Gives the file from [OpenActivity] to the app, only once. Null if there is none. */
    private fun take(result: MethodChannel.Result) {
        val file = OpenActivity.waiting ?: return result.success(null)
        OpenActivity.waiting = null
        file.fold({ result.success(it) }, { result.error("file", it.message, null) })
    }
}
