package com.musafirat.yolarkadasi.net

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.store.Favorites
import com.musafirat.yolarkadasi.store.Trips
import com.musafirat.yolarkadasi.store.Vehicles
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Favoriler, yolculuk geçmişi, araçlar ve dolum kaydının kendi sunucuda yedeği; aynı yedek kodunu giren
 * iPhone ve Android cihazlar eşitlenir (server/yedek.js). Her bölümde en son değiştiren kazanır;
 * bir cihaz bir koda ilk katıldığında iki taraftaki kayıtlar birleştirilir, hiçbir şey silinmez.
 */
object Backup {
    enum class Section(val key: String) { Favorites("favorites"), Trips("trips"), Vehicles("vehicles") }

    private lateinit var prefs: SharedPreferences
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var pending: Job? = null
    /** Sunucudan gelen veri yazılırken mağazaların "değişti" haberi yok sayılır. */
    private var applying = false

    var enabled by mutableStateOf(false)
        private set
    var code by mutableStateOf("")
        private set
    var lastSync by mutableStateOf(0L)
        private set
    var lastError by mutableStateOf<String?>(null)
        private set
    var syncing by mutableStateOf(false)
        private set

    fun init(context: Context) {
        prefs = context.getSharedPreferences("backup", Context.MODE_PRIVATE)
        enabled = prefs.getBoolean("enabled", false)
        code = prefs.getString("code", "").orEmpty()
        lastSync = prefs.getLong("lastSync", 0L)
    }

    /** Yeni yedek kodu üretir ya da başka cihazın kodunu kullanır, sonra eşitler. */
    fun setUp(joining: String?) {
        val cleaned = joining?.let(::normalize)
        code = if (cleaned.isNullOrEmpty()) makeCode() else cleaned
        enabled = true
        lastError = null
        prefs.edit().putBoolean("enabled", true).putString("code", code).apply()
        syncSoon(0)
    }

    fun turnOff() {
        enabled = false
        pending?.cancel()
        prefs.edit().putBoolean("enabled", false).apply()
    }

    fun normalize(text: String) = text.uppercase().filter { it in 'A'..'Z' || it in '0'..'9' }

    /** Mağazalar kendi verisi değişince çağırır. */
    fun changed(section: Section) {
        if (applying || !::prefs.isInitialized) return
        prefs.edit().putLong("at_${section.key}", System.currentTimeMillis()).apply()
        if (enabled) syncSoon(5_000)
    }

    /** Uygulama açılınca ve değişiklikten birkaç saniye sonra. */
    fun syncSoon(delayMs: Long = 0) {
        if (!enabled || code.isEmpty()) return
        pending?.cancel()
        pending = scope.launch {
            delay(delayMs)
            sync()
        }
    }

    private suspend fun sync() {
        val base = LiveShare.serverUrl.trim().trimEnd('/')
        if (!base.startsWith("http")) {
            lastError = "Önce sunucu adresini yaz."
            return
        }
        syncing = true
        try {
            val joined = prefs.getBoolean("joined_$code", false)
            val body = JSONObject().put("sections", JSONObject().apply {
                for (s in Section.entries) put(s.key, JSONObject().put("updatedAt", stamp(s)).put("data", export(s)))
            })
            val url = "$base/yedek/$code" + if (joined) "" else "?birlestir=1"
            val sections = put(url, body).optJSONObject("sections") ?: JSONObject()
            applying = true
            for (s in Section.entries) {
                val remote = sections.optJSONObject(s.key) ?: continue
                val at = remote.optLong("updatedAt")
                if (!joined || at > stamp(s)) {
                    apply(s, remote.opt("data"))
                    prefs.edit().putLong("at_${s.key}", at).apply()
                }
            }
            lastSync = System.currentTimeMillis()
            lastError = null
            prefs.edit().putBoolean("joined_$code", true).putLong("lastSync", lastSync).apply()
        } catch (e: HttpException) {
            lastError = if (e.code == 401) "Sunucu şifresi (TOKEN) yanlış." else "Sunucu hatası (${e.code})."
        } catch (e: Exception) {
            lastError = "Sunucuya ulaşılamadı."
        } finally {
            applying = false
            syncing = false
        }
    }

    private fun stamp(s: Section) = prefs.getLong("at_${s.key}", 0L)

    // Ortak biçim (iPhone ile aynı): tarihler epoch ms, mesafe metre, süre saniye.
    private fun export(s: Section): Any = when (s) {
        Section.Favorites -> JSONObject()
            .put("home", Favorites.home?.let(Favorites::toJson) ?: JSONObject.NULL)
            .put("work", Favorites.work?.let(Favorites::toJson) ?: JSONObject.NULL)
            .put("favorites", JSONArray(Favorites.favorites.map(Favorites::toJson)))
        Section.Trips -> JSONArray(Trips.trips.map { t ->
            JSONObject().put("date", t.date).put("destination", t.destination).put("distance", t.distance)
                .put("duration", t.duration).put("maxSpeedKmh", t.maxSpeedKmh).put("walking", t.walking)
                .put("origin", t.origin ?: JSONObject.NULL).put("fuelCost", t.fuelCost ?: JSONObject.NULL)
        })
        Section.Vehicles -> JSONObject()
            .put("vehicles", JSONArray(Vehicles.vehicles.map { Vehicles.jsonOf(it).put("fuel", it.fuel.name.lowercase()) }))
            .put("fuelLog", JSONArray(Vehicles.fuelLog.map { Vehicles.jsonOf(it) }))
    }

    private fun apply(s: Section, data: Any?) {
        when (s) {
            Section.Favorites -> {
                val o = data as? JSONObject ?: return
                Favorites.replaceAll(
                    o.optJSONObject("home")?.let(Favorites::fromJson)?.copy(name = "Ev", subtitle = ""),
                    o.optJSONObject("work")?.let(Favorites::fromJson)?.copy(name = "İş", subtitle = ""),
                    o.optJSONArray("favorites").objects().map(Favorites::fromJson),
                )
            }
            Section.Trips -> {
                val list = (data as? JSONArray).objects().map { o ->
                    Trips.Trip(o.getLong("date"), o.getString("destination"), o.getDouble("distance"),
                        o.getDouble("duration"), o.optInt("maxSpeedKmh"), o.optBoolean("walking"),
                        o.optString("origin").takeIf { !o.isNull("origin") && it.isNotBlank() },
                        if (o.isNull("fuelCost")) null else o.getDouble("fuelCost"))
                }
                Trips.replaceAll(list)
            }
            Section.Vehicles -> {
                val o = data as? JSONObject ?: return
                Vehicles.replaceAll(
                    o.optJSONArray("vehicles").objects().map(Vehicles::vehicleOf),
                    o.optJSONArray("fuelLog").objects().map(Vehicles::fuelEntryOf),
                )
            }
        }
    }

    private fun JSONArray?.objects(): List<JSONObject> =
        if (this == null) emptyList() else (0 until length()).mapNotNull { optJSONObject(it) }

    private suspend fun put(url: String, body: JSONObject): JSONObject = withContext(Dispatchers.IO) {
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "PUT"
            connection.connectTimeout = 10_000
            connection.readTimeout = 20_000
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            val token = LiveShare.token.trim()
            if (token.isNotEmpty()) connection.setRequestProperty("Authorization", "Bearer $token")
            connection.outputStream.use { it.write(body.toString().toByteArray()) }
            val status = connection.responseCode
            val text = (if (status in 200..299) connection.inputStream else connection.errorStream)
                ?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (status !in 200..299) throw HttpException(status, text)
            JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    /** Karışmayan harflerle 12 karakter (ör. 7KQ2-M9XA-P4TD gibi okunur). */
    private fun makeCode(): String {
        val alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        val random = java.security.SecureRandom()
        return (1..12).map { alphabet[random.nextInt(alphabet.length)] }.joinToString("")
    }
}
