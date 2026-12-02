package com.musafirat.yolarkadasi.ui

import android.app.DatePickerDialog
import android.app.TimePickerDialog
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.nav.DepartureScheduler
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.net.Outing
import com.musafirat.yolarkadasi.store.Settings
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

private fun hm(time: Long) = SimpleDateFormat("d MMM HH:mm", Locale("tr", "TR")).format(Date(time))

/** "Şu saatte çıkacağım" ya da "şu saatte orada olmalıyım". */
@Composable
fun DeparturePlanDialog(place: Place, duration: Double, walking: Boolean, onDismiss: () -> Unit) {
    val context = LocalContext.current
    var arriveMode by remember { mutableStateOf(false) }
    var time by remember { mutableLongStateOf(System.currentTimeMillis() + 30 * 60_000) }
    // Varışa göre planlarken 5 dakika pay; trafik verisi olmadığından yoğun saatte ek pay.
    val buffer = 5 * 60.0
    val guess = if (arriveMode) time - ((duration + buffer) * 1000).toLong() else time
    val extra = DepartureScheduler.rushHourExtra(duration, guess)
    val total = duration + extra
    val departure = if (arriveMode) time - ((total + buffer) * 1000).toLong() else time
    val note = if (extra >= 5 * 60) "Bu saatte trafik yoğun olabilir, yaklaşık ${(extra / 60).toInt()} dk pay bıraktım." else null
    val cal = Calendar.getInstance().apply { timeInMillis = time }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(place.name) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(selected = !arriveMode, onClick = { arriveMode = false }, label = { Text("Çıkış saati") })
                    FilterChip(selected = arriveMode, onClick = { arriveMode = true }, label = { Text("Varış saati") })
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = {
                        DatePickerDialog(context, { _, y, m, d ->
                            time = Calendar.getInstance().apply { timeInMillis = time; set(y, m, d) }.timeInMillis
                        }, cal.get(Calendar.YEAR), cal.get(Calendar.MONTH), cal.get(Calendar.DAY_OF_MONTH)).show()
                    }) { Text(SimpleDateFormat("d MMM", Locale("tr", "TR")).format(Date(time))) }
                    OutlinedButton(onClick = {
                        TimePickerDialog(context, { _, h, min ->
                            time = Calendar.getInstance().apply {
                                timeInMillis = time; set(Calendar.HOUR_OF_DAY, h); set(Calendar.MINUTE, min)
                            }.timeInMillis
                        }, cal.get(Calendar.HOUR_OF_DAY), cal.get(Calendar.MINUTE), true).show()
                    }) { Text(SimpleDateFormat("HH:mm", Locale("tr", "TR")).format(Date(time))) }
                }
                if (arriveMode) {
                    Text("Çıkman gereken: ${hm(departure)}", fontWeight = FontWeight.Bold)
                    if (departure < System.currentTimeMillis()) {
                        Text("Bu saate yetişmek için hemen çıkmalısın.", color = MaterialTheme.colorScheme.error)
                    }
                } else {
                    Text("Tahmini varış: ${hm(time + (total * 1000).toLong())}")
                }
                note?.let { Text(it, color = Brand.Bronze) }
                Text("15 dakika önce ve çıkış saatinde haber veririm. Bildirime dokununca yönlendirme başlar.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        confirmButton = {
            TextButton(onClick = {
                DepartureScheduler.schedule(context, place, walking,
                    maxOf(departure, System.currentTimeMillis() + 60_000), note)
                onDismiss()
            }) { Text("Planla") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Vazgeç") } },
    )
}

@Composable
fun OutingScreen(onPick: (Place) -> Unit, onBack: () -> Unit) {
    val here = NavigationManager.location
    val available = listOfNotNull(
        Outing.Kind.Tour,
        Outing.Kind.Breakfast.takeIf { Settings.suggestBreakfast.value },
        Outing.Kind.Dinner.takeIf { Settings.suggestDinner.value },
    )
    var kind by remember { mutableStateOf(Outing.kindForNow(available)) }
    var range by remember { mutableStateOf(Outing.Range.Near) }
    var weather by remember { mutableStateOf<Outing.Weather?>(null) }
    var results by remember { mutableStateOf<List<Pair<Place, Double>>?>(null) }
    var failed by remember { mutableStateOf(false) }
    var reload by remember { mutableStateOf(0) }
    var weatherLoaded by remember { mutableStateOf(false) }

    LaunchedEffect(here != null) {
        here?.let { weather = Outing.weather(it.latitude, it.longitude); weatherLoaded = true }
    }
    LaunchedEffect(kind, range, weatherLoaded, reload) {
        val h = here ?: return@LaunchedEffect
        if (!weatherLoaded) return@LaunchedEffect
        results = null
        failed = false
        results = try {
            Outing.suggestions(h.latitude, h.longitude, range, kind, weather?.goodForOutdoors ?: true)
        } catch (_: Exception) {
            failed = true
            emptyList()
        }
    }

    Page("Gezi modu", onBack) {
        weather?.let {
            Text(
                "${it.description}, ${it.temperature.toInt()}°C · " +
                    if (it.goodForOutdoors) "Açık havada gezmelik bir gün" else "Kapalı alan önerileri",
                fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp),
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(horizontal = 20.dp)) {
            available.forEach { k -> FilterChip(selected = kind == k, onClick = { kind = k }, label = { Text(k.title) }) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(horizontal = 20.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Outing.Range.entries.forEach { r ->
                FilterChip(selected = range == r, onClick = { range = r },
                    label = { Text(if (r == Outing.Range.Near) "Yakın (15 km)" else "Uzak (15-100 km)") })
            }
            TextButton(onClick = { reload++ }) { Text("Yenile") }
        }
        val list = results
        when {
            here == null -> Text("Konum bekleniyor.", modifier = Modifier.padding(20.dp))
            failed -> Text("Öneriler alınamadı. İnternet bağlantını kontrol et.", modifier = Modifier.padding(20.dp))
            list == null -> Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            list.isEmpty() -> Text("Bu aralıkta öneri bulunamadı.", modifier = Modifier.padding(20.dp))
            else -> LazyColumn {
                items(list) { (place, distance) ->
                    Row(Modifier.fillMaxWidth().clickable { onPick(place) }.padding(horizontal = 20.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(place.name, fontWeight = FontWeight.SemiBold)
                            if (place.subtitle.isNotBlank()) Text(place.subtitle, style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Text(Geo.short(distance), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    HorizontalDivider()
                }
            }
        }
    }
}
