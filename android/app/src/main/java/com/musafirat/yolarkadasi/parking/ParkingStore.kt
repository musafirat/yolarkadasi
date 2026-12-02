package com.musafirat.yolarkadasi.parking

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.File

/** Park edilen aracın yeri ve kolon/park yeri fotoğrafı. Telefonda saklanır. */
object ParkingStore {
    data class ParkedCar(val latitude: Double, val longitude: Double, val time: Long)

    var parkedCar by mutableStateOf<ParkedCar?>(null)
        private set
    /** Fotoğraf her değişince artar; ekran yeniden yüklesin diye. */
    var photoVersion by mutableIntStateOf(0)
        private set
    /** Bildirimden "Fotoğraf çek" seçilince kamera açılsın diye. */
    var requestPhoto by mutableStateOf(false)

    private lateinit var prefs: SharedPreferences
    lateinit var photoFile: File
        private set

    fun init(context: Context) {
        prefs = context.getSharedPreferences("parking", Context.MODE_PRIVATE)
        photoFile = File(File(context.filesDir, "park").apply { mkdirs() }, "park.jpg")
        if (prefs.contains("latBits")) {
            parkedCar = ParkedCar(
                Double.fromBits(prefs.getLong("latBits", 0)),
                Double.fromBits(prefs.getLong("lonBits", 0)),
                prefs.getLong("time", 0),
            )
        }
    }

    fun park(latitude: Double, longitude: Double) {
        clear()
        parkedCar = ParkedCar(latitude, longitude, System.currentTimeMillis())
        prefs.edit()
            .putLong("latBits", latitude.toRawBits())
            .putLong("lonBits", longitude.toRawBits())
            .putLong("time", System.currentTimeMillis())
            .apply()
    }

    fun clear() {
        parkedCar = null
        prefs.edit().clear().apply()
        if (photoFile.exists()) photoFile.delete()
        photoVersion++
    }

    fun photoSaved() {
        photoVersion++
    }

    /** Ekranda göstermek için küçültülmüş fotoğraf. */
    fun loadPhoto(maxSize: Int = 1024): Bitmap? {
        if (!photoFile.exists()) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(photoFile.path, bounds)
        var sample = 1
        while (bounds.outWidth / sample > maxSize || bounds.outHeight / sample > maxSize) sample *= 2
        return BitmapFactory.decodeFile(photoFile.path, BitmapFactory.Options().apply { inSampleSize = sample })
    }
}
