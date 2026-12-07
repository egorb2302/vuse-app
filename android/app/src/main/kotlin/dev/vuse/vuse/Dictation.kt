package dev.vuse.vuse

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class Dictation(private val activity: Activity, messenger: BinaryMessenger) : RecognitionListener {
    private val main = Handler(Looper.getMainLooper())
    private var recognizer: SpeechRecognizer? = null
    private var events: EventChannel.EventSink? = null
    private var language = "en-US"
    private var active = false
    private var listening = false
    private var awaitingPermission = false
    private var lastLevelAt = 0L
    private val restart = Runnable { if (active) listen() }
    private val watchdog = Runnable { if (!active) finish() }

    init {
        MethodChannel(messenger, METHODS).setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(SpeechRecognizer.isRecognitionAvailable(activity))
                "start" -> {
                    val tag = call.argument<String>("language")
                    if (tag.isNullOrBlank()) {
                        result.error("invalid", null, null)
                    } else {
                        start(tag)
                        result.success(null)
                    }
                }
                "stop" -> {
                    stop()
                    result.success(null)
                }
                "settings" -> {
                    openSettings()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, EVENTS).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                events = sink
            }

            override fun onCancel(arguments: Any?) {
                events = null
                cancel()
            }
        })
    }

    fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        val wanted = awaitingPermission
        awaitingPermission = false
        if (!wanted) return true
        when {
            grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED -> {
                active = true
                listen()
            }
            grantResults.isEmpty() -> emit("error", "code" to "permission")
            else -> {
                val blocked = !activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO)
                emit("error", "code" to if (blocked) "permission_blocked" else "permission")
            }
        }
        return true
    }

    fun stop() {
        main.removeCallbacks(restart)
        if (awaitingPermission) {
            awaitingPermission = false
            emit("stopped")
            return
        }
        if (!active) return
        active = false
        if (listening) {
            recognizer?.stopListening()
            main.postDelayed(watchdog, WATCHDOG_MS)
        } else {
            finish()
        }
    }

    fun destroy() {
        cancel()
        recognizer?.destroy()
        recognizer = null
    }

    private fun start(tag: String) {
        if (active || awaitingPermission) return
        if (listening) {
            emit("error", "code" to "busy")
            return
        }
        language = tag
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            awaitingPermission = true
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_REQUEST)
            return
        }
        active = true
        listen()
    }

    private fun cancel() {
        main.removeCallbacks(restart)
        main.removeCallbacks(watchdog)
        awaitingPermission = false
        active = false
        listening = false
        recognizer?.cancel()
    }

    private fun finish() {
        main.removeCallbacks(watchdog)
        listening = false
        recognizer?.cancel()
        emit("stopped")
    }

    private fun fail(code: String) {
        main.removeCallbacks(restart)
        main.removeCallbacks(watchdog)
        active = false
        listening = false
        recognizer?.destroy()
        recognizer = null
        emit("error", "code" to code)
    }

    private fun listen() {
        val current = recognizer ?: try {
            SpeechRecognizer.createSpeechRecognizer(activity).also {
                it.setRecognitionListener(this)
                recognizer = it
            }
        } catch (error: Exception) {
            fail("unavailable")
            return
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            .putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, activity.packageName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.putExtra(RecognizerIntent.EXTRA_ENABLE_FORMATTING, RecognizerIntent.FORMATTING_OPTIMIZE_QUALITY)
        }
        listening = true
        try {
            current.startListening(intent)
        } catch (error: Exception) {
            fail("failed")
        }
    }

    private fun openSettings() {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", activity.packageName, null),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            activity.startActivity(intent)
        } catch (error: Exception) {
            emit("error", "code" to "failed")
        }
    }

    private fun best(bundle: Bundle?): String? =
        bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            ?.firstOrNull()
            ?.takeIf { it.isNotBlank() }

    private fun emit(type: String, vararg values: Pair<String, Any?>) {
        events?.success(mapOf("type" to type, *values))
    }

    override fun onReadyForSpeech(params: Bundle?) {
        if (active) emit("listening")
    }

    override fun onBeginningOfSpeech() {}

    override fun onRmsChanged(rmsdB: Float) {
        if (!active || !listening) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastLevelAt < LEVEL_MS) return
        lastLevelAt = now
        emit("level", "rms" to rmsdB.toDouble())
    }

    override fun onBufferReceived(buffer: ByteArray?) {}

    override fun onEndOfSpeech() {}

    override fun onEvent(eventType: Int, params: Bundle?) {}

    override fun onPartialResults(partialResults: Bundle?) {
        best(partialResults)?.let { emit("partial", "text" to it) }
    }

    override fun onResults(results: Bundle?) {
        listening = false
        best(results)?.let { emit("final", "text" to it) }
        if (active) main.postDelayed(restart, RESTART_MS) else finish()
    }

    override fun onError(error: Int) {
        listening = false
        if (!active) {
            finish()
            return
        }
        when (error) {
            SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> {
                active = false
                finish()
            }
            SpeechRecognizer.ERROR_NETWORK,
            SpeechRecognizer.ERROR_NETWORK_TIMEOUT,
            SpeechRecognizer.ERROR_SERVER,
            ERROR_SERVER_DISCONNECTED -> fail("network")
            ERROR_LANGUAGE_UNAVAILABLE -> fail("language_pending")
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY, ERROR_TOO_MANY_REQUESTS -> fail("busy")
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> fail("permission_blocked")
            ERROR_LANGUAGE_NOT_SUPPORTED -> fail("language")
            else -> fail("failed")
        }
    }

    private companion object {
        const val METHODS = "dev.vuse.vuse/speech"
        const val EVENTS = "dev.vuse.vuse/speech/events"
        const val PERMISSION_REQUEST = 4108
        const val RESTART_MS = 250L
        const val WATCHDOG_MS = 1500L
        const val LEVEL_MS = 100L
        const val ERROR_TOO_MANY_REQUESTS = 10
        const val ERROR_SERVER_DISCONNECTED = 11
        const val ERROR_LANGUAGE_NOT_SUPPORTED = 12
        const val ERROR_LANGUAGE_UNAVAILABLE = 13
    }
}
