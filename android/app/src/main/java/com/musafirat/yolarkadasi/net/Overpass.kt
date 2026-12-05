package com.musafirat.yolarkadasi.net

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/** OpenStreetMap verisini sorgulamak için Overpass API (ücretsiz, anahtar gerekmez). */
object Overpass {
    data class Element(val lat: Double, val lon: Double, val tags: Map<String, String>)

    suspend fun query(query: String): List<Element> =
        raw(query).mapNotNull { e ->
            val center = e.optJSONObject("center")
            val lat = if (e.has("lat")) e.getDouble("lat") else center?.optDouble("lat") ?: return@mapNotNull null
            val lon = if (e.has("lon")) e.getDouble("lon") else center?.optDouble("lon") ?: return@mapNotNull null
            Element(lat, lon, tagsOf(e))
        }

    /** Yol ve köşe noktaları ("out geom"); geometrisi olmayan sonuçlarda `points` boştur. */
    data class Way(val tags: Map<String, String>, val points: List<Pair<Double, Double>>)

    suspend fun queryWays(query: String): List<Way> = raw(query).map { e ->
        val geometry = e.optJSONArray("geometry")
        val points = if (geometry == null) emptyList() else (0 until geometry.length()).mapNotNull { i ->
            geometry.optJSONObject(i)?.let { it.getDouble("lat") to it.getDouble("lon") }
        }
        Way(tagsOf(e), points)
    }

    private fun tagsOf(e: JSONObject): Map<String, String> {
        val tags = mutableMapOf<String, String>()
        e.optJSONObject("tags")?.let { t -> t.keys().forEach { tags[it] = t.getString(it) } }
        return tags
    }

    private suspend fun raw(query: String): List<JSONObject> = withContext(Dispatchers.IO) {
        val connection = URL("https://overpass-api.de/api/interpreter").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.connectTimeout = 10_000
            connection.readTimeout = 30_000
            connection.setRequestProperty("User-Agent", "YolArkadasi-Android/1.0")
            connection.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
            connection.outputStream.use { it.write(("data=" + URLEncoder.encode(query, "UTF-8")).toByteArray()) }
            if (connection.responseCode !in 200..299) throw HttpException(connection.responseCode, "")
            val json = JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
            val elements = json.getJSONArray("elements")
            (0 until elements.length()).map { elements.getJSONObject(it) }
        } finally {
            connection.disconnect()
        }
    }

    /** Overpass "around" için nokta listesi: "lat,lon,lat,lon…" */
    fun line(points: List<Pair<Double, Double>>) = points.joinToString(",") { "${it.first},${it.second}" }
}
