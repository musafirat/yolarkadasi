package com.musafirat.yolarkadasi.net

import com.musafirat.yolarkadasi.NavRoute
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder

/**
 * Valhalla (FOSSGIS'in ücretsiz OpenStreetMap sunucusu) ile rota hesabı.
 * Talimatları doğrudan Türkçe verir.
 */
object Router {
    private const val SERVER = "https://valhalla1.openstreetmap.de/route"

    /**
     * @param points Başlangıç, varsa ara noktalar ve hedef: (enlem, boylam).
     * @param throughVias Ara noktalarda durulmaz, yalnızca oradan geçilir (talimat ve varış anonsu yok).
     * @return İlki önerilen rota olmak üzere seçenekler.
     */
    suspend fun route(
        points: List<Pair<Double, Double>>,
        walking: Boolean,
        alternates: Int = 0,
        avoidTolls: Boolean = false,
        avoidHighways: Boolean = false,
        throughVias: Boolean = false,
    ): List<NavRoute> {
        val request = JSONObject().apply {
            put("locations", JSONArray(points.mapIndexed { i, (lat, lon) ->
                JSONObject().put("lat", lat).put("lon", lon).apply {
                    if (throughVias && i > 0 && i < points.size - 1) put("type", "through")
                }
            }))
            put("costing", if (walking) "pedestrian" else "auto")
            put("directions_options", JSONObject().put("language", "tr-TR").put("units", "kilometers"))
            if (!walking && (avoidTolls || avoidHighways)) {
                val auto = JSONObject()
                if (avoidTolls) auto.put("use_tolls", 0.0)
                if (avoidHighways) auto.put("use_highways", 0.0)
                put("costing_options", JSONObject().put("auto", auto))
            }
            if (alternates > 0 && points.size == 2) put("alternates", alternates)
        }
        val query = "?json=" + URLEncoder.encode(request.toString(), "UTF-8")
        // Kendi sunucum açıksa önce o; ulaşılamazsa genel sunucu.
        val json = OwnServer.base?.let { runCatching { Http.getJson("$it/valhalla/route$query") }.getOrNull() }
            ?: Http.getJson("$SERVER$query")
        val routes = mutableListOf(parseTrip(json.getJSONObject("trip"), walking))
        json.optJSONArray("alternates")?.let { list ->
            for (i in 0 until list.length()) routes += parseTrip(list.getJSONObject(i).getJSONObject("trip"), walking)
        }
        return routes
    }

    private fun parseTrip(trip: JSONObject, walking: Boolean): NavRoute {
        val legs = trip.getJSONArray("legs")
        val points = mutableListOf<Pair<Double, Double>>()
        val steps = mutableListOf<NavRoute.Step>()
        for (l in 0 until legs.length()) {
            val leg = legs.getJSONObject(l)
            val shape = decodePolyline6(leg.getString("shape"))
            val maneuvers = leg.getJSONArray("maneuvers")
            for (m in 0 until maneuvers.length()) {
                val maneuver = maneuvers.getJSONObject(m)
                // Ara noktadaki "varış" ve sonraki bacağın "başlangıç" manevrası yalnızca son bacakta kalsın.
                val type = maneuver.optInt("type")
                val isLastLeg = l == legs.length() - 1
                if (!isLastLeg && type in ARRIVE_TYPES) continue
                if (l > 0 && type in START_TYPES) continue
                val start = shape[maneuver.getInt("begin_shape_index").coerceIn(0, shape.size - 1)]
                steps += NavRoute.Step(
                    instruction = maneuver.getString("instruction"),
                    distance = maneuver.optDouble("length", 0.0) * 1000,
                    latitude = start.first,
                    longitude = start.second,
                    type = type,
                    roundaboutExit = maneuver.optInt("roundabout_exit_count"),
                )
            }
            points += shape
        }
        val summary = trip.getJSONObject("summary")
        return NavRoute(
            distance = summary.getDouble("length") * 1000,
            duration = summary.getDouble("time"),
            isWalking = walking,
            steps = steps,
            points = points,
        )
    }

    private val START_TYPES = setOf(1, 2, 3)
    private val ARRIVE_TYPES = setOf(4, 5, 6)

    /** Valhalla'nın 6 basamak hassasiyetli kodlanmış çizgisini çözer. */
    fun decodePolyline6(encoded: String): List<Pair<Double, Double>> {
        val result = ArrayList<Pair<Double, Double>>()
        var index = 0
        var lat = 0
        var lon = 0
        while (index < encoded.length) {
            var shift = 0
            var value = 0
            var b: Int
            do {
                b = encoded[index++].code - 63
                value = value or ((b and 0x1f) shl shift)
                shift += 5
            } while (b >= 0x20)
            lat += if (value and 1 != 0) (value shr 1).inv() else value shr 1
            shift = 0
            value = 0
            do {
                b = encoded[index++].code - 63
                value = value or ((b and 0x1f) shl shift)
                shift += 5
            } while (b >= 0x20)
            lon += if (value and 1 != 0) (value shr 1).inv() else value shr 1
            result += Pair(lat / 1e6, lon / 1e6)
        }
        return result
    }
}
