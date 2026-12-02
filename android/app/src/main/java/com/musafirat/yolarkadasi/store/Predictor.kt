package com.musafirat.yolarkadasi.store

import android.content.Context
import android.content.SharedPreferences
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.nav.Geo
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import kotlin.math.abs
import kotlin.math.min

/**
 * Uygulama açılınca, bu saatlerde sık gidilen yeri tahmin eder.
 *
 * Her varış (yönlendirmeyle hedefe ulaşma ya da aracın park edilmesi) saatiyle kaydedilir.
 * Şu anki saatin ±1 saat çevresinde (hafta içi/hafta sonu ayrı) aynı yere (200 m içinde)
 * en az 3 kez gidilmişse o yer tahmin edilir.
 */
object Predictor {
    const val UNNAMED = "Sık gittiğin yer"

    private data class Arrival(val place: Place, val time: Long)

    private lateinit var prefs: SharedPreferences
    private var arrivals = mutableListOf<Arrival>()

    fun init(context: Context) {
        prefs = context.getSharedPreferences("predictor", Context.MODE_PRIVATE)
        val array = JSONArray(prefs.getString("arrivals", "[]"))
        arrivals = (0 until array.length()).map { i ->
            val o = array.getJSONObject(i)
            Arrival(Place(o.getString("name"), "", o.getDouble("lat"), o.getDouble("lon")), o.getLong("time"))
        }.toMutableList()
    }

    private fun near(a: Place, b: Place, meters: Double) =
        Geo.distance(a.latitude, a.longitude, b.latitude, b.longitude) < meters

    fun record(place: Place, time: Long = System.currentTimeMillis()) {
        // Aynı yer için art arda gelen kayıtları (ör. varış + hemen ardından park) tek say.
        val last = arrivals.lastOrNull()
        if (last != null && time - last.time < 30 * 60_000 && near(last.place, place, 200.0)) {
            if (last.place.name == UNNAMED) arrivals[arrivals.size - 1] = last.copy(place = last.place.copy(name = place.name))
        } else {
            arrivals += Arrival(place.copy(subtitle = ""), time)
            if (arrivals.size > 300) arrivals = arrivals.takeLast(300).toMutableList()
        }
        prefs.edit().putString("arrivals", JSONArray(arrivals.map {
            JSONObject().put("name", it.place.name).put("lat", it.place.latitude).put("lon", it.place.longitude)
                .put("time", it.time)
        }).toString()).apply()
    }

    /** Bu saatte sık gidilen yer; zaten oradaysan (500 m) null. */
    fun predict(lat: Double, lon: Double, now: Long = System.currentTimeMillis()): Place? {
        val nowMinute = minuteOfDay(now)
        val nowWeekend = isWeekend(now)
        val candidates = arrivals.filter {
            val diff = abs(minuteOfDay(it.time) - nowMinute)
            min(diff, 1440 - diff) <= 60 && isWeekend(it.time) == nowWeekend
        }
        var best: Pair<Place, Int>? = null
        for (candidate in candidates) {
            val cluster = candidates.filter { near(it.place, candidate.place, 200.0) }
            if (cluster.size < 3 || cluster.size <= (best?.second ?: 0)) continue
            // İsmi bilinen en son kaydı tercih et.
            val named = cluster.lastOrNull { it.place.name != UNNAMED } ?: cluster.last()
            best = named.place to cluster.size
        }
        val place = best?.first ?: return null
        return if (Geo.distance(lat, lon, place.latitude, place.longitude) > 500) place else null
    }

    private fun calendar(time: Long) = Calendar.getInstance().apply { timeInMillis = time }
    private fun minuteOfDay(time: Long) = calendar(time).let { it.get(Calendar.HOUR_OF_DAY) * 60 + it.get(Calendar.MINUTE) }
    private fun isWeekend(time: Long) = calendar(time).get(Calendar.DAY_OF_WEEK).let { it == Calendar.SATURDAY || it == Calendar.SUNDAY }
}
