package com.musafirat.yolarkadasi.net

import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.store.Settings
import java.net.URLEncoder

/**
 * TomTom canlı trafik (ücretsiz geliştirici anahtarıyla, developer.tomtom.com).
 * Anahtar girilmemişse hiçbir istek yapılmaz.
 */
object TomTom {
    val key: String?
        get() = Settings.tomtomKey.value.trim().takeIf { it.isNotEmpty() }

    /** Trafik akışı karoları: yollar serbest akışa göre yeşil / turuncu / kırmızı. */
    fun flowTiles(key: String) =
        "https://api.tomtom.com/traffic/map/4/tile/flow/relative0/{z}/{x}/{y}.png?key=${enc(key)}&tileSize=256"

    /**
     * Araç rotalarının süresini TomTom'un güncel trafikli süresine göre ayarlar.
     * İlk (önerilen) rotanın süresi TomTom'unkiyle aynı olur, diğerleri aynı oranda değişir.
     * Anahtar yoksa ya da istek başarısızsa rotalar olduğu gibi döner.
     */
    suspend fun adjust(points: List<Pair<Double, Double>>, routes: List<NavRoute>): List<NavRoute> {
        val key = key ?: return routes
        val first = routes.firstOrNull()?.takeIf { !it.isWalking && it.duration > 0 } ?: return routes
        val locations = points.joinToString(":") { (lat, lon) -> "$lat,$lon" }
        val seconds = runCatching {
            Http.getJson(
                "https://api.tomtom.com/routing/1/calculateRoute/$locations/json" +
                    "?key=${enc(key)}&traffic=true&travelMode=car&routeType=fastest"
            ).getJSONArray("routes").getJSONObject(0).getJSONObject("summary").getDouble("travelTimeInSeconds")
        }.getOrNull() ?: return routes
        return scale(routes, seconds / first.duration)
    }

    /** Oran makul aralıkta değilse (ör. TomTom bambaşka bir yol bulduysa) dokunulmaz. */
    fun scale(routes: List<NavRoute>, factor: Double): List<NavRoute> =
        if (factor in 0.5..4.0) routes.map { it.copy(duration = it.duration * factor) } else routes

    private fun enc(text: String) = URLEncoder.encode(text, "UTF-8")
}
