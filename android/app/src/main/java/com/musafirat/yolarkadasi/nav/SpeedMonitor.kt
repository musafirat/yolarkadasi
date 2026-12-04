package com.musafirat.yolarkadasi.nav

import android.content.Context
import android.content.SharedPreferences
import android.location.Location
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.net.Overpass
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.json.JSONArray
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Hız göstergesi, hız sınırı uyarısı ve radar (EDS) uyarıları.
 *
 * Hız sınırları ve radar noktaları OpenStreetMap topluluk verisinden gelir. Önce üzerinde gidilen
 * yolun levha bilgisi (yöne göre de) kullanılır; yolda bilgi yoksa yol türüne ve yerleşim yeri
 * olup olmadığına göre yasal genel sınır tahmin edilir ve "tahmini" olarak gösterilir.
 * Kullanıcının kendi eklediği radar noktaları da telefonda saklanır ve uyarılara katılır.
 */
object SpeedMonitor {
    var speedKmh by mutableIntStateOf(0)
        private set
    var limitKmh by mutableStateOf<Int?>(null)
        private set
    /** Sınır levha bilgisinden değil, yol türünden tahmin edildi. */
    var limitIsEstimate by mutableStateOf(false)
        private set

    val isOverLimit: Boolean get() = limitKmh?.let { speedKmh > it + 5 } ?: false

    private var cameras: List<Pair<Double, Double>> = emptyList()
    private var userCameras: List<Pair<Double, Double>> = emptyList()
    private val warned = mutableSetOf<Int>()
    private var lastLimitQuery: Location? = null
    private var lastLimitQueryTime = 0L
    private var lastOverLimitWarning = 0L
    private var queryingLimit = false
    private var nearbyRoads: List<Overpass.Way> = emptyList()
    private var isUrban = false
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var prefs: SharedPreferences

    fun init(context: Context) {
        prefs = context.getSharedPreferences("speed", Context.MODE_PRIVATE)
        val array = JSONArray(prefs.getString("userCameras", "[]"))
        userCameras = (0 until array.length()).map { array.getJSONArray(it).let { p -> p.getDouble(0) to p.getDouble(1) } }
    }

    /** Rota boyunca radarları bir kez indirir. */
    fun prepare(route: NavRoute) {
        warned.clear()
        val points = Geo.samplePoints(route.points, 1000.0, 200)
        if (points.isEmpty()) return
        scope.launch {
            val query = "[out:json][timeout:25];node[highway=speed_camera](around:150,${Overpass.line(points)});out;"
            cameras = runCatching { Overpass.query(query) }.getOrNull()?.map { it.lat to it.lon } ?: return@launch
        }
    }

    fun reset() {
        speedKmh = 0
        limitKmh = null
        limitIsEstimate = false
        cameras = emptyList()
        warned.clear()
        lastLimitQuery = null
        nearbyRoads = emptyList()
    }

    fun addUserCamera(lat: Double, lon: Double) {
        userCameras = userCameras + (lat to lon)
        prefs.edit().putString("userCameras",
            JSONArray(userCameras.map { JSONArray(listOf(it.first, it.second)) }).toString()).apply()
    }

    fun update(location: Location) {
        speedKmh = if (location.hasSpeed() && location.speed > 0) (location.speed * 3.6).roundToInt() else 0
        checkCameras(location)
        refreshRoads(location)
        applyLimit(location)
        val now = System.currentTimeMillis()
        val limit = limitKmh
        // Tahmini sınırda yalnızca gösterge kırmızı olur; yanlış olabileceği için sesli uyarı yok.
        if (isOverLimit && !limitIsEstimate && limit != null && now - lastOverLimitWarning > 30_000) {
            lastOverLimitWarning = now
            NavigationManager.say("Hız sınırı $limit. Yavaşlayın.", VoiceKind.Warning)
        }
    }

    private fun checkCameras(location: Location) {
        (cameras + userCameras).forEachIndexed { index, (lat, lon) ->
            val distance = Geo.distance(location.latitude, location.longitude, lat, lon)
            if (distance < 500 && index !in warned) {
                warned += index
                NavigationManager.say("${Geo.spoken(distance)} ileride hız radarı var.", VoiceKind.Warning)
            } else if (distance > 1000) {
                warned -= index
            }
        }
    }

    /**
     * Çevredeki yolları (geometri + etiketler) ve yerleşim yeri olup olmadığını indirir.
     * Her konumda yeniden sorgulamak yerine bu önbellekten en uygun yol seçilir; böylece yol
     * değişince sınır hemen güncellenir.
     */
    private fun refreshRoads(location: Location) {
        val moved = lastLimitQuery?.distanceTo(location)?.toDouble() ?: Double.MAX_VALUE
        val now = System.currentTimeMillis()
        if (queryingLimit || (moved <= 250 && nearbyRoads.isNotEmpty()) || now - lastLimitQueryTime <= 10_000) return
        queryingLimit = true
        lastLimitQuery = location
        lastLimitQueryTime = now
        val at = "${location.latitude},${location.longitude}"
        val query = "[out:json][timeout:15];" +
            "way(around:400,$at)[highway~\"^($ROAD_TYPES)(_link)?$\"];out geom;" +
            "way(around:150,$at)[building];out ids $URBAN_BUILDING_COUNT;"
        scope.launch {
            try {
                val elements = runCatching { Overpass.queryWays(query) }.getOrNull() ?: return@launch
                nearbyRoads = elements.filter { it.points.size > 1 && "highway" in it.tags }
                // Binalar yalnızca kimlikle gelir (geometrisiz).
                isUrban = elements.count { it.points.isEmpty() } >= URBAN_BUILDING_COUNT
            } finally {
                queryingLimit = false
            }
        }
    }

    private fun applyLimit(location: Location) {
        val course = if (location.hasBearing() && location.hasSpeed() && location.speed > 2) location.bearing.toDouble() else null
        val result = limit(nearbyRoads, location.latitude, location.longitude, course, isUrban)
        limitKmh = result?.kmh
        limitIsEstimate = result?.isEstimate ?: false
    }

    // Hız sınırı hesabı (saf fonksiyonlar)

    data class Limit(val kmh: Int, val isEstimate: Boolean)

    private const val ROAD_TYPES = "motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service|road"
    /** 150 m içinde bu kadar bina varsa yerleşim yeri sayılır. */
    private const val URBAN_BUILDING_COUNT = 10

    /** Üzerinde gidilen yolu bulur, varsa levha sınırını, yoksa tahmini yasal sınırı döndürür. */
    fun limit(roads: List<Overpass.Way>, lat: Double, lon: Double, course: Double?, urban: Boolean): Limit? {
        val (road, forward) = matchRoad(roads, lat, lon, course) ?: return null
        postedLimit(road.tags, forward)?.let { return Limit(it, false) }
        return estimatedLimit(road.tags, urban)?.let { Limit(it, true) }
    }

    /**
     * En yakın yol; gidiş yönüyle uyuşmayan (ör. kesişen) yollar geri plana atılır.
     * İkinci değer: yolun çizim yönünde mi gidiliyor (yön bilinmiyorsa null).
     */
    fun matchRoad(roads: List<Overpass.Way>, lat: Double, lon: Double, course: Double?): Pair<Overpass.Way, Boolean?>? {
        val k = cos(Math.toRadians(lat)) * 111_320.0
        var bestScore = Double.MAX_VALUE
        var bestDistance = Double.MAX_VALUE
        var best: Pair<Overpass.Way, Boolean?>? = null
        for (road in roads) {
            for (i in 0 until road.points.size - 1) {
                val (aLat, aLon) = road.points[i]
                val (bLat, bLon) = road.points[i + 1]
                val ax = (aLon - lon) * k
                val ay = (aLat - lat) * 111_320.0
                val dx = (bLon - lon) * k - ax
                val dy = (bLat - lat) * 111_320.0 - ay
                val lengthSquared = dx * dx + dy * dy
                val t = if (lengthSquared > 0) (-(ax * dx + ay * dy) / lengthSquared).coerceIn(0.0, 1.0) else 0.0
                val distance = hypot(ax + t * dx, ay + t * dy)
                var score = distance
                var forward: Boolean? = null
                if (course != null && lengthSquared > 0) {
                    val bearing = Math.toDegrees(atan2(dx, dy))
                    val diff = abs((course - bearing + 540) % 360 - 180)
                    forward = diff < 90
                    if (min(diff, 180 - diff) > 45) score += 40
                }
                if (score < bestScore) {
                    bestScore = score
                    bestDistance = distance
                    best = road to forward
                }
            }
        }
        return best?.takeIf { bestDistance <= 40 }
    }

    /** Yolda yazılı sınır: yöne özel, genel, ya da "TR:urban" gibi yasal kategori etiketi. */
    fun postedLimit(tags: Map<String, String>, forward: Boolean?): Int? {
        val keys = listOfNotNull(
            forward?.let { if (it) "maxspeed:forward" else "maxspeed:backward" },
            "maxspeed", "maxspeed:type", "source:maxspeed", "zone:maxspeed",
        )
        return keys.firstNotNullOfOrNull { parseLimit(tags[it]) }
    }

    /**
     * Levha bilgisi yoksa Türkiye'deki otomobil için genel yasal sınır:
     * yerleşim yeri 50, şehirlerarası 90, bölünmüş yol 110, otoyol 120.
     */
    fun estimatedLimit(tags: Map<String, String>, urban: Boolean): Int? {
        val type = tags["highway"].orEmpty().removeSuffix("_link")
        return when (type) {
            "motorway" -> 120
            "residential", "living_street" -> 50
            "trunk", "primary", "secondary", "tertiary", "unclassified", "road" -> when {
                urban -> 50
                (tags["oneway"] == "yes" || tags["dual_carriageway"] == "yes") &&
                    (type == "trunk" || type == "primary") -> 110
                else -> 90
            }
            else -> null
        }
    }

    /** "50", "TR:urban" gibi OSM hız sınırı değerlerini km/s'ye çevirir. */
    fun parseLimit(value: String?): Int? = when (value) {
        null -> null
        "TR:urban" -> 50
        "TR:rural" -> 90
        "TR:trunk" -> 110
        "TR:motorway" -> 120
        else -> value.removePrefix("TR:").takeWhile { it.isDigit() }.toIntOrNull()
    }
}
