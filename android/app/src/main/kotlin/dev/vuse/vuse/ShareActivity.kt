package dev.vuse.vuse

import android.app.Activity
import android.content.Intent
import android.os.Bundle

class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) forward(intent)
        finish()
    }

    private fun forward(source: Intent?) {
        if (source == null) return
        val copy = Intent(this, MainActivity::class.java)
        try {
            copy.action = source.action
            copy.type = source.type
            for ((key, limit) in KEYS) {
                source.getCharSequenceExtra(key)?.let { copy.putExtra(key, bound(it.toString(), limit)) }
            }
            copy.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
            )
            startActivity(copy)
        } catch (_: RuntimeException) {
        }
    }

    private fun bound(value: String, limit: Int): String {
        if (value.length <= limit) return value
        var end = limit
        if (Character.isHighSurrogate(value[end - 1])) end--
        return value.substring(0, end)
    }

    private companion object {
        val KEYS = listOf(
            Intent.EXTRA_TEXT to 200_000,
            Intent.EXTRA_SUBJECT to 200,
            Intent.EXTRA_PROCESS_TEXT to 200_000,
        )
    }
}
