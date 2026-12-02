package com.musafirat.yolarkadasi.ui

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.store.SavedRoutes
import com.musafirat.yolarkadasi.store.Trips
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private val dateFormat get() = SimpleDateFormat("d MMM yyyy HH:mm", Locale("tr", "TR"))

@Composable
fun HistoryScreen(onBack: () -> Unit) {
    Page("Yolculuk geçmişi", onBack) {
        Text(
            "${Trips.trips.size} yolculuk · ${Geo.short(Trips.totalDistance)} · ${Geo.duration(Trips.totalDuration)}",
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
        )
        if (Trips.trips.isEmpty()) {
            Text("Yönlendirmeyle yaptığın yolculuklar burada görünür.", modifier = Modifier.padding(20.dp),
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        LazyColumn {
            items(Trips.trips) { trip ->
                Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(trip.destination, fontWeight = FontWeight.SemiBold)
                        Text(dateFormat.format(Date(trip.date)), style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text(
                            "${Geo.short(trip.distance)} · ${Geo.duration(trip.duration)}" +
                                if (trip.walking) " · yürüyüş" else " · ort. ${trip.averageSpeedKmh} · en yüksek ${trip.maxSpeedKmh} km/s",
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                    IconButton(onClick = { Trips.delete(trip) }) { Icon(Icons.Filled.Delete, "Sil") }
                }
                HorizontalDivider()
            }
        }
    }
}

@Composable
fun SavedRoutesScreen(onBack: () -> Unit, onStart: () -> Unit) {
    Page("Kayıtlı rotalar", onBack) {
        Text(
            "Kayıtlı rotalar internet olmadan da sesli yönlendirmeyle sürülebilir. Haritanın görünmesi için " +
                "bölgeyi Çevrimdışı haritalar'dan indir. Başlangıç noktası rotanın başı olmalı.",
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
        )
        if (SavedRoutes.routes.isEmpty()) {
            Text("Rota önizlemesindeki menüden \"Rotayı kaydet\"i seç.", modifier = Modifier.padding(20.dp))
        }
        LazyColumn {
            items(SavedRoutes.routes, key = { it.id }) { saved ->
                Row(
                    Modifier.fillMaxWidth().clickable {
                        NavigationManager.startSaved(saved.route, saved.place)
                        onStart()
                    }.padding(start = 20.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(saved.place.name, fontWeight = FontWeight.SemiBold)
                        Text("${Geo.short(saved.route.distance)} · ${Geo.duration(saved.route.duration)}" +
                            if (saved.route.isWalking) " · yürüyüş" else "",
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    IconButton(onClick = { SavedRoutes.delete(saved) }) { Icon(Icons.Filled.Delete, "Sil") }
                }
                HorizontalDivider()
            }
        }
    }
}

/** Varış saatini ve canlı konumu mesajla paylaşır. */
fun shareEta(context: Context) {
    val nav = NavigationManager
    val here = nav.location
    val eta = nav.eta?.let { SimpleDateFormat("HH:mm", Locale("tr", "TR")).format(Date(it)) }
    val text = buildString {
        append("${nav.destination?.name ?: "Hedefe"} gidiyorum")
        eta?.let { append(", tahmini varış $it") }
        append(".")
        here?.let { append(" Şu an buradayım: https://www.openstreetmap.org/?mlat=${it.latitude}&mlon=${it.longitude}#map=16/${it.latitude}/${it.longitude}") }
    }
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    context.startActivity(Intent.createChooser(send, "Varış saatini paylaş").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}
