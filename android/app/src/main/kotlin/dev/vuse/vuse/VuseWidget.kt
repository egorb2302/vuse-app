package dev.vuse.vuse

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class VuseWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        render(context, manager, appWidgetIds)
    }

    companion object {
        private const val PREFS = "vuse_widget"
        private const val KEY_TITLE = "title"
        private const val KEY_LINE = "line"

        fun store(context: Context, title: String, line: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(KEY_TITLE, title)
                .putString(KEY_LINE, line)
                .commit()
        }

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, VuseWidget::class.java))
            if (ids.isNotEmpty()) render(context, manager, ids)
        }

        private fun render(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val title = preferences.getString(KEY_TITLE, null)?.takeIf { it.isNotBlank() }
            val line = preferences.getString(KEY_LINE, null)?.takeIf { it.isNotBlank() }
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            for (id in ids) {
                val views = RemoteViews(context.packageName, R.layout.vuse_widget)
                if (title != null && line != null) {
                    views.setTextViewText(R.id.widget_title, title)
                    views.setTextViewText(R.id.widget_line, line)
                } else {
                    views.setTextViewText(R.id.widget_title, "vuse")
                    views.setTextViewText(R.id.widget_line, context.getString(R.string.widget_empty))
                }
                if (launch != null) {
                    views.setOnClickPendingIntent(
                        R.id.widget_root,
                        PendingIntent.getActivity(
                            context,
                            0,
                            launch,
                            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                        ),
                    )
                }
                manager.updateAppWidget(id, views)
            }
        }
    }
}

class HomeWidgetChannel(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val title = call.argument<String>("title")
                    val line = call.argument<String>("line")
                    if (title == null || line == null) {
                        result.error("invalid", null, null)
                    } else {
                        try {
                            VuseWidget.store(context, title, line)
                            VuseWidget.refresh(context)
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("failed", null, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private companion object {
        const val CHANNEL = "dev.vuse.vuse/widget"
    }
}
