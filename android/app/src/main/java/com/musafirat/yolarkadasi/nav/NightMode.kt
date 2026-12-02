package com.musafirat.yolarkadasi.nav

import java.util.Calendar
import java.util.TimeZone
import kotlin.math.PI
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin

/** Güneşin ufkun altında olup olmadığını konuma göre hesaplar (internet gerekmez, ±birkaç dakika hassas). */
object NightMode {
    fun isDark(latitude: Double, longitude: Double, time: Long = System.currentTimeMillis()): Boolean {
        val c = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply { timeInMillis = time }
        val dayOfYear = c.get(Calendar.DAY_OF_YEAR).toDouble()
        val utcMinutes = (c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)).toDouble()
        val b = 2 * PI / 365 * (dayOfYear - 81)
        val declination = 23.44 * sin(b) * PI / 180
        val equationOfTime = 9.87 * sin(2 * b) - 7.53 * cos(b) - 1.5 * sin(b)
        val solarMinutes = utcMinutes + 4 * longitude + equationOfTime
        val hourAngle = (solarMinutes / 4 - 180) * PI / 180
        val lat = latitude * PI / 180
        val elevation = asin(sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hourAngle))
        return elevation * 180 / PI < -0.833
    }
}
