package com.musafirat.yolarkadasi.store

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.net.Backup
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

/** Ev, iş, sık kullanılanlar ve son gidilen yerler. Telefonda saklanır. */
object Favorites {
    var home by mutableStateOf<Place?>(null)
        private set
    var work by mutableStateOf<Place?>(null)
        private set
    var favorites by mutableStateOf<List<Place>>(emptyList())
        private set
    var recents by mutableStateOf<List<Place>>(emptyList())
        private set
    /** Varınca "sık kullanılanlara ekleyeyim mi?" diye sorulacak yer. */
    var suggestion by mutableStateOf<Place?>(null)

    private lateinit var prefs: SharedPreferences
    private val visitCounts = mutableMapOf<String, Int>()
    private val declined = mutableSetOf<String>()

    fun init(context: Context) {
        prefs = context.getSharedPreferences("favorites", Context.MODE_PRIVATE)
        home = prefs.getString("home", null)?.let { fromJson(JSONObject(it)) }
        work = prefs.getString("work", null)?.let { fromJson(JSONObject(it)) }
        favorites = list("favorites")
        recents = list("recents")
        prefs.getString("visitCounts", null)?.let { s ->
            val o = JSONObject(s)
            o.keys().forEach { visitCounts[it] = o.getInt(it) }
        }
        declined += prefs.getStringSet("declined", emptySet()).orEmpty()
    }

    private fun same(a: Place, b: Place) = Geo.distance(a.latitude, a.longitude, b.latitude, b.longitude) < 100

    fun isSaved(place: Place) = (listOfNotNull(home, work) + favorites).any { same(it, place) }

    fun addFavorite(place: Place, name: String? = null) {
        if (isSaved(place)) return
        val named = name?.trim()?.takeIf { it.isNotEmpty() }?.let { place.copy(name = it) } ?: place
        favorites = favorites + named
        saveList("favorites", favorites)
        Backup.changed(Backup.Section.Favorites)
    }

    fun removeFavorite(place: Place) {
        favorites = favorites.filter { it != place }
        saveList("favorites", favorites)
        Backup.changed(Backup.Section.Favorites)
    }

    fun saveHome(place: Place?) {
        home = place?.copy(name = "Ev", subtitle = "")
        save("home", home)
        Backup.changed(Backup.Section.Favorites)
    }

    fun saveWork(place: Place?) {
        work = place?.copy(name = "İş", subtitle = "")
        save("work", work)
        Backup.changed(Backup.Section.Favorites)
    }

    /** Yedekten gelen ev, iş ve sık kullanılanlar (değişiklik sayılmaz). */
    fun replaceAll(home: Place?, work: Place?, favorites: List<Place>) {
        this.home = home
        this.work = work
        this.favorites = favorites
        save("home", home)
        save("work", work)
        saveList("favorites", favorites)
    }

    fun addRecent(place: Place) {
        // Aynı yer (100 m içinde) tekrar eklenmesin; en yeni en başta.
        recents = (listOf(place) + recents.filterNot { same(it, place) }).take(10)
        saveList("recents", recents)
    }

    fun clearRecents() {
        recents = emptyList()
        saveList("recents", recents)
    }

    /** Asıl hedefe varıldı. Aynı yere ikinci kez gidiliyorsa ve kayıtlı değilse eklemeyi öner. */
    fun recordArrival(place: Place) {
        val key = key(place)
        val count = (visitCounts[key] ?: 0) + 1
        visitCounts[key] = count
        prefs.edit().putString("visitCounts", JSONObject(visitCounts as Map<*, *>).toString()).apply()
        if (Settings.suggestFavorites.value && count >= 2 && key !in declined && !isSaved(place)) {
            suggestion = place
        }
    }

    fun declineSuggestion(place: Place) {
        declined += key(place)
        prefs.edit().putStringSet("declined", declined.toSet()).apply()
        suggestion = null
    }

    private fun key(place: Place) = String.format(Locale.US, "%.3f,%.3f", place.latitude, place.longitude)

    fun toJson(p: Place): JSONObject = JSONObject()
        .put("name", p.name).put("subtitle", p.subtitle).put("lat", p.latitude).put("lon", p.longitude)
        .apply { p.icon?.let { put("icon", it) } }

    fun fromJson(o: JSONObject) = Place(o.getString("name"), if (o.isNull("subtitle")) "" else o.optString("subtitle"), o.getDouble("lat"),
        o.getDouble("lon"), if (o.isNull("icon")) null else o.optString("icon").ifBlank { null })

    private fun save(key: String, place: Place?) {
        prefs.edit().apply { if (place == null) remove(key) else putString(key, toJson(place).toString()) }.apply()
    }

    private fun saveList(key: String, places: List<Place>) {
        prefs.edit().putString(key, JSONArray(places.map { toJson(it) }).toString()).apply()
    }

    private fun list(key: String): List<Place> {
        val array = JSONArray(prefs.getString(key, "[]"))
        return (0 until array.length()).map { fromJson(array.getJSONObject(it)) }
    }
}
