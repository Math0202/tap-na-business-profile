package com.tapna.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Bundle
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

open class TapNaWidgetBase : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { id ->
            render(context, appWidgetManager, id, widgetData)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        render(context, appWidgetManager, appWidgetId, HomeWidgetPlugin.getData(context))
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_QR_TOGGLE) {
            val data = HomeWidgetPlugin.getData(context)
            val current = data.getString(KEY_QR_MODE, MODE_ONLINE) ?: MODE_ONLINE
            val next = if (current == MODE_OFFLINE) MODE_ONLINE else MODE_OFFLINE
            data.edit().putString(KEY_QR_MODE, next).apply()

            val manager = AppWidgetManager.getInstance(context)
            val ids = intent.getIntArrayExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS)
                ?: intArrayOf(intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID))
                    .filter { it != AppWidgetManager.INVALID_APPWIDGET_ID }
                    .toIntArray()

            if (ids.isNotEmpty()) {
                ids.forEach { render(context, manager, it, data) }
            } else {
                // Refresh all known Tap Na widgets when id is missing.
                refreshAll(context, manager, data)
            }
            return
        }
        super.onReceive(context, intent)
    }

    private fun refreshAll(
        context: Context,
        manager: AppWidgetManager,
        data: SharedPreferences,
    ) {
        listOf(
            TapNaQrWidget::class.java,
            TapNaCardWidget::class.java,
        ).forEach { clazz ->
            val ids = manager.getAppWidgetIds(android.content.ComponentName(context, clazz))
            ids.forEach { render(context, manager, it, data) }
        }
    }

    private fun render(
        context: Context,
        appWidgetManager: AppWidgetManager,
        widgetId: Int,
        widgetData: SharedPreferences,
    ) {
        val isQrOnly = this is TapNaQrWidget
        val layout = if (isQrOnly) R.layout.tap_na_widget_small else R.layout.tap_na_widget_landscape
        val views = RemoteViews(context.packageName, layout)
        val launchIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
        views.setOnClickPendingIntent(R.id.widget_root, launchIntent)

        val mode = widgetData.getString(KEY_QR_MODE, MODE_ONLINE) ?: MODE_ONLINE
        val qrKey = if (mode == MODE_OFFLINE) "widget_qr_offline" else "widget_qr_online"
        val qrPath =
            widgetData.getString(qrKey, null)
                ?: widgetData.getString("widget_qr", null)
        val qrMaxEdge = if (isQrOnly) 420 else 360
        bindImage(views, R.id.widget_qr, qrPath, qrMaxEdge)

        if (isQrOnly) {
            pushUpdate(appWidgetManager, widgetId, views)
            return
        }

        val name = widgetData.getString("widget_name", "Tap Na") ?: "Tap Na"
        val title = widgetData.getString("widget_title", "") ?: ""
        val company = widgetData.getString("widget_company", "") ?: ""
        views.setTextViewText(R.id.widget_name, name)
        setTextOrGone(views, R.id.widget_title_company, joinTitleCompany(title, company))

        bindImage(views, R.id.widget_avatar, widgetData.getString("widget_avatar", null), 120)
        bindImage(views, R.id.widget_logo, widgetData.getString("widget_logo", null), 120)

        views.setOnClickPendingIntent(
            R.id.widget_qr_prev,
            togglePendingIntent(context, widgetId, 1),
        )
        views.setOnClickPendingIntent(
            R.id.widget_qr_next,
            togglePendingIntent(context, widgetId, 2),
        )
        views.setOnClickPendingIntent(R.id.widget_scan, launchIntent)

        if (!pushUpdate(appWidgetManager, widgetId, views)) {
            val fallback = RemoteViews(context.packageName, layout)
            fallback.setOnClickPendingIntent(R.id.widget_root, launchIntent)
            bindImage(fallback, R.id.widget_qr, qrPath, 280)
            fallback.setTextViewText(R.id.widget_name, name)
            setTextOrGone(fallback, R.id.widget_title_company, joinTitleCompany(title, company))
            fallback.setViewVisibility(R.id.widget_avatar, View.GONE)
            fallback.setViewVisibility(R.id.widget_logo, View.GONE)
            pushUpdate(appWidgetManager, widgetId, fallback)
        }
    }

    private fun togglePendingIntent(context: Context, widgetId: Int, requestCode: Int): PendingIntent {
        val intent =
            Intent(context, javaClass).apply {
                action = ACTION_QR_TOGGLE
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, intArrayOf(widgetId))
            }
        return PendingIntent.getBroadcast(
            context,
            widgetId * 10 + requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun joinTitleCompany(title: String, company: String): String {
        val t = title.trim()
        val c = company.trim()
        return when {
            t.isNotEmpty() && c.isNotEmpty() -> "$t | $c"
            t.isNotEmpty() -> t
            else -> c
        }
    }

    private fun pushUpdate(
        appWidgetManager: AppWidgetManager,
        widgetId: Int,
        views: RemoteViews,
    ): Boolean {
        return try {
            appWidgetManager.updateAppWidget(widgetId, views)
            true
        } catch (e: IllegalArgumentException) {
            Log.w(TAG, "Widget update rejected for id=$widgetId: ${e.message}")
            false
        } catch (e: RuntimeException) {
            Log.w(TAG, "Widget update failed for id=$widgetId: ${e.message}")
            false
        }
    }

    private fun setTextOrGone(views: RemoteViews, viewId: Int, value: String) {
        if (value.isBlank()) {
            views.setViewVisibility(viewId, View.GONE)
        } else {
            views.setViewVisibility(viewId, View.VISIBLE)
            views.setTextViewText(viewId, value)
        }
    }

    private fun bindImage(views: RemoteViews, viewId: Int, path: String?, maxEdge: Int) {
        if (path.isNullOrBlank()) {
            views.setViewVisibility(viewId, View.GONE)
            return
        }
        val file = File(path)
        if (!file.exists()) {
            views.setViewVisibility(viewId, View.GONE)
            return
        }
        val bitmap = decodeScaledBitmap(file.absolutePath, maxEdge) ?: run {
            views.setViewVisibility(viewId, View.GONE)
            return
        }
        views.setViewVisibility(viewId, View.VISIBLE)
        views.setImageViewBitmap(viewId, bitmap)
    }

    private fun decodeScaledBitmap(path: String, maxEdge: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        while (bounds.outWidth / sample > maxEdge * 2 || bounds.outHeight / sample > maxEdge * 2) {
            sample *= 2
        }

        val decoded =
            BitmapFactory.decodeFile(
                path,
                BitmapFactory.Options().apply {
                    inSampleSize = sample
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                },
            ) ?: return null

        val edge = max(decoded.width, decoded.height)
        if (edge <= maxEdge) return decoded

        val scale = maxEdge.toFloat() / edge.toFloat()
        val width = (decoded.width * scale).roundToInt().coerceAtLeast(1)
        val height = (decoded.height * scale).roundToInt().coerceAtLeast(1)
        val scaled = Bitmap.createScaledBitmap(decoded, width, height, true)
        if (scaled !== decoded) {
            decoded.recycle()
        }
        return scaled
    }

    companion object {
        private const val TAG = "TapNaWidget"
        const val ACTION_QR_TOGGLE = "com.tapna.app.WIDGET_QR_TOGGLE"
        const val KEY_QR_MODE = "widget_qr_mode"
        const val MODE_ONLINE = "online"
        const val MODE_OFFLINE = "offline"
    }
}

class TapNaQrWidget : TapNaWidgetBase()

class TapNaCardWidget : TapNaWidgetBase()

class TapNaHomeWidget : TapNaWidgetBase()
