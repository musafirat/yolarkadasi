package com.musafirat.yolarkadasi.net

import android.content.Context
import android.location.Location
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

/**
 * Trafik, polis ve kaza ihbarları. Kullanıcının kendi sunucusuna gider (Canlı konum ayarındaki adres ve şifre).
 * Sunucu bir ihbarı ancak en az 3 farklı cihaz bildirince gösterir (bkz. server/ihbar.js).
 */
object RoadReports {
    enum class Kind(val key: String, val title: String, val spoken: String) {
        TRAFFIC("trafik", "Trafik", "trafik sıkışıklığı"),
        POLICE("polis", "Polis", "polis kontrolü"),
        ACCIDENT("kaza", "Kaza", "kaza"),
    }

    data class Report(val kind: Kind, val latitude: Double, val longitude: Double, val count: Int) {
        val id: String get() = "${kind.key}-$latitude-$longitude"
    }

    /** En az 3 cihazın onayladığı, çevredeki ihbarlar. */
    var reports by mutableStateOf<List<Report>>(emptyList())
        private set

    private lateinit var deviceId: String
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var lastFetch = 0L
    private var fetching = false
    private val announced = mutableSetOf<String>()

    fun init(context: Context) {
        val prefs = context.getSharedPreferences("roadReports", Context.MODE_PRIVATE)
        deviceId = prefs.getString("device", null) ?: UUID.randomUUID().toString().also {
            prefs.edit().putString("device", it).apply()
        }
    }

    /** Bulunduğun yer için ihbar gönderir. Hata varsa kullanıcıya gösterilecek metni döndürür. */
    suspend fun send(kind: Kind, latitude: Double, longitude: Double): String? {
        val url = url("/ihbar")
            ?: return "İhbar için Menü > Ayarlar > Canlı konum bölümüne kendi sunucunun adresini yaz."
        val body = JSONObject()
            .put("tur", kind.key).put("lat", latitude).put("lon", longitude).put("cihaz", deviceId)
        return try {
            call("POST", url, body.toString())
            lastFetch = 0L
            null
        } catch (e: HttpException) {
            if (e.code == 401) "Sunucu şifresi (token) yanlış." else "İhbar gönderilemedi (${e.code})."
        } catch (_: Exception) {
            "Sunucuya ulaşılamadı."
        }
    }

    /** Yönlendirme sırasında her konumda çağrılır: dakikada bir sunucudan çeker, 500 m'den yakın ihbarı bir kez söyler. */
    fun update(location: Location, say: (String) -> Unit) {
        val now = System.currentTimeMillis()
        if (now - lastFetch > 60_000 && !fetching) {
            lastFetch = now
            fetching = true
            scope.launch {
                try { fetch(location.latitude, location.longitude) } catch (_: Exception) {} finally { fetching = false }
            }
        }
        for (report in reports) {
            if (report.id in announced) continue
            val result = FloatArray(1)
            Location.distanceBetween(location.latitude, location.longitude, report.latitude, report.longitude, result)
            if (result[0] < 500) {
                announced += report.id
                say("Dikkat, ileride ${report.kind.spoken} bildirildi.")
            }
        }
    }

    /** Yönlendirme bitince haritadan kaldır. */
    fun clear() {
        reports = emptyList()
        announced.clear()
        lastFetch = 0L
    }

    private suspend fun fetch(latitude: Double, longitude: Double) {
        val url = url("/ihbar?lat=$latitude&lon=$longitude") ?: return
        val list = JSONObject(call("GET", url, null)).getJSONArray("ihbarlar")
        reports = (0 until list.length()).mapNotNull { i ->
            val item = list.getJSONObject(i)
            val kind = Kind.entries.firstOrNull { it.key == item.optString("tur") } ?: return@mapNotNull null
            Report(kind, item.getDouble("lat"), item.getDouble("lon"), item.optInt("sayi", 3))
        }
    }

    private fun url(path: String): String? {
        val base = LiveShare.serverUrl.trim().trimEnd('/')
        return if (base.startsWith("http")) base + path else null
    }

    private suspend fun call(method: String, url: String, body: String?): String = withContext(Dispatchers.IO) {
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = method
            connection.connectTimeout = 10_000
            connection.readTimeout = 10_000
            if (LiveShare.token.isNotEmpty()) connection.setRequestProperty("Authorization", "Bearer ${LiveShare.token}")
            if (body != null) {
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", "application/json")
                connection.outputStream.use { it.write(body.toByteArray()) }
            }
            val status = connection.responseCode
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream
            val text = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (status !in 200..299) throw HttpException(status, text)
            text
        } finally {
            connection.disconnect()
        }
    }
}
