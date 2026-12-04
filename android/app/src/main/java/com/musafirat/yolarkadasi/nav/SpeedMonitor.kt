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
import kotlin.math.roundToInt

/**
 * Hız göstergesi, hız sınırı uyarısı ve radar (EDS) uyarıları.
 *
 * Hız sınırları ve radar noktaları OpenStreetMap topluluk verisinden gelir; her yolda olmayabilir.
 * Kullanıcının kendi eklediği radar noktaları da telefonda saklanır ve uyarılara katılır.
 */
object SpeedMonitor {
    var speedKmh by mutableIntStateOf(0)
        private set
    var limitKmh by mutableStateOf<Int?>(null)
        private set

    val isOverLimit: Boolean get() = limitKmh?.let { speedKmh > it + 5 } ?: false

    private var cameras: List<Pair<Double, Double>> = emptyList()
    private var userCameras: List<Pair<Double, Double>> = emptyList()
    private val warned = mutableSetOf<Int>()
    private var lastLimitQuery: Location? = null
    private var lastLimitQueryTime = 0L
    private var lastOverLimitWarning = 0L
    private var queryingLimit = false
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
        cameras = emptyList()
        warned.clear()
        lastLimitQuery = null
    }

    fun addUserCamera(lat: Double, lon: Double) {
        userCameras = userCameras + (lat to lon)
        prefs.edit().putString("userCameras",
            JSONArray(userCameras.map { JSONArray(listOf(it.first, it.second)) }).toString()).apply()
    }

    fun update(location: Location) {
        speedKmh = if (location.hasSpeed() && location.speed > 0) (location.speed * 3.6).roundToInt() else 0
        checkCameras(location)
        refreshLimit(location)
        val now = System.currentTimeMillis()
        val limit = limitKmh
        if (isOverLimit && limit != null && now - lastOverLimitWarning > 30_000) {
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

    private fun refreshLimit(location: Location) {
        val moved = lastLimitQuery?.distanceTo(location)?.toDouble() ?: Double.MAX_VALUE
        val now = System.currentTimeMillis()
        if (queryingLimit || (moved <= 500 && now - lastLimitQueryTime <= 60_000)) return
        queryingLimit = true
        lastLimitQuery = location
        lastLimitQueryTime = now
        scope.launch {
            try {
                val query = "[out:json][timeout:10];way(around:25,${location.latitude},${location.longitude})" +
                    "[highway][maxspeed];out tags;"
                val elements = runCatching { queryWays(query) }.getOrNull() ?: return@launch
                limitKmh = elements.firstNotNullOfOrNull { parseLimit(it) }
            } finally {
                queryingLimit = false
            }
        }
    }

    /** "out tags" yollarda koordinat döndürmez; yalnızca maxspeed değerlerini al. */
    private suspend fun queryWays(query: String): List<String> =
        Overpass.queryTags(query).mapNotNull { it["maxspeed"] }

    /** "50", "TR:urban" gibi OSM hız sınırı değerlerini km/s'ye çevirir. */
    fun parseLimit(value: String?): Int? = when (value) {
        null -> null
        "TR:urban" -> 50
        "TR:rural" -> 90
        "TR:trunk" -> 110
        "TR:motorway" -> 120
        else -> value.takeWhile { it.isDigit() }.toIntOrNull()
    }
}
