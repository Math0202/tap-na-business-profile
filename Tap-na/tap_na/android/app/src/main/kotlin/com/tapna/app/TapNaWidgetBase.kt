package com.tapna.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

open class TapNaWidgetBase : HomeWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_QR_PREV, ACTION_QR_NEXT -> {
                flipQrMode(context)
                refreshAll(context)
                return
            }
        }
        super.onReceive(context, intent)
    }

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

    private fun render(
        context: Context,
        appWidgetManager: AppWidgetManager,
        widgetId: Int,
        widgetData: SharedPreferences,
    ) {
        val options = appWidgetManager.getAppWidgetOptions(widgetId)
        val size = currentWidgetSizeDp(context, options)
        val minWidth = size.widthDp
        val minHeight = size.heightDp
        val qrOnly = minHeight < 70 || (minWidth < 110 && minHeight < 110)
        val landscape = !qrOnly && minWidth > minHeight
        val showPhoto = !qrOnly && (landscape || minHeight >= 110)

        val layout =
            when {
                qrOnly -> R.layout.tap_na_widget_small
                landscape -> R.layout.tap_na_widget_landscape
                showPhoto -> R.layout.tap_na_widget_tall
                else -> R.layout.tap_na_widget_details
            }

        val views = RemoteViews(context.packageName, layout)
        applyCardHeightInset(context, views, options)
        applyResponsiveLayout(context, views, layout, options)
        val pendingIntent = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
        views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
        views.setOnClickPendingIntent(R.id.widget_qr, pendingIntent)
        if (layout != R.layout.tap_na_widget_small) {
            views.setOnClickPendingIntent(R.id.widget_identity, pendingIntent)
        }

        val qrPath = selectedQrPath(widgetData)
        val qrMaxEdge = if (qrOnly) 420 else 360
        bindImage(views, R.id.widget_qr, qrPath, qrMaxEdge)

        if (layout == R.layout.tap_na_widget_small) {
            pushUpdate(appWidgetManager, widgetId, views)
            return
        }

        val name = widgetData.getString("widget_name", "Tap Na") ?: "Tap Na"
        val title = widgetData.getString("widget_title", "") ?: ""
        val company = widgetData.getString("widget_company", "") ?: ""
        views.setTextViewText(R.id.widget_name, name)
        setTextOrGone(views, R.id.widget_title, title)
        setTextOrGone(views, R.id.widget_company, company)

        if (showPhoto) {
            bindImage(views, R.id.widget_avatar, widgetData.getString("widget_avatar", null), 180)
        } else {
            views.setViewVisibility(R.id.widget_avatar, View.GONE)
        }

        bindActions(context, views, widgetId)

        if (!pushUpdate(appWidgetManager, widgetId, views) && showPhoto) {
            val fallback = RemoteViews(context.packageName, layout)
            applyCardHeightInset(context, fallback, options)
            applyResponsiveLayout(context, fallback, layout, options)
            fallback.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            bindImage(fallback, R.id.widget_qr, qrPath, 280)
            fallback.setTextViewText(R.id.widget_name, name)
            setTextOrGone(fallback, R.id.widget_title, title)
            setTextOrGone(fallback, R.id.widget_company, company)
            fallback.setViewVisibility(R.id.widget_avatar, View.GONE)
            bindActions(context, fallback, widgetId)
            pushUpdate(appWidgetManager, widgetId, fallback)
        }
    }

    private fun applyCardHeightInset(
        context: Context,
        views: RemoteViews,
        options: Bundle,
    ) {
        if (this !is TapNaCardWidget) return
        val heightDp = currentWidgetSizeDp(context, options).heightDp
        val heightPx = heightDp * context.resources.displayMetrics.density
        val marginPx = (heightPx * 0.10f).roundToInt().coerceAtLeast(1)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            views.setViewLayoutMargin(
                R.id.widget_card,
                RemoteViews.MARGIN_TOP,
                marginPx.toFloat(),
                TypedValue.COMPLEX_UNIT_PX,
            )
            views.setViewLayoutMargin(
                R.id.widget_card,
                RemoteViews.MARGIN_BOTTOM,
                marginPx.toFloat(),
                TypedValue.COMPLEX_UNIT_PX,
            )
        } else {
            views.setViewPadding(R.id.widget_root, 0, marginPx, 0, marginPx)
        }
    }

    private fun currentWidgetSizeDp(context: Context, options: Bundle): WidgetSize {
        val minWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 110)
        val maxWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, minWidth)
        val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)
        val maxHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, minHeight)
        val portrait =
            context.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
        return if (portrait) {
            WidgetSize(minWidth, maxHeight)
        } else {
            WidgetSize(maxWidth, minHeight)
        }
    }

    private fun applyResponsiveLayout(
        context: Context,
        views: RemoteViews,
        layout: Int,
        options: Bundle,
    ) {
        if (this !is TapNaCardWidget || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val size = currentWidgetSizeDp(context, options)
        val cardHeight = size.heightDp * 0.80f
        val cardWidth = size.widthDp.toFloat()
        when (layout) {
            R.layout.tap_na_widget_landscape -> scaleLandscape(context, views, cardWidth, cardHeight)
            R.layout.tap_na_widget_tall -> scaleStacked(views, cardHeight, photo = true)
            R.layout.tap_na_widget_details -> scaleStacked(views, cardHeight, photo = false)
            R.layout.tap_na_widget_small -> {
                val qr = (minOf(cardWidth, cardHeight) - 16f).coerceAtLeast(48f)
                setSquare(views, R.id.widget_qr, qr)
            }
        }
    }

    private fun scaleLandscape(
        context: Context,
        views: RemoteViews,
        cardWidth: Float,
        cardHeight: Float,
    ) {
        val pad = (cardHeight * 0.055f).coerceIn(6f, 12f)
        val innerHeight = (cardHeight - pad * 2f).coerceAtLeast(64f)
        val avatar = (innerHeight * 0.34f).coerceIn(36f, 68f)
        val icon = (innerHeight * 0.13f).coerceIn(18f, 28f)
        val nameSp = (innerHeight * 0.078f).coerceIn(11f, 15f)
        val subSp = (innerHeight * 0.064f).coerceIn(9f, 12f)
        val qr = (innerHeight - 4f).coerceIn(72f, cardWidth * 0.52f)
        setPaddingDp(context, views, R.id.widget_card, pad)
        setPaddingDp(context, views, R.id.widget_identity, pad)
        setSquare(views, R.id.widget_avatar, avatar)
        setSquare(views, R.id.widget_scan, icon)
        setSquare(views, R.id.widget_qr_prev, icon)
        setSquare(views, R.id.widget_qr_next, icon)
        setSquare(views, R.id.widget_qr, qr)
        views.setTextViewTextSize(R.id.widget_name, TypedValue.COMPLEX_UNIT_SP, nameSp)
        views.setTextViewTextSize(R.id.widget_title, TypedValue.COMPLEX_UNIT_SP, subSp)
        views.setTextViewTextSize(R.id.widget_company, TypedValue.COMPLEX_UNIT_SP, subSp)
    }

    private fun scaleStacked(views: RemoteViews, cardHeight: Float, photo: Boolean) {
        val icon = (cardHeight * 0.08f).coerceIn(18f, 28f)
        val nameSp = (cardHeight * 0.055f).coerceIn(12f, 16f)
        val subSp = (cardHeight * 0.042f).coerceIn(10f, 12f)
        setSquare(views, R.id.widget_scan, icon)
        setSquare(views, R.id.widget_qr_prev, icon)
        setSquare(views, R.id.widget_qr_next, icon)
        views.setTextViewTextSize(R.id.widget_name, TypedValue.COMPLEX_UNIT_SP, nameSp)
        views.setTextViewTextSize(R.id.widget_title, TypedValue.COMPLEX_UNIT_SP, subSp)
        views.setTextViewTextSize(R.id.widget_company, TypedValue.COMPLEX_UNIT_SP, subSp)
        if (photo) {
            views.setViewLayoutHeight(
                R.id.widget_avatar,
                (cardHeight * 0.28f).coerceIn(48f, 96f),
                TypedValue.COMPLEX_UNIT_DIP,
            )
        }
    }

    private fun setSquare(views: RemoteViews, viewId: Int, sizeDp: Float) {
        views.setViewLayoutWidth(viewId, sizeDp, TypedValue.COMPLEX_UNIT_DIP)
        views.setViewLayoutHeight(viewId, sizeDp, TypedValue.COMPLEX_UNIT_DIP)
    }

    private fun setPaddingDp(
        context: Context,
        views: RemoteViews,
        viewId: Int,
        paddingDp: Float,
    ) {
        val px = TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            paddingDp,
            context.resources.displayMetrics,
        ).roundToInt()
        views.setViewPadding(viewId, px, px, px, px)
    }

    private data class WidgetSize(val widthDp: Int, val heightDp: Int)

    private fun bindActions(context: Context, views: RemoteViews, widgetId: Int) {
        // Open in-app scanner (business card mode by default in Flutter).
        views.setOnClickPendingIntent(
            R.id.widget_scan,
            HomeWidgetLaunchIntent.getActivity(
                context,
                MainActivity::class.java,
                Uri.parse(URI_SCAN),
            ),
        )
        views.setOnClickPendingIntent(
            R.id.widget_qr_prev,
            togglePendingIntent(context, widgetId, ACTION_QR_PREV, REQUEST_QR_PREV),
        )
        views.setOnClickPendingIntent(
            R.id.widget_qr_next,
            togglePendingIntent(context, widgetId, ACTION_QR_NEXT, REQUEST_QR_NEXT),
        )
    }

    private fun togglePendingIntent(
        context: Context,
        widgetId: Int,
        action: String,
        requestCodeBase: Int,
    ): PendingIntent {
        val intent =
            Intent(context, javaClass).apply {
                this.action = action
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            }
        return PendingIntent.getBroadcast(
            context,
            requestCodeBase + widgetId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun flipQrMode(context: Context) {
        val prefs = HomeWidgetPlugin.getData(context)
        val current = prefs.getString(PREF_QR_MODE, MODE_ONLINE) ?: MODE_ONLINE
        val next = if (current == MODE_ONLINE) MODE_OFFLINE else MODE_ONLINE
        prefs.edit().putString(PREF_QR_MODE, next).apply()
    }

    private fun refreshAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val data = HomeWidgetPlugin.getData(context)
        listOf(
            TapNaQrWidget::class.java,
            TapNaCardWidget::class.java,
            TapNaHomeWidget::class.java,
        ).forEach { cls ->
            val ids = manager.getAppWidgetIds(ComponentName(context, cls))
            if (ids.isNotEmpty()) {
                ids.forEach { id -> render(context, manager, id, data) }
            }
        }
    }

    private fun selectedQrPath(widgetData: SharedPreferences): String? {
        val mode = widgetData.getString(PREF_QR_MODE, MODE_ONLINE) ?: MODE_ONLINE
        val preferred =
            if (mode == MODE_OFFLINE) {
                widgetData.getString("widget_qr_offline", null)
            } else {
                widgetData.getString("widget_qr_online", null)
            }
        if (!preferred.isNullOrBlank()) return preferred
        return widgetData.getString("widget_qr", null)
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
        const val ACTION_QR_PREV = "com.tapna.app.WIDGET_QR_PREV"
        const val ACTION_QR_NEXT = "com.tapna.app.WIDGET_QR_NEXT"
        private const val URI_SCAN = "tapna://scan"
        private const val PREF_QR_MODE = "widget_qr_mode"
        private const val MODE_ONLINE = "online"
        private const val MODE_OFFLINE = "offline"
        private const val REQUEST_QR_PREV = 4100
        private const val REQUEST_QR_NEXT = 4200
    }
}

class TapNaQrWidget : TapNaWidgetBase()

class TapNaCardWidget : TapNaWidgetBase()

class TapNaHomeWidget : TapNaWidgetBase()
