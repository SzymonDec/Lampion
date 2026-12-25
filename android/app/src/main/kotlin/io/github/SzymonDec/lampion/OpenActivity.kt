package io.github.SzymonDec.lampion

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import kotlin.concurrent.thread

/**
 * Takes a file that the user taps or shares in another app, such as WhatsApp,
 * and then opens Lampion as its icon does.
 *
 * MainActivity must not take the file itself: Android remembers how an app was
 * started, and would give it the same old file again days later.
 */
class OpenActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uri = fileIn(intent)
        if (savedInstanceState != null || uri == null) return finish()
        // A map can be large, so the phone must not freeze meanwhile.
        thread {
            val read = runCatching { contentResolver.openInputStream(uri)!!.use { it.readBytes() } }
            runOnUiThread {
                waiting = read
                startActivity(packageManager.getLaunchIntentForPackage(packageName))
                finish()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun fileIn(intent: Intent): Uri? = when (intent.action) {
        Intent.ACTION_VIEW -> intent.data
        Intent.ACTION_SEND -> intent.getParcelableExtra(Intent.EXTRA_STREAM)
        else -> null
    }?.takeIf { it.scheme == "content" }

    companion object {
        /** The contents of the file, or what went wrong, until the app takes it. */
        var waiting: Result<ByteArray>? = null
    }
}
