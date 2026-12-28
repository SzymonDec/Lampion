package io.github.SzymonDec.lampion

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    /** One copy after the other, next to the app, so the screen never waits. */
    private val copies = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lampion/files")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> take(result)
                "keepCopy" -> copy(call.argument("name")!!, call.argument("contents")!!, result)
                else -> result.notImplemented()
            }
        }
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

    private fun copy(name: String, contents: ByteArray, result: MethodChannel.Result) =
        copies.execute {
            val done = runCatching { keepCopy(applicationContext, name, contents) }
            runOnUiThread {
                done.fold({ result.success(null) }, { result.error("copy", it.message, null) })
            }
        }
}
