package dev.vuse.vuse

import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class ShareIntake {
    private var pending: Map<String, String>? = null
    private var channel: MethodChannel? = null

    fun attach(messenger: BinaryMessenger) {
        channel?.setMethodCallHandler(null)
        val created = MethodChannel(messenger, CHANNEL)
        created.setMethodCallHandler { call, result -> handle(call, result) }
        channel = created
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    fun accept(intent: Intent?) {
        val item = read(intent) ?: return
        pending = item
        push(item)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "take" -> {
                val item = pending
                pending = null
                result.success(item)
            }
            else -> result.notImplemented()
        }
    }

    private fun push(item: Map<String, String>) {
        val target = channel ?: return
        target.invokeMethod(
            "shared",
            item,
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (pending === item) pending = null
                }

                override fun error(code: String, message: String?, details: Any?) {}

                override fun notImplemented() {}
            },
        )
    }

    private fun read(intent: Intent?): Map<String, String>? {
        if (intent == null) return null
        val raw: CharSequence?
        var subject = ""
        when (intent.action) {
            Intent.ACTION_SEND -> {
                if (intent.type?.startsWith("text/plain") != true) return null
                raw = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
                subject = intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString() ?: ""
            }
            Intent.ACTION_PROCESS_TEXT -> {
                raw = intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
            }
            else -> return null
        }
        val text = bound(raw?.toString() ?: "", MAX_TEXT)
        if (text.isBlank()) return null
        return mapOf("text" to text, "subject" to bound(subject, MAX_SUBJECT))
    }

    private fun bound(value: String, limit: Int): String {
        if (value.length <= limit) return value
        var end = limit
        if (Character.isHighSurrogate(value[end - 1])) end--
        return value.substring(0, end)
    }

    private companion object {
        const val CHANNEL = "dev.vuse.vuse/share"
        const val MAX_TEXT = 200_000
        const val MAX_SUBJECT = 200
    }
}
