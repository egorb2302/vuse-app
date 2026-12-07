package dev.vuse.vuse

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class Links(private val activity: Activity, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> result.success(open(call.argument<String>("url")))
                else -> result.notImplemented()
            }
        }
    }

    private fun open(url: String?): Boolean {
        if (url.isNullOrBlank() || url.length > MAX_LENGTH) return false
        return try {
            val uri = Uri.parse(url.trim()).normalizeScheme()
            val scheme = uri.scheme?.lowercase()
            if ((scheme != "http" && scheme != "https") || uri.host.isNullOrEmpty()) return false
            val intent = Intent(Intent.ACTION_VIEW, uri)
                .addCategory(Intent.CATEGORY_BROWSABLE)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(intent)
            true
        } catch (error: Exception) {
            false
        }
    }

    private companion object {
        const val CHANNEL = "dev.vuse.vuse/links"
        const val MAX_LENGTH = 2048
    }
}
