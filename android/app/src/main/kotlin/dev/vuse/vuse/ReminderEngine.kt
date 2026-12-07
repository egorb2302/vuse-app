package dev.vuse.vuse

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

object ReminderEngine {
    const val CHANNEL_ID = "reviews"
    private const val PREFS = "vuse_reminders"
    private const val KEY_ITEMS = "items"
    private const val KEY_CHANNEL_NAME = "channelName"
    private const val KEY_PUBLIC_TEXT = "publicText"
    private const val NOTIFICATION_ID = 4210
    private const val ALARM_REQUEST = 4211
    private const val DUE_SLACK_MS = 60_000L
    private const val DEFAULT_CHANNEL_NAME = "Reviews"

    class Item(val at: Long, val title: String, val body: String)

    private class State(val items: List<Item>, val channelName: String, val publicText: String)

    fun permitted(context: Context): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        if (!manager.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    fun replace(context: Context, items: List<Item>, channelName: String, publicText: String) {
        if (items.isEmpty()) {
            cancelAlarm(context)
            prefs(context).edit().clear().commit()
            return
        }
        save(context, State(items, channelName, publicText))
        ensureChannel(context, channelName)
        arm(context)
    }

    fun process(context: Context) {
        val state = load(context)
        if (state == null) {
            cancelAlarm(context)
            return
        }
        val limit = System.currentTimeMillis() + DUE_SLACK_MS
        val due = state.items.filter { it.at <= limit }
        if (due.isNotEmpty()) {
            val latest = due.maxByOrNull { it.at }
            if (latest != null && permitted(context)) {
                runCatching { notify(context, state, latest) }
            }
            val rest = state.items.filter { it.at > limit }
            if (rest.isEmpty()) {
                prefs(context).edit().clear().commit()
            } else {
                save(context, State(rest, state.channelName, state.publicText))
            }
        }
        arm(context)
    }

    private fun arm(context: Context) {
        cancelAlarm(context)
        val state = load(context) ?: return
        val now = System.currentTimeMillis()
        val next = state.items.filter { it.at > now }.minByOrNull { it.at } ?: return
        val manager = context.getSystemService(AlarmManager::class.java) ?: return
        try {
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.at, alarmIntent(context))
        } catch (error: SecurityException) {
        }
    }

    private fun cancelAlarm(context: Context) {
        context.getSystemService(AlarmManager::class.java)?.cancel(alarmIntent(context))
    }

    private fun alarmIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            ALARM_REQUEST,
            Intent(context, ReminderReceiver::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    private fun ensureChannel(context: Context, name: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_DEFAULT),
        )
    }

    @Suppress("DEPRECATION")
    private fun builder(context: Context): Notification.Builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            Notification.Builder(context)
        }

    private fun notify(context: Context, state: State, item: Item) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        ensureChannel(context, state.channelName)
        val public = builder(context)
            .setSmallIcon(R.drawable.ic_stat_vuse)
            .setContentTitle("vuse")
            .setContentText(state.publicText)
            .build()
        val builder = builder(context)
            .setSmallIcon(R.drawable.ic_stat_vuse)
            .setContentTitle(item.title)
            .setContentText(item.body)
            .setStyle(Notification.BigTextStyle().bigText(item.body))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { launch ->
            builder.setContentIntent(
                PendingIntent.getActivity(
                    context,
                    0,
                    launch,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
        }
        manager.notify(NOTIFICATION_ID, builder.build())
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun save(context: Context, state: State) {
        val array = JSONArray()
        for (item in state.items) {
            array.put(
                JSONObject()
                    .put("at", item.at)
                    .put("title", item.title)
                    .put("body", item.body),
            )
        }
        prefs(context).edit()
            .putString(KEY_ITEMS, array.toString())
            .putString(KEY_CHANNEL_NAME, state.channelName)
            .putString(KEY_PUBLIC_TEXT, state.publicText)
            .commit()
    }

    private fun load(context: Context): State? {
        val preferences = prefs(context)
        val raw = preferences.getString(KEY_ITEMS, null) ?: return null
        val items = try {
            val array = JSONArray(raw)
            (0 until array.length()).map { index ->
                val entry = array.getJSONObject(index)
                Item(entry.getLong("at"), entry.getString("title"), entry.getString("body"))
            }
        } catch (error: Exception) {
            return null
        }
        if (items.isEmpty()) return null
        return State(
            items,
            preferences.getString(KEY_CHANNEL_NAME, null) ?: DEFAULT_CHANNEL_NAME,
            preferences.getString(KEY_PUBLIC_TEXT, null) ?: "",
        )
    }
}
