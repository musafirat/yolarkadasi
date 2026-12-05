package com.musafirat.yolarkadasi.net

import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.store.Settings
import java.util.Calendar

/**
 * İstanbul'un olağan trafiği: kendi sunucunun İBB açık verisinden ürettiği profil (server/trafik.js).
 * Her ~600×900 m'lik hücre için hafta içi / cumartesi / pazar × 24 saat, olağan hızın serbest akışa oranı (%).
 * Sunucu adresi yoksa ya da rota İstanbul dışındaysa hiçbir şey değişmez.
 */
object IbbTraffic {
    private const val TTL_MS = 24 * 60 * 60 * 1000L
    private var cells: Map<String, IntArray> = emptyMap()
    private var loadedAt = 0L
    private var loadedFrom = ""

    private val base: String?
        get() = LiveShare.serverUrl.trim().trimEnd('/').takeIf { Settings.ibbTraffic.value && it.startsWith("http") }

    /** Profil bir günden eskiyse sunucudan yeniden alınır; alınamazsa eldeki kullanılır. */
    private suspend fun profile(): Map<String, IntArray> {
        val base = base ?: return emptyMap()
        if (base == loadedFrom && System.currentTimeMillis() - loadedAt < TTL_MS) return cells
        runCatching {
            val json = Http.getJson("$base/trafik/profil").getJSONObject("hucreler")
            cells = json.keys().asSequence().associateWith { key ->
                val slots = json.getJSONArray(key)
                IntArray(slots.length()) { slots.getInt(it) }
            }
        }
        loadedAt = System.currentTimeMillis()
        loadedFrom = base
        return cells
    }

    /** 0 hafta içi, 1 cumartesi, 2 pazar; × 24 + saat. */
    fun slot(time: Calendar = Calendar.getInstance()): Int {
        val type = when (time.get(Calendar.DAY_OF_WEEK)) {
            Calendar.SATURDAY -> 1
            Calendar.SUNDAY -> 2
            else -> 0
        }
        return type * 24 + time.get(Calendar.HOUR_OF_DAY)
    }

    /** Olağan hızın serbest akışa oranı (10–100) ya da veri yoksa null. */
    fun ratio(cells: Map<String, IntArray>, lat: Double, lon: Double, slot: Int): Int? =
        cells[geohash(lat, lon)]?.getOrNull(slot)?.takeIf { it > 0 }

    /**
     * Rotanın her parçasının süresini o hücrenin olağan yavaşlamasına göre uzatır.
     * Rota hiçbir hücreye değmiyorsa (İstanbul dışı) rotalar aynen döner.
     */
    suspend fun adjust(routes: List<NavRoute>): List<NavRoute> {
        val cells = profile()
        if (cells.isEmpty()) return routes
        val slot = slot()
        return routes.map { route -> factor(cells, route, slot)?.let { route.copy(duration = route.duration * it) } ?: route }
    }

    /** Rotanın serbest akışa göre ne kadar yavaş süreceği (≥ 1) ya da hiç veri yoksa null. */
    fun factor(cells: Map<String, IntArray>, route: NavRoute, slot: Int): Double? {
        var total = 0.0
        var slowed = 0.0
        var hit = false
        for ((a, b) in route.points.zipWithNext()) {
            val length = Geo.distance(a.first, a.second, b.first, b.second)
            val ratio = ratio(cells, (a.first + b.first) / 2, (a.second + b.second) / 2, slot)
            if (ratio != null) hit = true
            total += length
            slowed += length * 100.0 / (ratio ?: 100)
        }
        return if (hit && total > 0) slowed / total else null
    }

    /** Rotanın olağan trafikte yavaş kesimleri: 1 = yoğun (%60 altı), 2 = çok yoğun (%40 altı). */
    suspend fun slowSections(route: NavRoute): List<Pair<List<Pair<Double, Double>>, Int>> {
        val cells = profile()
        if (cells.isEmpty() || route.isWalking) return emptyList()
        val slot = slot()
        val sections = mutableListOf<Pair<MutableList<Pair<Double, Double>>, Int>>()
        for ((a, b) in route.points.zipWithNext()) {
            val ratio = ratio(cells, (a.first + b.first) / 2, (a.second + b.second) / 2, slot) ?: 100
            val level = if (ratio < 40) 2 else if (ratio < 60) 1 else 0
            val last = sections.lastOrNull()
            if (level == 0) continue
            if (last != null && last.second == level && last.first.last() == a) last.first += b
            else sections += mutableListOf(a, b) to level
        }
        return sections
    }

    private const val BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz"

    /** 6 karakterlik geohash. */
    fun geohash(lat: Double, lon: Double, length: Int = 6): String {
        var latRange = -90.0 to 90.0
        var lonRange = -180.0 to 180.0
        val out = StringBuilder()
        var bits = 0
        var value = 0
        var even = true
        while (out.length < length) {
            if (even) {
                val mid = (lonRange.first + lonRange.second) / 2
                value = value shl 1
                if (lon >= mid) { value = value or 1; lonRange = mid to lonRange.second } else lonRange = lonRange.first to mid
            } else {
                val mid = (latRange.first + latRange.second) / 2
                value = value shl 1
                if (lat >= mid) { value = value or 1; latRange = mid to latRange.second } else latRange = latRange.first to mid
            }
            even = !even
            if (++bits == 5) {
                out.append(BASE32[value])
                bits = 0
                value = 0
            }
        }
        return out.toString()
    }
}
