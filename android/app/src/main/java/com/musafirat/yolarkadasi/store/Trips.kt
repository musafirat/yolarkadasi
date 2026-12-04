package com.musafirat.yolarkadasi.store

import android.content.Context
import android.content.SharedPreferences
import android.location.Location
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.net.Backup
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.roundToInt

/** Yönlendirmeli yolculukları kaydeder: mesafe, süre, en yüksek hız. */
object Trips {
    data class Trip(
        val date: Long,
        val destination: String,
        val distance: Double,
        val duration: Double,
        val maxSpeedKmh: Int,
        val walking: Boolean,
        /** iPhone'dan yedekle gelen başlangıç adı ve yakıt maliyeti (korunur). */
        val origin: String? = null,
        val fuelCost: Double? = null,
    ) {
        val averageSpeedKmh: Int get() = if (duration > 0) (distance / duration * 3.6).roundToInt() else 0
    }

    var trips by mutableStateOf<List<Trip>>(emptyList())
        private set

    private lateinit var prefs: SharedPreferences
    private var current: Trip? = null
    private var last: Location? = null

    fun init(context: Context) {
        prefs = context.getSharedPreferences("trips", Context.MODE_PRIVATE)
        val array = JSONArray(prefs.getString("trips", "[]"))
        trips = (0 until array.length()).map { i ->
            val o = array.getJSONObject(i)
            Trip(o.getLong("date"), o.getString("destination"), o.getDouble("distance"), o.getDouble("duration"),
                o.getInt("maxSpeed"), o.optBoolean("walking"), o.optString("origin").ifBlank { null },
                if (o.has("fuelCost")) o.getDouble("fuelCost") else null)
        }
    }

    /** Yedekten gelen geçmiş (değişiklik sayılmaz). */
    fun replaceAll(list: List<Trip>) {
        trips = list.sortedByDescending { it.date }
        persist()
    }

    val totalDistance get() = trips.sumOf { it.distance }
    val totalDuration get() = trips.sumOf { it.duration }

    fun begin(destination: String, walking: Boolean) {
        current = Trip(System.currentTimeMillis(), destination, 0.0, 0.0, 0, walking)
        last = null
    }

    fun add(location: Location) {
        val trip = current ?: return
        if (location.accuracy >= 50) return
        var distance = trip.distance
        last?.let {
            val delta = location.distanceTo(it)
            if (delta <= 5) return
            distance += delta
        }
        last = location
        val speed = if (location.hasSpeed()) (location.speed * 3.6).roundToInt() else 0
        current = trip.copy(distance = distance, maxSpeedKmh = maxOf(trip.maxSpeedKmh, speed))
    }

    /** @return biten yolculuk (çok kısaysa null). */
    fun finish(): Trip? {
        val trip = current ?: return null
        current = null
        val done = trip.copy(duration = (System.currentTimeMillis() - trip.date) / 1000.0)
        // Çok kısa denemeler geçmişi kirletmesin.
        if (done.distance <= 200) return null
        trips = listOf(done) + trips
        save()
        return done
    }

    fun delete(trip: Trip) {
        trips = trips - trip
        save()
    }

    private fun save() {
        persist()
        Backup.changed(Backup.Section.Trips)
    }

    private fun persist() {
        prefs.edit().putString("trips", JSONArray(trips.take(500).map {
            JSONObject().put("date", it.date).put("destination", it.destination).put("distance", it.distance)
                .put("duration", it.duration).put("maxSpeed", it.maxSpeedKmh).put("walking", it.walking)
                .apply {
                    it.origin?.let { o -> put("origin", o) }
                    it.fuelCost?.let { c -> put("fuelCost", c) }
                }
        }).toString()).apply()
    }
}
