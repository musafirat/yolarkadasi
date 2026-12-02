package com.musafirat.yolarkadasi.nav

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import com.musafirat.yolarkadasi.MainActivity
import com.musafirat.yolarkadasi.R

/**
 * Yönlendirme sürerken ekran kapalıyken ya da başka uygulamaya geçince de konum ve sesli
 * yönlendirme çalışsın diye ön plan hizmeti. Bildirimde sıradaki manevra görünür.
 */
class NavigationService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!NavigationManager.isNavigating) {
            stopSelf()
            return START_NOT_STICKY
        }
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION else 0
        ServiceCompat.startForeground(this, NOTIFICATION_ID, build(this), type)
        return START_NOT_STICKY
    }

    companion object {
        private const val CHANNEL = "navigation"
        private const val NOTIFICATION_ID = 1
        private var lastText = ""

        private fun createChannel(context: Context) {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (manager.getNotificationChannel(CHANNEL) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(CHANNEL, "Yönlendirme", NotificationManager.IMPORTANCE_LOW)
                )
            }
        }

        private fun build(context: Context): Notification {
            createChannel(context)
            val nav = NavigationManager
            val step = nav.upcomingStep
            val title = step?.let { "${Geo.short(nav.distanceToManeuver)} · ${it.instruction}" } ?: "Yönlendirme"
            val text = nav.destination?.let { "${it.name} · ${Geo.short(nav.remainingDistance)} kaldı" } ?: ""
            val open = PendingIntent.getActivity(
                context, 0, Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            return NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_navigation)
                .setContentTitle(title)
                .setContentText(text)
                .setContentIntent(open)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setCategory(NotificationCompat.CATEGORY_NAVIGATION)
                .build()
        }

        /** Bildirimi yalnızca yazı değiştiyse günceller (pil için). */
        fun refresh(context: Context) {
            if (!NavigationManager.isNavigating) return
            val notification = build(context)
            val key = "${notification.extras.getCharSequence(Notification.EXTRA_TITLE)}|" +
                "${notification.extras.getCharSequence(Notification.EXTRA_TEXT)}"
            if (key == lastText) return
            lastText = key
            try {
                context.getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, notification)
            } catch (_: SecurityException) {
            }
        }
    }
}
