package com.musafirat.yolarkadasi.store

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.Place
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Kayıtlı rotalar. Rota çizgisi ve talimatlarıyla birlikte saklanır;
 * internet yokken de sesli yönlendirmeyle sürülebilir (harita için çevrimdışı bölge indirilmiş olmalı).
 */
object SavedRoutes {
    data class Saved(val id: Long, val place: Place, val route: NavRoute, val savedAt: Long)

    var routes by mutableStateOf<List<Saved>>(emptyList())
        private set

    private lateinit var file: File

    fun init(context: Context) {
        file = File(context.filesDir, "saved_routes.json")
        routes = runCatching {
            val array = JSONArray(file.readText())
            (0 until array.length()).map { fromJson(array.getJSONObject(it)) }
        }.getOrDefault(emptyList())
    }

    fun save(place: Place, route: NavRoute) {
        routes = listOf(Saved(System.currentTimeMillis(), place, route, System.currentTimeMillis())) + routes
        write()
    }

    fun delete(saved: Saved) {
        routes = routes.filter { it.id != saved.id }
        write()
    }

    private fun write() {
        runCatching { file.writeText(JSONArray(routes.map { toJson(it) }).toString()) }
    }

    private fun toJson(s: Saved) = JSONObject()
        .put("id", s.id).put("savedAt", s.savedAt)
        .put("name", s.place.name).put("subtitle", s.place.subtitle)
        .put("lat", s.place.latitude).put("lon", s.place.longitude)
        .put("distance", s.route.distance).put("duration", s.route.duration).put("walking", s.route.isWalking)
        .put("steps", JSONArray(s.route.steps.map {
            JSONObject().put("i", it.instruction).put("d", it.distance).put("lat", it.latitude).put("lon", it.longitude).put("t", it.type).put("x", it.roundaboutExit)
        }))
        // Dosya küçük kalsın: koordinatlar 6 basamak, düz dizi.
        .put("points", JSONArray(s.route.points.flatMap { listOf(it.first, it.second) }))

    private fun fromJson(o: JSONObject): Saved {
        val steps = o.getJSONArray("steps").let { a ->
            (0 until a.length()).map { a.getJSONObject(it) }.map {
                NavRoute.Step(it.getString("i"), it.getDouble("d"), it.getDouble("lat"), it.getDouble("lon"), it.optInt("t"), it.optInt("x"))
            }
        }
        val flat = o.getJSONArray("points")
        val points = (0 until flat.length() / 2).map { flat.getDouble(it * 2) to flat.getDouble(it * 2 + 1) }
        return Saved(
            o.getLong("id"),
            Place(o.getString("name"), o.optString("subtitle"), o.getDouble("lat"), o.getDouble("lon")),
            NavRoute(o.getDouble("distance"), o.getDouble("duration"), o.getBoolean("walking"), steps, points),
            o.getLong("savedAt"),
        )
    }
}
