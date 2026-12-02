package com.musafirat.yolarkadasi.net

import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.store.Settings

/** Yol üstü benzinlik, şarj istasyonu, otopark ve mola yeri (OpenStreetMap, Overpass). */
enum class PoiKind(val title: String, val filter: String) {
    Fuel("Yol üstü benzinlikler", """nwr[amenity=fuel]"""),
    Charging("Yol üstü şarj istasyonları", """nwr[amenity=charging_station]"""),
    Parking("Hedefe yakın otoparklar", """nwr[amenity=parking][access!=private]"""),
    Rest("Yakındaki mola yerleri", """nwr[amenity~"^(restaurant|cafe|fast_food)$"]"""),
}

object PoiSearch {
    data class Result(val place: Place, val distance: Double)

    /**
     * Benzinlik ve şarj: rotanın önümüzdeki kısmı boyunca 1 km içinde. Otopark: hedefin 800 m çevresi.
     * Mola: bulunduğun yerin 3 km çevresi. Ayarlardaki marka/işletmeci seçimine göre süzülür.
     */
    suspend fun search(kind: PoiKind, route: NavRoute?, destination: Place?, lat: Double, lon: Double): List<Result> {
        val around = when (kind) {
            PoiKind.Fuel, PoiKind.Charging -> {
                val points = route?.points?.let { pts ->
                    val ahead = pts.drop(Geo.nearestIndex(lat, lon, pts))
                    Geo.samplePoints(ahead, 2000.0, 60)
                }
                if (points.isNullOrEmpty()) "around:5000,$lat,$lon" else "around:1000,${Overpass.line(points)}"
            }
            PoiKind.Parking -> {
                val target = destination ?: Place("", "", lat, lon)
                "around:800,${target.latitude},${target.longitude}"
            }
            PoiKind.Rest -> "around:3000,$lat,$lon"
        }
        val elements = Overpass.query("[out:json][timeout:25];${kind.filter}($around);out center tags 80;")
        val origin = if (kind == PoiKind.Parking) destination?.let { it.latitude to it.longitude } ?: (lat to lon)
        else lat to lon
        val results = elements.mapNotNull { e ->
            val brand = e.tags["brand"]
            val name = e.tags["name"] ?: brand ?: e.tags["operator"] ?: defaultName(kind)
            val keep = when (kind) {
                PoiKind.Fuel -> Settings.fuelBrands.matches(name, brand, e.tags["operator"])
                PoiKind.Parking -> Settings.parkingOperators.matches(name, e.tags["operator"])
                else -> true
            }
            if (!keep) return@mapNotNull null
            val subtitle = listOfNotNull(
                brand?.takeIf { it != name },
                e.tags["operator"]?.takeIf { it != name && it != brand },
                e.tags["fee"]?.let { if (it == "no") "Ücretsiz" else null },
            ).joinToString(" · ")
            Result(Place(name, subtitle, e.lat, e.lon), Geo.distance(origin.first, origin.second, e.lat, e.lon))
        }
        // Aynı yer birden çok kez çıkabilir (ör. hem nokta hem alan); 50 m'den yakınları tekilleştir.
        val unique = mutableListOf<Result>()
        for (r in results.sortedBy { it.distance }) {
            if (unique.none { Geo.distance(it.place.latitude, it.place.longitude, r.place.latitude, r.place.longitude) < 50 }) {
                unique += r
            }
        }
        return unique.take(40)
    }

    private fun defaultName(kind: PoiKind) = when (kind) {
        PoiKind.Fuel -> "Benzinlik"
        PoiKind.Charging -> "Şarj istasyonu"
        PoiKind.Parking -> "Otopark"
        PoiKind.Rest -> "Mola yeri"
    }
}
