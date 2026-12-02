package com.musafirat.yolarkadasi.nav

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.app.NotificationCompat
import com.musafirat.yolarkadasi.MainActivity
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.R
import java.util.Calendar

/**
 * "Şu saatte çıkacağım": 15 dakika önce ve çıkış saatinde bildirim gelir; dokununca (uygulama açıksa hemen)
 * yönlendirme başlar.
 */
object DepartureScheduler {
    data class Plan(val place: Place, val time: Long, val walking: Boolean)

    var plan by mutableStateOf<Plan?>(null)
        private set
    /** Çıkış saati geldi: ekran açıksa yönlendirmeyi başlatır. */
    var due by mutableStateOf(false)

    const val EXTRA_DEPART = "depart"
    private const val ACTION_SOON = "com.musafirat.yolarkadasi.DEPART_SOON"
    private const val ACTION_NOW = "com.musafirat.yolarkadasi.DEPART_NOW"
    private lateinit var prefs: SharedPreferences

    fun init(context: Context) {
        prefs = context.getSharedPreferences("departure", Context.MODE_PRIVATE)
        if (prefs.contains("time") && prefs.getLong("time", 0) > System.currentTimeMillis() - 3600_000) {
            plan = Plan(
                Place(prefs.getString("name", "Hedef")!!, "", Double.fromBits(prefs.getLong("lat", 0)),
                    Double.fromBits(prefs.getLong("lon", 0))),
                prefs.getLong("time", 0), prefs.getBoolean("walking", false),
            )
        }
    }

    /**
     * Trafik verisi olmadığı için yoğun saatlerde (hafta içi 07-10, 17-20) süreye %25 pay eklenir.
     * @return yoğun saat payı (saniye); yoksa 0.
     */
    fun rushHourExtra(duration: Double, departure: Long): Double {
        val c = Calendar.getInstance().apply { timeInMillis = departure }
        val weekday = c.get(Calendar.DAY_OF_WEEK) !in listOf(Calendar.SATURDAY, Calendar.SUNDAY)
        val hour = c.get(Calendar.HOUR_OF_DAY)
        return if (weekday && (hour in 7..9 || hour in 17..19)) duration * 0.25 else 0.0
    }

    fun schedule(context: Context, place: Place, walking: Boolean, time: Long, note: String?) {
        cancel(context)
        plan = Plan(place, time, walking)
        prefs.edit().putString("name", place.name).putLong("lat", place.latitude.toRawBits())
            .putLong("lon", place.longitude.toRawBits()).putLong("time", time).putBoolean("walking", walking)
            .putString("note", note).apply()
        val alarms = context.getSystemService(AlarmManager::class.java)
        val soon = time - 15 * 60_000
        if (soon > System.currentTimeMillis()) {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, soon, pending(context, ACTION_SOON))
        }
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, pending(context, ACTION_NOW))
    }

    fun cancel(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        alarms.cancel(pending(context, ACTION_SOON))
        alarms.cancel(pending(context, ACTION_NOW))
        plan = null
        prefs.edit().clear().apply()
    }

    /** Planı tüketir: rotayı hesaplayıp yönlendirmeyi başlatmak ekranın işi. */
    fun take(): Plan? {
        val p = plan ?: return null
        plan = null
        due = false
        prefs.edit().clear().apply()
        return p
    }

    private fun pending(context: Context, action: String) = PendingIntent.getBroadcast(
        context, action.hashCode(), Intent(context, DepartureReceiver::class.java).setAction(action),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    internal fun onAlarm(context: Context, action: String?) {
        val p = plan ?: return
        val note = prefs.getString("note", null)
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel("departure") == null) {
            manager.createNotificationChannel(NotificationChannel("departure", "Planlı çıkış", NotificationManager.IMPORTANCE_HIGH))
        }
        val open = PendingIntent.getActivity(
            context, 40,
            Intent(context, MainActivity::class.java).putExtra(EXTRA_DEPART, true).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val (title, text) = if (action == ACTION_SOON) {
            "15 dakika sonra yola çıkıyorsun" to (p.place.name + (note?.let { ". $it" } ?: ""))
        } else {
            due = true
            "Yola çıkma vakti" to "${p.place.name} için yönlendirme hazır. Dokun, başlasın." + (note?.let { " $it" } ?: "")
        }
        val notification = NotificationCompat.Builder(context, "departure")
            .setSmallIcon(R.drawable.ic_navigation).setContentTitle(title).setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(open).setAutoCancel(true).build()
        try {
            manager.notify(if (action == ACTION_SOON) 41 else 42, notification)
        } catch (_: SecurityException) {
        }
    }
}

class DepartureReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = DepartureScheduler.onAlarm(context, intent.action)
}
