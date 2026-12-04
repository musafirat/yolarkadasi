package com.musafirat.yolarkadasi.net

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.nav.NavigationManager
import java.util.Locale

/**
 * Rotayı bağlantıyla paylaşma. Bağlantı kendi sunucundaki sayfayı açar (server/rota.js); oradaki
 * "Yol Arkadaşı'nda aç" düğmesi `yolarkadasi://rota?...` ile uygulamaya döner. Rota bağlantının içindedir.
 */
object RouteShare {
    data class Shared(val destination: Place, val via: List<Place>, val walking: Boolean)

    /** Bağlantıdan gelen, ekranın önizlemeye alacağı rota. */
    var pending by mutableStateOf<Shared?>(null)

    /** Sunucu adresi yoksa null (paylaş seçeneği gizlenir). */
    fun link(stops: List<Place>, walking: Boolean): String? {
        val base = LiveShare.serverUrl.trim().trimEnd('/')
        val destination = stops.lastOrNull() ?: return null
        if (!base.startsWith("http")) return null
        return "$base/rota?" + query(destination, stops.dropLast(1), walking)
    }

    fun query(destination: Place, via: List<Place>, walking: Boolean) = buildString {
        append("ad=").append(Uri.encode(destination.name))
        append("&hedef=").append(coordinate(destination))
        if (via.isNotEmpty()) append("&ara=").append(via.joinToString(";") { coordinate(it) })
        if (walking) append("&yuru=1")
    }

    fun share(context: Context) {
        val nav = NavigationManager
        val link = link(nav.stops, nav.isWalking) ?: return
        val send = Intent(Intent.ACTION_SEND).setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, "${nav.destination?.name ?: "Rota"}: Yol Arkadaşı ile aç $link")
        context.startActivity(Intent.createChooser(send, "Rotayı paylaş"))
    }

    /** `yolarkadasi://rota?...` bağlantısını okur; geçersizse null. */
    fun parse(uri: Uri): Shared? {
        if (uri.scheme != "yolarkadasi" || uri.host != "rota") return null
        val destination = place(uri.getQueryParameter("hedef"), uri.getQueryParameter("ad") ?: "Hedef") ?: return null
        val via = uri.getQueryParameter("ara").orEmpty().split(';').filter { it.isNotBlank() }
            .mapNotNull { place(it, "Ara nokta") }
        return Shared(destination, via, uri.getQueryParameter("yuru") == "1")
    }

    private fun coordinate(p: Place) = String.format(Locale.US, "%.5f,%.5f", p.latitude, p.longitude)

    private fun place(text: String?, name: String): Place? {
        val parts = text?.split(',') ?: return null
        if (parts.size != 2) return null
        val lat = parts[0].toDoubleOrNull() ?: return null
        val lon = parts[1].toDoubleOrNull() ?: return null
        if (kotlin.math.abs(lat) > 90 || kotlin.math.abs(lon) > 180) return null
        return Place(name, "", lat, lon)
    }
}
