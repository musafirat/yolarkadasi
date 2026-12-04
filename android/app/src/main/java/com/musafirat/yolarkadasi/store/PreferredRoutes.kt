package com.musafirat.yolarkadasi.store

import android.content.Context
import android.location.Location
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.nav.RouteLearning
import com.musafirat.yolarkadasi.net.Router
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Araçla gidilen yolu kaydeder; aynı yerden aynı yere en az iki kez aynı yoldan gidildiyse
 * bir sonraki rotada bu yolu "Tercih ettiğiniz rota" olarak önerir. Her şey telefonda kalır.
 */
object PreferredRoutes {
    private lateinit var file: File
    /** Yeniden eskiye. */
    private var tracks: List<List<Pair<Double, Double>>> = emptyList()
    private var recording: MutableList<Pair<Double, Double>>? = null

    fun init(context: Context) {
        file = File(context.filesDir, "driven-tracks.json")
        tracks = runCatching {
            val array = JSONArray(file.readText())
            (0 until array.length()).map { i ->
                val points = array.getJSONObject(i).getJSONArray("points")
                (0 until points.length() / 2).map { points.getDouble(it * 2) to points.getDouble(it * 2 + 1) }
            }
        }.getOrDefault(emptyList())
    }

    val isEmpty: Boolean get() = tracks.isEmpty()

    // region Kayıt

    fun begin() {
        recording = if (Settings.learnRoutes.value) mutableListOf() else null
    }

    fun add(location: Location) {
        val points = recording ?: return
        if (!location.hasAccuracy() || location.accuracy >= 30) return
        val last = points.lastOrNull()
        if (last != null && Geo.distance(last.first, last.second, location.latitude, location.longitude) < 50) return
        points += location.latitude to location.longitude
    }

    /** Ara nokta eklendi ya da yolculuk yarıda bitti: bu yol öğrenilmez. */
    fun discard() {
        recording = null
    }

    /** Hedefe varıldı: yolu sakla. */
    fun finish() {
        val points = recording ?: return
        recording = null
        if (points.size < 10) return
        val kept = Geo.samplePoints(points, 50.0, 400).let { if (it.last() != points.last()) it + points.last() else it }
        tracks = (listOf(kept) + tracks).take(150)
        save()
    }

    fun clear() {
        tracks = emptyList()
        file.delete()
    }

    private fun save() {
        val array = JSONArray(tracks.map { track ->
            JSONObject().put("points", JSONArray(track.flatMap { listOf(it.first, it.second) }))
        })
        runCatching { file.writeText(array.toString()) }
    }

    // endregion

    // region Öneri

    const val ROUTE_NAME = "Tercih ettiğiniz rota"

    /**
     * Buradan oraya alışkanlık hâline gelmiş yol (yakınındaki son 6 yolculuktan en az 2'si aynıysa).
     * Bulunduğun yere en yakın noktadan başlar.
     */
    fun habitualTrack(start: Pair<Double, Double>, end: Pair<Double, Double>): List<Pair<Double, Double>>? {
        val candidates = tracks.asSequence().filter { track ->
            Geo.distance(track.first().first, track.first().second, start.first, start.second) < 500 &&
                Geo.distance(track.last().first, track.last().second, end.first, end.second) < 300
        }.take(6).toList()
        val track = RouteLearning.habitual(candidates)?.let { candidates[it] } ?: return null
        return track.drop(Geo.nearestIndex(start.first, start.second, track))
    }

    /**
     * Seçeneklerden biri zaten bu yolu izliyorsa onu, yoksa yolun saptığı yerlerden "geçerek" (durmadan)
     * giden yeni bir rota döndürür.
     */
    suspend fun routeFollowing(
        track: List<Pair<Double, Double>>,
        options: List<NavRoute>,
        from: Pair<Double, Double>,
        to: Place,
        avoidTolls: Boolean,
        avoidHighways: Boolean,
    ): NavRoute? {
        options.firstOrNull { RouteLearning.detours(track, shape(it)).isEmpty() }?.let { return it }
        val fastest = options.firstOrNull() ?: return null
        var vias = listOf<Int>()
        var candidate = fastest
        // İlk denemede kaçan sapmalar için bir tur daha.
        repeat(2) {
            val found = RouteLearning.detours(track, shape(candidate))
            if (found.isEmpty()) return@repeat
            vias = (vias + found).distinct().sorted().take(6)
            candidate = runCatching {
                Router.route(listOf(from) + vias.map { track[it] } + listOf(to.latitude to to.longitude),
                    walking = false, avoidTolls = avoidTolls, avoidHighways = avoidHighways, throughVias = true).first()
            }.getOrNull() ?: return null
        }
        if (candidate === fastest) return null
        // Ara nokta yanlış şeride düşüp rota dönüş yaptıysa öneri bozuk: gösterme.
        if (!RouteLearning.isSame(track, shape(candidate), minimum = 0.8)) return null
        return candidate.copy(name = ROUTE_NAME)
    }

    private fun shape(route: NavRoute) = Geo.samplePoints(route.points, 25.0, 2000)

    // endregion
}
