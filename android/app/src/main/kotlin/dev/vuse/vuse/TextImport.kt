package dev.vuse.vuse

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class TextImport(private val activity: Activity, messenger: BinaryMessenger) {
    private var pending: MethodChannel.Result? = null
    private var destroyed = false
    private var json = false
    private val executor = Executors.newCachedThreadPool()
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> if (pending != null) {
                    result.error("busy", null, null)
                } else {
                    json = call.argument<Boolean>("json") == true
                    start(result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun start(result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(
                Intent.EXTRA_MIME_TYPES,
                if (json) MIME_TYPES + "application/json" else MIME_TYPES,
            )
        pending = result
        try {
            activity.startActivityForResult(intent, REQUEST)
        } catch (error: Exception) {
            pending = null
            result.error("unreadable", null, null)
        }
    }

    fun onResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = pending ?: return true
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.error("cancelled", null, null)
            return true
        }
        val answered = AtomicBoolean(false)
        val watchdog = Runnable {
            if (!destroyed && answered.compareAndSet(false, true)) result.error("unreadable", null, null)
        }
        main.postDelayed(watchdog, READ_TIMEOUT_MS)
        executor.execute {
            val outcome = runCatching { load(uri) }
            main.post {
                if (destroyed || !answered.compareAndSet(false, true)) return@post
                main.removeCallbacks(watchdog)
                outcome.fold(
                    { value -> result.success(value) },
                    { error ->
                        result.error(
                            when (error) {
                                is TooLarge -> "too_large"
                                is NotText -> "not_text"
                                else -> "unreadable"
                            },
                            null,
                            null,
                        )
                    },
                )
            }
        }
        return true
    }

    fun destroy() {
        destroyed = true
        main.removeCallbacksAndMessages(null)
        pending?.error("unreadable", null, null)
        pending = null
        executor.shutdown()
    }

    private fun load(uri: Uri): Map<String, Any?> {
        val resolver = activity.contentResolver
        var name: String? = null
        runCatching {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (column >= 0) name = cursor.getString(column)
                }
            }
        }
        val fileName = name ?: uri.lastPathSegment ?: ""
        val type = runCatching { resolver.getType(uri) }.getOrNull()?.lowercase()
        val textType = type in TEXT_TYPES || (json && type == "application/json")
        val genericType = type == null || type == "application/octet-stream"
        val lower = fileName.lowercase()
        val textName = EXTENSIONS.any { lower.endsWith(it) } || (json && lower.endsWith(".json"))
        val jsonName = json && lower.endsWith(".json")
        if (!textType && !(genericType && textName) && !jsonName) throw NotText()
        val input = resolver.openInputStream(uri) ?: throw IOException()
        val bytes = input.use { stream ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                output.write(buffer, 0, count)
                if (output.size() > MAX_BYTES) throw TooLarge()
            }
            output.toByteArray()
        }
        return mapOf("name" to fileName, "bytes" to bytes, "type" to (type ?: ""))
    }

    private class TooLarge : IOException()

    private class NotText : IOException()

    private companion object {
        const val CHANNEL = "dev.vuse.vuse/textimport"
        const val REQUEST = 4109
        const val MAX_BYTES = 1024 * 1024
        const val READ_TIMEOUT_MS = 20_000L
        val EXTENSIONS = listOf(".txt", ".md", ".markdown", ".text")
        val TEXT_TYPES = setOf("text/plain", "text/markdown", "text/x-markdown")
        val MIME_TYPES = arrayOf("text/plain", "text/markdown", "text/x-markdown", "application/octet-stream")
    }
}
