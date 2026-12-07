package dev.vuse.vuse

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class Reminders(private val activity: Activity, messenger: BinaryMessenger) {
    private var pending: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "permitted" -> result.success(ReminderEngine.permitted(activity))
                "request" -> request(result)
                "settings" -> {
                    openSettings()
                    result.success(null)
                }
                "schedule" -> schedule(call.argument<List<*>>("items"), call.argument<String>("channelName"), call.argument<String>("publicText"), result)
                else -> result.notImplemented()
            }
        }
    }

    fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        val result = pending ?: return true
        pending = null
        result.success(
            grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED &&
                ReminderEngine.permitted(activity),
        )
        return true
    }

    fun destroy() {
        pending?.error("unavailable", null, null)
        pending = null
    }

    private fun request(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", null, null)
            return
        }
        val needsPrompt = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        if (!needsPrompt) {
            result.success(ReminderEngine.permitted(activity))
            return
        }
        pending = result
        try {
            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION_REQUEST)
        } catch (error: Exception) {
            pending = null
            result.error("unavailable", null, null)
        }
    }

    private fun schedule(
        rawItems: List<*>?,
        channelName: String?,
        publicText: String?,
        result: MethodChannel.Result,
    ) {
        if (rawItems == null || channelName == null || publicText == null) {
            result.error("invalid", null, null)
            return
        }
        val items = rawItems.map { entry ->
            val map = entry as? Map<*, *>
            val at = (map?.get("at") as? Number)?.toLong()
            val title = map?.get("title") as? String
            val body = map?.get("body") as? String
            if (at == null || title == null || body == null) {
                result.error("invalid", null, null)
                return
            }
            ReminderEngine.Item(at, title, body)
        }
        try {
            ReminderEngine.replace(activity, items, channelName, publicText)
            result.success(null)
        } catch (error: Exception) {
            result.error("failed", null, null)
        }
    }

    private fun openSettings() {
        val notifications = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val details = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", activity.packageName, null),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            activity.startActivity(notifications)
        } catch (error: Exception) {
            runCatching { activity.startActivity(details) }
        }
    }

    private companion object {
        const val CHANNEL = "dev.vuse.vuse/reminders"
        const val PERMISSION_REQUEST = 4110
    }
}
