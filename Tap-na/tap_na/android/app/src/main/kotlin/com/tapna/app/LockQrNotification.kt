package com.tapna.app

import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import es.antonborri.home_widget.HomeWidgetPlugin
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

object LockQrNotification {
    const val CHANNEL_ID = "tapna_lock_qr"
    const val NOTIFICATION_ID = 7101
    private const val PREFS = "tapna_lock_qr"
    private const val KEY_ACTIVE = "active"
    private const val KEY_NAME = "name"
    private const val KEY_TITLE = "title"
    private const val KEY_COMPANY = "company"
    private const val PREF_QR_MODE = "widget_qr_mode"
    private const val MODE_OFFLINE = "offline"
    private var receiverRegistered = false

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_OFF,
                Intent.ACTION_SCREEN_ON,
                Intent.ACTION_USER_PRESENT -> syncVisibility(context)
            }
        }
    }

    fun startWatching(context: Context) {
        if (receiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        val app = context.applicationContext
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            app.registerReceiver(screenReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            app.registerReceiver(screenReceiver, filter)
        }
        receiverRegistered = true
        syncVisibility(app)
    }

    fun show(context: Context, name: String, title: String, company: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_ACTIVE, true)
            .putString(KEY_NAME, name)
            .putString(KEY_TITLE, title)
            .putString(KEY_COMPANY, company)
            .apply()
        startWatching(context)
        syncVisibility(context)
    }

    fun refreshIfActive(context: Context) {
        syncVisibility(context)
    }

    fun hide(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_ACTIVE, false)
            .apply()
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    fun syncVisibility(context: Context) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getBoolean(KEY_ACTIVE, false) && isPhoneLocked(context)) {
            post(context)
        } else {
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        }
    }

    private fun isPhoneLocked(context: Context): Boolean {
        val keyguard = context.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        return keyguard.isKeyguardLocked
    }

    private fun post(context: Context) {
        ensureChannel(context)
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val widgetData = HomeWidgetPlugin.getData(context)
        val name = prefs.getString(KEY_NAME, "")?.ifBlank {
            widgetData.getString("widget_name", "Tap Na") ?: "Tap Na"
        } ?: "Tap Na"
        val title = prefs.getString(KEY_TITLE, "") ?: ""
        val company = prefs.getString(KEY_COMPANY, "") ?: ""
        val qr = loadBitmap(selectedQrPath(widgetData), 360)
        val avatar = loadBitmap(widgetData.getString("widget_avatar", null), 180)
        val compact = bindViews(
            context,
            R.layout.notification_lock_qr_compact,
            name,
            title,
            company,
            qr,
            avatar,
            false,
        )
        val expanded = bindViews(
            context,
            R.layout.notification_lock_qr,
            name,
            title,
            company,
            qr,
            avatar,
            true,
        )

        val subtitle = listOf(title, company).filter { it.isNotBlank() }.joinToString(" · ")
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_notify)
            .setContentTitle(name)
            .setContentText(subtitle.ifBlank { "Tap Na QR" })
            .setCustomContentView(compact)
            .setCustomBigContentView(expanded)
            .setCustomHeadsUpContentView(expanded)
            .setContentIntent(openApp(context, null, 7100))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setAutoCancel(false)

        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, builder.build())
        } catch (_: SecurityException) {
            /* Notification permission not granted yet. */
        }
    }

    private fun bindViews(
        context: Context,
        layoutId: Int,
        name: String,
        title: String,
        company: String,
        qr: Bitmap?,
        avatar: Bitmap?,
        withActions: Boolean,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, layoutId)
        views.setTextViewText(R.id.lock_qr_name, name)
        setTextOrGone(views, R.id.lock_qr_title, title)
        setTextOrGone(views, R.id.lock_qr_company, company)
        bindBitmap(views, R.id.lock_qr_image, qr)
        bindBitmap(views, R.id.lock_qr_avatar, avatar)
        if (withActions) {
            views.setOnClickPendingIntent(R.id.lock_qr_leads, openApp(context, "tapna://leads", 7102))
            views.setOnClickPendingIntent(R.id.lock_qr_scan, openApp(context, "tapna://scan", 7103))
        }
        views.setOnClickPendingIntent(R.id.lock_qr_root, openApp(context, null, 7100))
        return views
    }

    private fun bindBitmap(views: RemoteViews, viewId: Int, bitmap: Bitmap?) {
        if (bitmap != null) {
            views.setImageViewBitmap(viewId, bitmap)
            views.setViewVisibility(viewId, View.VISIBLE)
        } else {
            views.setViewVisibility(viewId, View.GONE)
        }
    }

    private fun selectedQrPath(data: android.content.SharedPreferences): String? {
        val mode = data.getString(PREF_QR_MODE, "online") ?: "online"
        val preferred =
            if (mode == MODE_OFFLINE) {
                data.getString("widget_qr_offline", null)
            } else {
                data.getString("widget_qr_online", null)
            }
        if (!preferred.isNullOrBlank()) return preferred
        return data.getString("widget_qr", null)
    }

    private fun loadBitmap(path: String?, maxEdge: Int): Bitmap? {
        if (path.isNullOrBlank()) return null
        val file = File(path)
        if (!file.exists()) return null
        return decodeScaledBitmap(file.absolutePath, maxEdge)
    }

    private fun decodeScaledBitmap(path: String, maxEdge: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / sample > maxEdge * 2 || bounds.outHeight / sample > maxEdge * 2) {
            sample *= 2
        }
        val decoded = BitmapFactory.decodeFile(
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
        if (scaled !== decoded) decoded.recycle()
        return scaled
    }

    private fun openApp(context: Context, uri: String?, requestCode: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_NEW_TASK
            if (!uri.isNullOrBlank()) data = Uri.parse(uri)
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun setTextOrGone(views: RemoteViews, viewId: Int, value: String) {
        if (value.isBlank()) {
            views.setViewVisibility(viewId, View.GONE)
        } else {
            views.setViewVisibility(viewId, View.VISIBLE)
            views.setTextViewText(viewId, value)
        }
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val existing = manager.getNotificationChannel(CHANNEL_ID)
        if (existing != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Lock screen QR",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Shows your Tap Na QR when the phone is locked"
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }
}
