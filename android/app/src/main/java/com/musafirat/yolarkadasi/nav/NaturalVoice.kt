package com.musafirat.yolarkadasi.nav

import android.content.Context
import com.musafirat.yolarkadasi.net.LiveShare
import com.musafirat.yolarkadasi.store.Settings
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest

/** Kendi sunucundaki doğal ses (GET /ses?metin=…) ve telefondaki kopyaları. Adres ve şifre Canlı konum ile ortak. */
class NaturalVoice(context: Context) {
    private val folder = File(context.cacheDir, "dogal-ses")

    private val base: String?
        get() = LiveShare.serverUrl.trim().trimEnd('/').takeIf { it.startsWith("http") }

    val enabled: Boolean get() = Settings.naturalVoice.value && base != null

    fun file(text: String): File {
        val hash = MessageDigest.getInstance("SHA-256").digest(text.toByteArray())
            .joinToString("") { "%02x".format(it) }
        return File(folder, "$hash.wav")
    }

    fun cached(text: String): File? = file(text).takeIf { it.length() > 0 }

    /** Engelleyici; IO iş parçacığında çağrılır. Başarısızsa null. */
    fun download(text: String): File? {
        val root = base ?: return null
        return try {
            val url = URL("$root/ses?metin=" + URLEncoder.encode(text, "UTF-8").replace("+", "%20"))
            val connection = url.openConnection() as HttpURLConnection
            try {
                connection.connectTimeout = 10_000
                connection.readTimeout = 15_000
                LiveShare.token.takeIf { it.isNotBlank() }?.let {
                    connection.setRequestProperty("Authorization", "Bearer $it")
                }
                if (connection.responseCode != 200) return null
                val bytes = connection.inputStream.use { it.readBytes() }
                if (bytes.isEmpty()) return null
                folder.mkdirs()
                val target = file(text)
                val tmp = File(folder, target.name + ".tmp")
                tmp.writeBytes(bytes)
                if (!tmp.renameTo(target)) return null
                target
            } finally {
                connection.disconnect()
            }
        } catch (e: Exception) {
            null
        }
    }

    companion object {
        fun normalize(text: String): String = text.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")
    }
}
