package com.musafirat.yolarkadasi.nav

import android.location.Location
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.net.Overpass
import com.musafirat.yolarkadasi.store.Settings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Okul bölgesi ve yaya geçidi uyarıları (sesli + ekranda kısa bir şerit).
 *
 * Veri OpenStreetMap'ten (Overpass) gelir ve yalnızca rota üzerindekiler dikkate alınır:
 * - Okul: `amenity=school/kindergarten` alanları ve `hazard=school_zone` işaretleri.
 * - Yaya geçidi: rotanın üstündeki `highway=crossing` noktaları. Işıklı geçitler atlanır
 *   (ışık zaten uyarıyor), yavaş giderken ve kısa aralıklarla tekrar uyarılmaz.
 * Rota parça parça (30 km) indirilir; sürücü ilerledikçe sıradaki parça alınır.
 */
object HazardMonitor {
    enum class Kind(val title: String) { School("Okul bölgesi"), Crossing("Yaya geçidi") }

    class Alert(val kind: Kind, val distance: Int)

    /** Ekranda gösterilen uyarı; birkaç saniye sonra kendiliğinden kalkar. */
    var alert by mutableStateOf<Alert?>(null)
        private set

    private class Hazard(val kind: Kind, val position: Double)

    private const val CHUNK = 30_000.0
    private var points: List<Pair<Double, Double>> = emptyList()
    private var along: DoubleArray = DoubleArray(0)
    private val hazards = mutableListOf<Hazard>()
    private val warned = mutableSetOf<Int>()
    private var progressIndex = 0
    private var fetchedUntil = 0.0
    private var fetching = false
    private var lastFailure = 0L
    private val lastWarning = mutableMapOf<Kind, Long>()
    private var generation = 0
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    fun prepare(route: NavRoute) {
        reset()
        points = route.points
        along = cumulativeDistances(points)
        fetchNextChunk()
    }

    fun reset() {
        generation++
        points = emptyList()
        along = DoubleArray(0)
        hazards.clear()
        warned.clear()
        progressIndex = 0
        fetchedUntil = 0.0
        fetching = false
        alert = null
    }

    private fun fetchNextChunk() {
        val start = fetchedUntil
        val end = start + CHUNK
        if (fetching || along.isEmpty() || start >= along.last() ||
            System.currentTimeMillis() - lastFailure < 30_000 ||
            !(Settings.warnSchoolZones.value || Settings.warnCrossings.value)) return
        fetching = true
        val line = sample(start, end, 80.0)
        val gen = generation
        scope.launch {
            val elements = runCatching { Overpass.query(query(Overpass.line(line))) }.getOrNull()
            if (gen != generation) return@launch
            fetching = false
            if (elements == null) {   // Ağ hatası: 30 sn sonra yeniden dener.
                lastFailure = System.currentTimeMillis()
                return@launch
            }
            fetchedUntil = end
            for (e in elements) {
                val kind = kindOf(e.tags) ?: continue
                val position = positionOf(e.lat, e.lon, start, end) ?: continue
                hazards += Hazard(kind, position)
            }
        }
    }

    /** Rotanın [from, to] aralığından yaklaşık `spacing` metrede bir nokta (en çok 400). */
    private fun sample(from: Double, to: Double, spacing: Double): List<Pair<Double, Double>> {
        val result = mutableListOf<Pair<Double, Double>>()
        var last = -Double.MAX_VALUE
        for (i in points.indices) {
            val d = along[i]
            if (d < from - spacing || d > to + spacing) continue
            if (d - last >= spacing) { result += points[i]; last = d }
        }
        if (result.size <= 400) return result
        val step = result.size / 400.0
        return (0 until 400).map { result[(it * step).toInt()] }
    }

    /** Noktanın rota üzerindeki konumu (en yakın rota noktası). */
    private fun positionOf(lat: Double, lon: Double, from: Double, to: Double): Double? {
        var best = Double.MAX_VALUE
        var position: Double? = null
        for (i in points.indices) {
            if (along[i] < from - 200 || along[i] > to + 200) continue
            val d = Geo.distance(lat, lon, points[i].first, points[i].second)
            if (d < best) { best = d; position = along[i] }
        }
        return position
    }

    fun update(location: Location) {
        if (points.isEmpty()) return
        advanceProgress(location)
        val progress = along[progressIndex]
        if (progress > fetchedUntil - 5000) fetchNextChunk()

        val speed = if (location.hasSpeed()) max(location.speed.toDouble(), 0.0) else 0.0
        hazards.forEachIndexed { index, hazard ->
            if (index in warned) return@forEachIndexed
            val ahead = hazard.position - progress
            val due = when (hazard.kind) {
                Kind.School -> Settings.warnSchoolZones.value && ahead > -50 && ahead < 300
                // Yavaş giderken (trafik, park yeri arama) geçitler zaten dikkatle geçiliyor.
                Kind.Crossing -> Settings.warnCrossings.value && speed * 3.6 >= 20 &&
                    ahead > 0 && ahead < max(80.0, speed * 7)
            }
            if (!due) return@forEachIndexed
            warned += index
            warn(hazard.kind, max(0.0, ahead))
        }
    }

    /** Rotadaki ilerlemeyi bir önceki noktadan ileri doğru arar (geri dönüş ve paralel yollar karışmasın). */
    private fun advanceProgress(location: Location) {
        var best = progressIndex
        var bestDistance = Double.MAX_VALUE
        for (i in max(0, progressIndex - 5) until minOf(points.size, progressIndex + 300)) {
            val d = Geo.distance(location.latitude, location.longitude, points[i].first, points[i].second)
            if (d < bestDistance) { bestDistance = d; best = i }
        }
        progressIndex = best
    }

    private fun warn(kind: Kind, distance: Double) {
        // Sık geçitli caddelerde art arda konuşmasın: aynı türde en az 45 sn (okulda 2 dk) ara.
        val now = System.currentTimeMillis()
        val cooldown = if (kind == Kind.School) 120_000 else 45_000
        if (now - (lastWarning[kind] ?: 0L) < cooldown) return
        lastWarning[kind] = now
        val shown = Alert(kind, distance.roundToInt())
        alert = shown
        val rounded = (distance / 10).roundToInt() * 10
        NavigationManager.say(if (rounded >= 50) "$rounded metre ileride ${kind.title.lowercase()}." else "${kind.title}.")
        scope.launch {
            delay(6_000)
            if (alert === shown) alert = null
        }
    }

    fun query(line: String) = "[out:json][timeout:25];" +
        "(node[highway=crossing](around:12,$line);" +
        "nwr[amenity~\"^(school|kindergarten)$\"](around:60,$line);" +
        "node[hazard=school_zone](around:30,$line););out center;"

    /** OSM etiketlerinden uyarı türü. Işıklı ya da "geçit yok" olarak işaretli geçitler atlanır. */
    fun kindOf(tags: Map<String, String>): Kind? {
        if (tags["amenity"] == "school" || tags["amenity"] == "kindergarten" || tags["hazard"] == "school_zone") {
            return Kind.School
        }
        if (tags["highway"] != "crossing") return null
        if (tags["crossing"] == "traffic_signals" || tags["crossing"] == "no" || tags["crossing_signals"] == "yes") {
            return null
        }
        return Kind.Crossing
    }

    fun cumulativeDistances(points: List<Pair<Double, Double>>): DoubleArray {
        val result = DoubleArray(points.size)
        for (i in 1 until points.size) {
            result[i] = result[i - 1] + Geo.distance(points[i - 1].first, points[i - 1].second, points[i].first, points[i].second)
        }
        return result
    }
}
