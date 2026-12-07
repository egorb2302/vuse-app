package dev.vuse.vuse

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean

class ReadAloud(context: Context, messenger: BinaryMessenger) {
    private class Speak(
        val chunks: List<String>,
        val language: String,
        val result: MethodChannel.Result,
        val lastUtterance: String,
    ) {
        val answered = AtomicBoolean(false)
    }

    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private var engine: TextToSpeech? = null
    private var ready = false
    private var current: Speak? = null
    private var destroyed = false
    private var counter = 0

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val chunks = (call.argument<List<*>>("chunks") ?: emptyList<Any>())
                        .filterIsInstance<String>()
                        .filter { it.isNotBlank() }
                    val language = call.argument<String>("language")
                    if (chunks.isEmpty() || language.isNullOrBlank()) {
                        result.error("invalid", null, null)
                    } else {
                        speak(chunks, language, result)
                    }
                }
                "stop" -> {
                    stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun stop() {
        val speak = current
        if (speak != null) finish(speak, "stopped")
        if (ready) runCatching { engine?.stop() }
    }

    fun destroy() {
        destroyed = true
        main.removeCallbacksAndMessages(null)
        current?.let { finish(it, "stopped") }
        runCatching { engine?.stop() }
        runCatching { engine?.shutdown() }
        engine = null
        ready = false
    }

    private fun speak(chunks: List<String>, language: String, result: MethodChannel.Result) {
        current?.let { finish(it, "stopped") }
        counter += 1
        val prefix = "vuse-$counter-"
        val speak = Speak(chunks, language, result, "$prefix${chunks.size - 1}")
        current = speak
        val existing = engine
        if (existing != null) {
            if (ready) begin(existing, speak, prefix)
            return
        }
        try {
            engine = TextToSpeech(appContext) { status ->
                main.post {
                    if (destroyed) return@post
                    if (status == TextToSpeech.SUCCESS) {
                        ready = true
                        engine?.setOnUtteranceProgressListener(listener())
                        val live = current
                        val tts = engine
                        if (live != null && tts != null) begin(tts, live, "vuse-$counter-")
                    } else {
                        runCatching { engine?.shutdown() }
                        engine = null
                        ready = false
                        current?.let { finish(it, "unavailable") }
                    }
                }
            }
        } catch (error: Exception) {
            engine = null
            finish(speak, "unavailable")
        }
    }

    private fun begin(tts: TextToSpeech, speak: Speak, prefix: String) {
        val support = try {
            tts.setLanguage(Locale.forLanguageTag(speak.language))
        } catch (error: Exception) {
            TextToSpeech.ERROR
        }
        if (support == TextToSpeech.LANG_MISSING_DATA || support == TextToSpeech.LANG_NOT_SUPPORTED) {
            finish(speak, "no_voice")
            return
        }
        if (support == TextToSpeech.ERROR) {
            finish(speak, "unavailable")
            return
        }
        speak.chunks.forEachIndexed { index, chunk ->
            val mode = if (index == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
            val queued = try {
                tts.speak(chunk, mode, null, "$prefix$index")
            } catch (error: Exception) {
                TextToSpeech.ERROR
            }
            if (queued != TextToSpeech.SUCCESS) {
                runCatching { tts.stop() }
                finish(speak, "unavailable")
                return
            }
        }
    }

    private fun listener() = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) {}

        override fun onDone(utteranceId: String?) {
            main.post {
                val speak = current
                if (!destroyed && speak != null && utteranceId == speak.lastUtterance) {
                    finish(speak, "done")
                }
            }
        }

        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String?) {
            failed(utteranceId)
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            failed(utteranceId)
        }
    }

    private fun failed(utteranceId: String?) {
        main.post {
            val speak = current
            if (destroyed || speak == null || utteranceId == null) return@post
            if (!utteranceId.startsWith(prefixOf(speak))) return@post
            runCatching { engine?.stop() }
            finish(speak, "unavailable")
        }
    }

    private fun prefixOf(speak: Speak): String = speak.lastUtterance.substringBeforeLast('-') + "-"

    private fun finish(speak: Speak, outcome: String) {
        if (!speak.answered.compareAndSet(false, true)) return
        if (current === speak) current = null
        speak.result.success(outcome)
    }

    private companion object {
        const val CHANNEL = "dev.vuse.vuse/read_aloud"
    }
}
