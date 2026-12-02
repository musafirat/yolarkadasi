package com.musafirat.yolarkadasi.net

import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.nav.Geo
import java.util.Calendar

/** "Gezi modu": havaya göre açık ya da kapalı alan önerileri, yalnızca yakın çevreden (başka şehir yok). */
object Outing {
    data class Weather(val temperature: Double, val goodForOutdoors: Boolean, val description: String)

    enum class Kind(val title: String) { Tour("Gezi"), Breakfast("Kahvaltı"), Dinner("Akşam yemeği") }

    enum class Range(val title: String, val min: Double, val max: Double) {
        Near("Yakın", 0.0, 15_000.0),
        Far("Uzak", 15_000.0, 100_000.0),
    }

    /** Sabah kahvaltı, akşam yemek; diğer saatlerde gezi. */
    fun kindForNow(available: List<Kind>): Kind {
        val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        if (hour in 6..10 && Kind.Breakfast in available) return Kind.Breakfast
        if (hour in 17..22 && Kind.Dinner in available) return Kind.Dinner
        return Kind.Tour
    }

    /** Open-Meteo (ücretsiz, anahtar gerekmez). */
    suspend fun weather(lat: Double, lon: Double): Weather? = runCatching {
        val json = Http.getJson("https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,weather_code")
        val current = json.getJSONObject("current")
        val code = current.getInt("weather_code")
        val temperature = current.getDouble("temperature_2m")
        // WMO kodları: 0-2 açık/az bulutlu, 3 kapalı, 45+ sis, yağmur, kar, fırtına.
        val description = when (code) {
            0 -> "Güneşli"
            1, 2 -> "Parçalı bulutlu"
            3 -> "Kapalı"
            45, 48 -> "Sisli"
            in 71..77, 85, 86 -> "Karlı"
            in 95..99 -> "Fırtınalı"
            else -> "Yağmurlu"
        }
        Weather(temperature, code <= 2 && temperature >= 10, description)
    }.getOrNull()

    suspend fun suggestions(lat: Double, lon: Double, range: Range, kind: Kind, outdoors: Boolean): List<Pair<Place, Double>> {
        val filters = when (kind) {
            Kind.Breakfast -> listOf("""nwr[amenity=cafe][name]""", """nwr[shop=bakery][name]""",
                """nwr[amenity=restaurant][name~"kahvalt",i]""")
            Kind.Dinner -> listOf("""nwr[amenity=restaurant][name]""")
            Kind.Tour -> if (outdoors) listOf(
                """nwr[leisure~"^(park|nature_reserve|garden|marina)$"][name]""",
                """nwr[natural=beach][name]""",
                """nwr[tourism~"^(viewpoint|picnic_site|zoo|theme_park)$"][name]""",
            ) else listOf(
                """nwr[tourism~"^(museum|aquarium|gallery)$"][name]""",
                """nwr[amenity=cinema][name]""",
                """nwr[shop=mall][name]""",
            )
        }
        val radius = range.max.toInt()
        val query = "[out:json][timeout:25];(" + filters.joinToString("") { "$it(around:$radius,$lat,$lon);" } + ");out center tags 300;"
        val seen = mutableListOf<Place>()
        Overpass.query(query).forEach { e ->
            val name = e.tags["name"] ?: return@forEach
            val distance = Geo.distance(lat, lon, e.lat, e.lon)
            // Küçük parklar ve isimsiz yerler öneriyi kirletmesin: uzak aralıkta yalnızca bilinen yerler.
            if (distance < range.min || distance > range.max) return@forEach
            if (range == Range.Far && kind == Kind.Tour && e.tags["wikidata"] == null && e.tags["tourism"] == null) return@forEach
            if (seen.any { Geo.distance(it.latitude, it.longitude, e.lat, e.lon) < 200 }) return@forEach
            val subtitle = listOfNotNull(e.tags["cuisine"], e.tags["addr:district"] ?: e.tags["addr:city"]).joinToString(" · ")
            seen += Place(name, subtitle, e.lat, e.lon)
        }
        // Her seferinde biraz farklı öneriler: karıştır, 10 tane al, yakından uzağa sırala.
        return seen.shuffled().take(10)
            .map { it to Geo.distance(lat, lon, it.latitude, it.longitude) }
            .sortedBy { it.second }
    }
}
