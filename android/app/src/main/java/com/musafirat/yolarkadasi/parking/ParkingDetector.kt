package com.musafirat.yolarkadasi.parking

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.ActivityRecognition
import com.google.android.gms.location.ActivityTransition
import com.google.android.gms.location.ActivityTransitionRequest
import com.google.android.gms.location.ActivityTransitionResult
import com.google.android.gms.location.DetectedActivity
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.musafirat.yolarkadasi.MainActivity
import com.musafirat.yolarkadasi.R
import com.musafirat.yolarkadasi.store.Settings

/**
 * Aracın park edildiğini kendiliğinden anlar ve araca 200 m yaklaşınca haber verir.
 *
 * - Telefonun hareket algılaması (Google Play Hizmetleri) "araçtan indi" deyince son konum park yeri sayılır
 *   ve "Aracını mı park ettin?" bildirimi gelir. GPS sürekli açık kalmaz, pil harcamaz.
 * - Park yerinin 200 m çevresine yeniden girilince "Aracın burada" bildirimi gelir.
 *
 * Gerekli izinler: fiziksel etkinlik, konuma "Her zaman izin ver", bildirim.
 */
object ParkingDetector {
    private const val CHANNEL = "parking"
    private const val GEOFENCE_ID = "parkedCar"
    const val ACTION_TRANSITION = "com.musafirat.yolarkadasi.PARK_TRANSITION"
    const val ACTION_GEOFENCE = "com.musafirat.yolarkadasi.PARK_GEOFENCE"
    const val ACTION_NOT_PARKED = "com.musafirat.yolarkadasi.NOT_PARKED"
    const val EXTRA_TAKE_PHOTO = "takePhoto"

    fun hasPermissions(context: Context): Boolean {
        fun granted(p: String) = ContextCompat.checkSelfPermission(context, p) == PackageManager.PERMISSION_GRANTED
        val activity = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || granted(Manifest.permission.ACTIVITY_RECOGNITION)
        val background = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            granted(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        return activity && background && granted(Manifest.permission.ACCESS_FINE_LOCATION)
    }

    private fun pending(context: Context, action: String, code: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context, code, Intent(context, ParkingReceiver::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
        )

    /** Ayar açıksa ve izinler varsa algılamayı başlatır (uygulama her açılışta yeniler). */
    @SuppressLint("MissingPermission")
    fun start(context: Context) {
        if (!Settings.autoParking.value || !hasPermissions(context)) return
        val transitions = listOf(
            ActivityTransition.Builder().setActivityType(DetectedActivity.IN_VEHICLE)
                .setActivityTransition(ActivityTransition.ACTIVITY_TRANSITION_ENTER).build(),
            ActivityTransition.Builder().setActivityType(DetectedActivity.IN_VEHICLE)
                .setActivityTransition(ActivityTransition.ACTIVITY_TRANSITION_EXIT).build(),
            ActivityTransition.Builder().setActivityType(DetectedActivity.WALKING)
                .setActivityTransition(ActivityTransition.ACTIVITY_TRANSITION_ENTER).build(),
        )
        runCatching {
            ActivityRecognition.getClient(context)
                .requestActivityTransitionUpdates(ActivityTransitionRequest(transitions), pending(context, ACTION_TRANSITION, 10))
        }
        ParkingStore.parkedCar?.let { watch(context, it.latitude, it.longitude) }
    }

    @SuppressLint("MissingPermission")
    fun stop(context: Context) {
        runCatching { ActivityRecognition.getClient(context).removeActivityTransitionUpdates(pending(context, ACTION_TRANSITION, 10)) }
        runCatching { LocationServices.getGeofencingClient(context).removeGeofences(listOf(GEOFENCE_ID)) }
    }

    /** Park yerini kaydeder ve 200 m uyarısı için izlemeye alır. */
    fun park(context: Context, latitude: Double, longitude: Double) {
        ParkingStore.park(latitude, longitude)
        watch(context, latitude, longitude)
    }

    fun forget(context: Context) {
        ParkingStore.clear()
        runCatching { LocationServices.getGeofencingClient(context).removeGeofences(listOf(GEOFENCE_ID)) }
    }

    @SuppressLint("MissingPermission")
    private fun watch(context: Context, latitude: Double, longitude: Double) {
        if (!hasPermissions(context)) return
        val geofence = Geofence.Builder()
            .setRequestId(GEOFENCE_ID)
            .setCircularRegion(latitude, longitude, 200f)
            .setExpirationDuration(Geofence.NEVER_EXPIRE)
            .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_ENTER)
            .build()
        // Başlangıçta zaten içerideyiz; yalnızca uzaklaşıp geri gelince haber ver.
        val request = GeofencingRequest.Builder().setInitialTrigger(0).addGeofence(geofence).build()
        runCatching { LocationServices.getGeofencingClient(context).addGeofences(request, pending(context, ACTION_GEOFENCE, 11)) }
    }

    /** Sürüş bitti: şu anki konumu park yeri olarak kaydet ve sor. */
    @SuppressLint("MissingPermission")
    fun carDidStop(context: Context, done: () -> Unit) {
        val client = LocationServices.getFusedLocationProviderClient(context)
        client.getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, null)
            .addOnCompleteListener { task ->
                val location = if (task.isSuccessful) task.result else null
                if (location != null) {
                    park(context, location.latitude, location.longitude)
                    com.musafirat.yolarkadasi.store.Predictor.record(
                        com.musafirat.yolarkadasi.Place(com.musafirat.yolarkadasi.store.Predictor.UNNAMED, "",
                            location.latitude, location.longitude))
                    notify(
                        context, 1,
                        "Aracını mı park ettin?",
                        "Yerini kaydettim. Kolonun ya da park yerinin fotoğrafını çekmek ister misin?",
                        withActions = true,
                    )
                }
                done()
            }
    }

    fun notify(context: Context, id: Int, title: String, text: String, withActions: Boolean = false) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL) == null) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Park hatırlatması", NotificationManager.IMPORTANCE_HIGH))
        }
        val open = PendingIntent.getActivity(
            context, 20, Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_navigation)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
        if (withActions) {
            val photo = PendingIntent.getActivity(
                context, 21,
                Intent(context, MainActivity::class.java).putExtra(EXTRA_TAKE_PHOTO, true)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val no = PendingIntent.getBroadcast(
                context, 22, Intent(context, ParkingReceiver::class.java).setAction(ACTION_NOT_PARKED),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            builder.addAction(0, "Fotoğraf çek", photo).addAction(0, "Hayır", no)
        }
        try {
            manager.notify(id, builder.build())
        } catch (_: SecurityException) {
        }
    }
}

/** Hareket algılama, 200 m bölgesi ve bildirimdeki "Hayır" düğmesi buraya gelir. */
class ParkingReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val prefs = context.getSharedPreferences("parkingDetector", Context.MODE_PRIVATE)
        when (intent.action) {
            ParkingDetector.ACTION_NOT_PARKED -> {
                ParkingDetector.forget(context)
                context.getSystemService(NotificationManager::class.java).cancel(1)
            }
            ParkingDetector.ACTION_GEOFENCE -> {
                val event = GeofencingEvent.fromIntent(intent) ?: return
                if (!event.hasError() && event.geofenceTransition == Geofence.GEOFENCE_TRANSITION_ENTER &&
                    ParkingStore.parkedCar != null) {
                    ParkingDetector.notify(context, 2, "Aracın burada", "Park ettiğin yere 200 metreden az kaldı.")
                }
            }
            ParkingDetector.ACTION_TRANSITION -> {
                if (!ActivityTransitionResult.hasResult(intent)) return
                val result = ActivityTransitionResult.extractResult(intent) ?: return
                for (event in result.transitionEvents) {
                    val driving = prefs.getBoolean("driving", false)
                    val enterVehicle = event.activityType == DetectedActivity.IN_VEHICLE &&
                        event.transitionType == ActivityTransition.ACTIVITY_TRANSITION_ENTER
                    val leftVehicle = driving && (
                        (event.activityType == DetectedActivity.IN_VEHICLE &&
                            event.transitionType == ActivityTransition.ACTIVITY_TRANSITION_EXIT) ||
                            (event.activityType == DetectedActivity.WALKING &&
                                event.transitionType == ActivityTransition.ACTIVITY_TRANSITION_ENTER))
                    if (enterVehicle) {
                        prefs.edit().putBoolean("driving", true).apply()
                    } else if (leftVehicle) {
                        prefs.edit().putBoolean("driving", false).apply()
                        val pending = goAsync()
                        ParkingDetector.carDidStop(context) { pending.finish() }
                        return
                    }
                }
            }
        }
    }
}
