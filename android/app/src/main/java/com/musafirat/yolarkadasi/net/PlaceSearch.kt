package com.musafirat.yolarkadasi.net

import com.musafirat.yolarkadasi.Place
import java.net.URLEncoder

/** Photon (OpenStreetMap verisi, anahtarsız) ile yer arama. Sonuçlar konuma yakınlığa göre sıralanır. */
object PlaceSearch {
    suspend fun search(query: String, nearLat: Double?, nearLon: Double?): List<Place> {
        val q = URLEncoder.encode(query, "UTF-8")
        val near = if (nearLat != null && nearLon != null) "&lat=$nearLat&lon=$nearLon" else ""
        val query = "?q=$q&limit=10$near"
        // Kendi sunucum açıksa önce o; ulaşılamazsa genel sunucu.
        val json = OwnServer.base?.let { runCatching { Http.getJson("$it/photon/api$query") }.getOrNull() }
            ?: Http.getJson("https://photon.komoot.io/api/$query")
        val features = json.getJSONArray("features")
        return (0 until features.length()).mapNotNull { i ->
            val feature = features.getJSONObject(i)
            val props = feature.getJSONObject("properties")
            val coords = feature.getJSONObject("geometry").getJSONArray("coordinates")
            val street = listOfNotNull(props.optString("street").ifBlank { null },
                props.optString("housenumber").ifBlank { null }).joinToString(" ")
            val name = props.optString("name").ifBlank { street }.ifBlank { return@mapNotNull null }
            val subtitle = listOf(
                street.takeIf { it != name },
                props.optString("district"),
                props.optString("city"),
                props.optString("state"),
            ).filter { !it.isNullOrBlank() }.distinct().joinToString(", ")
            Place(name, subtitle, coords.getDouble(1), coords.getDouble(0))
        }
    }
}
