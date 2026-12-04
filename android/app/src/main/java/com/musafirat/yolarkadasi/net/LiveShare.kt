package com.musafirat.yolarkadasi.net

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.location.Location
import android.os.Build
import androidx.core.content.ContextCompat
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.nav.NavigationManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

/**
 * Eşleşen cihazlarla canlı konum paylaşımı. Konum kullanıcının kendi sunucusu üzerinden gider
 * (bkz. server/README.md). Ayarlardan açılmadıkça hiçbir şey gönderilmez.
 */
object LiveShare {
    data class Peer(
        val id: String,
        val name: String,
        val latitude: Double,
        val longitude: Double,
        /** Navigasyondaysa hedef adı ve tahmini varış (epoch ms). */
        val destination: String?,
        val eta: Long?,
        /** Sunucunun son güncelleme zamanı (epoch ms). */
        val updatedAt: Long,
    )

    /** Konvoy: odadaki birinin herkese önerdiği mola noktası. */
    data class Mola(val latitude: Double, val longitude: Double, val name: String, val by: String?,
                    val memberId: String?, val at: Long) {
        val byText: String get() = if (!by.isNullOrBlank()) "$by önerdi" else "Konvoydan biri önerdi"
        val place: Place get() = Place(name, "", latitude, longitude)
    }

    /** Paylaşım süreleri; null = ben durdurana kadar. */
    val durations = listOf(
        "Sürekli" to null, "1 saat" to 3_600_000L, "3 saat" to 10_800_000L, "8 saat" to 28_800_000L,
    )

    private lateinit var prefs: SharedPreferences
    private lateinit var appContext: Context
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var loop: Job? = null
    private lateinit var memberId: String

    var enabled by mutableStateOf(false)
        private set
    var serverUrl by mutableStateOf("")
        private set
    var token by mutableStateOf("")
        private set
    var name by mutableStateOf("")
        private set

    var code by mutableStateOf<String?>(null)
        private set
    /** Bitiş (epoch ms); null = ben durdurana kadar. */
    var until by mutableStateOf<Long?>(null)
        private set
    var peers by mutableStateOf<List<Peer>>(emptyList())
        private set
    var lastError by mutableStateOf<String?>(null)
        private set
    /** Odanın ortak mola noktası (konvoy). */
    var mola by mutableStateOf<Mola?>(null)
        private set
    /** Başkasının yeni önerdiği, henüz sorulmamış mola: ana ekran "rotaya ekleyeyim mi?" diye sorar. */
    var molaToAsk by mutableStateOf<Mola?>(null)

    val isActive: Boolean get() = code != null

    fun init(context: Context) {
        appContext = context.applicationContext
        prefs = context.getSharedPreferences("liveShare", Context.MODE_PRIVATE)
        enabled = prefs.getBoolean("enabled", false)
        serverUrl = prefs.getString("server", "").orEmpty()
        token = prefs.getString("token", "").orEmpty()
        name = prefs.getString("name", "").orEmpty()
        memberId = prefs.getString("member", null) ?: UUID.randomUUID().toString().also {
            prefs.edit().putString("member", it).apply()
        }
        // Uygulama kapanıp açılınca süresi dolmamış paylaşım devam etsin.
        val saved = prefs.getString("code", null)
        val end = prefs.getLong("until", 0L).takeIf { it > 0 }
        if (enabled && saved != null) {
            if (end == null || end > System.currentTimeMillis()) {
                code = saved
                until = end
                startLoop()
            } else {
                clearSession()
            }
        }
    }

    fun updateEnabled(value: Boolean) {
        enabled = value
        prefs.edit().putBoolean("enabled", value).apply()
        if (!value) stop()
    }

    fun updateServer(url: String) { serverUrl = url; prefs.edit().putString("server", url).apply() }
    fun updateToken(value: String) { token = value; prefs.edit().putString("token", value).apply() }
    fun updateName(value: String) { name = value; prefs.edit().putString("name", value).apply() }

    /** Yeni kod üretir (ya da verilen koda katılır) ve paylaşımı başlatır. */
    fun start(joining: String? = null, durationMs: Long?) {
        val cleaned = joining?.let(::normalize)
        if (!enabled || cleaned?.isEmpty() == true) return
        code = cleaned ?: makeCode()
        until = durationMs?.let { System.currentTimeMillis() + it }
        lastError = null
        peers = emptyList()
        prefs.edit().putString("code", code).putLong("until", until ?: 0L).apply()
        startLoop()
    }

    fun stop() {
        loop?.cancel()
        loop = null
        watchInBackground(false)
        val url = url(member = true)
        if (url != null) scope.launch { runCatching { call("DELETE", url, null) } }
        clearSession()
    }

    private fun clearSession() {
        code = null
        until = null
        peers = emptyList()
        mola = null
        prefs.edit().remove("code").remove("until").apply()
    }

    /** Uygulama kapalıyken de konum gitsin: birkaç dakikada / 200 m'de bir, pil dostu. */
    @SuppressLint("MissingPermission")
    private fun watchInBackground(on: Boolean) {
        val client = LocationServices.getFusedLocationProviderClient(appContext)
        val intent = PendingIntent.getBroadcast(
            appContext, 30, Intent(appContext, LiveShareReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
        )
        if (!on) {
            runCatching { client.removeLocationUpdates(intent) }
            return
        }
        if (ContextCompat.checkSelfPermission(appContext, Manifest.permission.ACCESS_FINE_LOCATION)
            != PackageManager.PERMISSION_GRANTED) return
        val request = LocationRequest.Builder(Priority.PRIORITY_BALANCED_POWER_ACCURACY, 3 * 60_000L)
            .setMinUpdateDistanceMeters(200f)
            .build()
        runCatching { client.requestLocationUpdates(request, intent) }
    }

    /** Uygulama kapalıyken konum gönderebilmek için "Her zaman izin ver" gerekir. */
    fun hasBackgroundPermission(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    /** Arka planda gelen konumu gönderir; `done` iş bitince çağrılır. */
    fun sendFromBackground(location: Location, done: () -> Unit) {
        if (!isActive) return done()
        scope.launch {
            try {
                val end = until
                if (end != null && end <= System.currentTimeMillis()) stop()
                else sync(location, fetchPeers = false)
            } finally {
                done()
            }
        }
    }

    private fun startLoop() {
        watchInBackground(true)
        loop?.cancel()
        loop = scope.launch {
            while (isActive) {
                val end = until
                if (end != null && end <= System.currentTimeMillis()) {
                    stop()
                    return@launch
                }
                sync()
                // Yönlendirmede daha sık, beklerken daha seyrek (pil).
                delay(if (NavigationManager.isNavigating) 4_000 else 10_000)
            }
        }
    }

    private suspend fun sync(override: Location? = null, fetchPeers: Boolean = true) {
        try {
            val nav = NavigationManager
            val location = override ?: nav.location
            val putUrl = url(member = true)
            if (location != null && putUrl != null) {
                val body = JSONObject()
                    .put("lat", location.latitude)
                    .put("lon", location.longitude)
                    .put("name", name)
                if (location.hasBearing()) body.put("course", location.bearing.toDouble())
                until?.let { body.put("until", it / 1000.0) }
                val eta = nav.eta
                if (nav.isNavigating && eta != null) {
                    body.put("eta", eta / 1000.0)
                    nav.destination?.let { body.put("dest", it.name) }
                }
                call("PUT", putUrl, body.toString())
            }
            if (!fetchPeers) return
            val getUrl = url(member = false)
            if (getUrl == null) {
                lastError = "Sunucu adresi geçersiz. Menü > Canlı konum'dan düzelt."
                return
            }
            val reply = call("GET", getUrl, null)
            peers = parsePeers(reply)
            updateMola(parseMola(reply))
            lastError = null
        } catch (e: HttpException) {
            lastError = when (e.code) {
                401 -> "Sunucu şifresi (token) yanlış."
                403 -> "Bu eşleşmede yer kalmadı."
                else -> "Sunucu hata verdi (${e.code})."
            }
        } catch (e: Exception) {
            lastError = "Sunucuya bağlanılamadı."
        }
    }

    private fun updateMola(new: Mola?) {
        mola = new
        if (new == null || new.memberId == memberId || prefs.getLong("molaSeen", 0L) == new.at) return
        prefs.edit().putLong("molaSeen", new.at).apply()
        molaToAsk = new
    }

    /** Konvoydaki herkese mola noktası önerir (öncekinin yerine geçer). */
    fun shareMola(place: Place) {
        val target = molaUrl() ?: return
        scope.launch {
            try {
                val body = JSONObject().put("lat", place.latitude).put("lon", place.longitude)
                    .put("name", place.name).put("by", name).put("uye", memberId)
                call("PUT", target, body.toString())
                sync()
            } catch (e: Exception) {
                lastError = "Mola noktası gönderilemedi."
            }
        }
    }

    fun clearMola() {
        val target = molaUrl() ?: return
        mola = null
        scope.launch { runCatching { call("DELETE", target, null) } }
    }

    private fun molaUrl(): String? = url(member = true)?.substringBeforeLast('/')?.plus("/_mola")

    fun parseMola(json: String): Mola? {
        val m = JSONObject(json).optJSONObject("mola") ?: return null
        return Mola(m.getDouble("lat"), m.getDouble("lon"), m.optString("name").ifBlank { "Mola" },
            m.optString("by").ifBlank { null }, m.optString("uye").ifBlank { null }, m.optLong("at"))
    }

    private fun url(member: Boolean): String? {
        val c = code ?: return null
        val base = serverUrl.trim().trimEnd('/')
        if (!base.startsWith("http")) return null
        return if (member) "$base/r/$c/$memberId" else "$base/r/$c?me=$memberId"
    }

    private suspend fun call(method: String, url: String, body: String?): String = withContext(Dispatchers.IO) {
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = method
            connection.connectTimeout = 10_000
            connection.readTimeout = 10_000
            if (token.isNotEmpty()) connection.setRequestProperty("Authorization", "Bearer $token")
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

    fun parsePeers(json: String): List<Peer> {
        val members = JSONObject(json).optJSONArray("members") ?: return emptyList()
        return (0 until members.length()).map { i ->
            val m = members.getJSONObject(i)
            Peer(
                id = m.optString("id"),
                name = m.optString("name").ifBlank { "Eşleşen cihaz" },
                latitude = m.getDouble("lat"),
                longitude = m.getDouble("lon"),
                destination = m.optString("dest").ifBlank { null },
                eta = if (m.has("eta") && !m.isNull("eta")) (m.getDouble("eta") * 1000).toLong() else null,
                updatedAt = m.optLong("at"),
            )
        }
    }

    /** Karışması kolay harfler (0/O, 1/I) olmadan 6 karakter. */
    fun makeCode(): String {
        val alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        return (1..6).map { alphabet.random() }.joinToString("")
    }

    fun normalize(code: String): String =
        code.uppercase(java.util.Locale.ROOT).filter { it in 'A'..'Z' || it in '0'..'9' }
}

/** Uygulama kapalıyken gelen konum güncellemeleri. */
class LiveShareReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val location = LocationResult.extractResult(intent)?.lastLocation ?: return
        val pending = goAsync()
        LiveShare.sendFromBackground(location) { pending.finish() }
    }
}
