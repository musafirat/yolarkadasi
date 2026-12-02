package com.musafirat.yolarkadasi.net

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

object Http {
    /** Ücretsiz OpenStreetMap servisleri istemcinin kendini tanıtmasını ister. */
    private const val USER_AGENT = "YolArkadasi-Android/1.0"

    suspend fun getJson(url: String): JSONObject = withContext(Dispatchers.IO) {
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 10_000
            connection.readTimeout = 15_000
            connection.setRequestProperty("User-Agent", USER_AGENT)
            connection.setRequestProperty("Accept-Language", "tr")
            val code = connection.responseCode
            val stream = if (code in 200..299) connection.inputStream else connection.errorStream
            val body = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (code !in 200..299) throw HttpException(code, body)
            JSONObject(body)
        } finally {
            connection.disconnect()
        }
    }
}

class HttpException(val code: Int, body: String) : Exception("HTTP $code: ${body.take(200)}")
