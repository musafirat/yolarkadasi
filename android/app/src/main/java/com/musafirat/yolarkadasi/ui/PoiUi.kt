package com.musafirat.yolarkadasi.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.EvStation
import androidx.compose.material.icons.filled.LocalGasStation
import androidx.compose.material.icons.filled.LocalParking
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.nav.SpeedMonitor
import com.musafirat.yolarkadasi.net.PoiKind
import com.musafirat.yolarkadasi.net.PoiSearch
import com.musafirat.yolarkadasi.store.Settings

fun PoiKind.icon() = when (this) {
    PoiKind.Fuel -> Icons.Filled.LocalGasStation
    PoiKind.Charging -> Icons.Filled.EvStation
    PoiKind.Parking -> Icons.Filled.LocalParking
    PoiKind.Rest -> Icons.Filled.Restaurant
}

/** "Yol üstü" menüsü: benzinlik, şarj, otopark, mola yeri. */
@Composable
fun RoadsideButton(onKind: (PoiKind) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { open = true }) { Icon(Icons.Filled.LocalGasStation, "Yol üstü") }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            PoiKind.entries.forEach { kind ->
                DropdownMenuItem(
                    text = { Text(kind.title) },
                    leadingIcon = { Icon(kind.icon(), null) },
                    onClick = { open = false; onKind(kind) },
                )
            }
        }
    }
}

@Composable
fun PoiScreen(kind: PoiKind, onPick: (Place) -> Unit, onBack: () -> Unit) {
    val nav = NavigationManager
    var results by remember { mutableStateOf<List<PoiSearch.Result>?>(null) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(kind) {
        val here = nav.location
        if (here == null) { failed = true; return@LaunchedEffect }
        results = try {
            PoiSearch.search(kind, nav.route, nav.destination, here.latitude, here.longitude)
        } catch (_: Exception) {
            failed = true
            null
        }
    }
    val filter = when (kind) {
        PoiKind.Fuel -> Settings.fuelBrands.selected
        PoiKind.Parking -> Settings.parkingOperators.selected
        else -> emptySet()
    }
    Page(kind.title, onBack) {
        if (filter.isNotEmpty()) {
            Text("Sadece: " + filter.sorted().joinToString(", "), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 20.dp))
        }
        val list = results
        when {
            failed -> Text("Aranamadı. İnternet bağlantını kontrol et.", modifier = Modifier.padding(20.dp))
            list == null -> Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator()
            }
            list.isEmpty() -> Text(
                if (filter.isEmpty()) "Yakında sonuç yok." else "Bulunamadı. Ayarlardan seçimi değiştirebilirsin.",
                modifier = Modifier.padding(20.dp),
            )
            else -> LazyColumn {
                items(list) { r ->
                    Row(
                        Modifier.fillMaxWidth().clickable { onPick(r.place) }.padding(horizontal = 20.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(kind.icon(), null, tint = MaterialTheme.colorScheme.primary)
                        Column(Modifier.weight(1f).padding(horizontal = 16.dp)) {
                            Text(r.place.name, fontWeight = FontWeight.SemiBold)
                            if (r.place.subtitle.isNotBlank()) {
                                Text(r.place.subtitle, style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                        Text(Geo.short(r.distance), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    HorizontalDivider()
                }
            }
        }
    }
}

/**
 * Hız göstergesi: hız sınırı levhası gibi beyaz daire, kırmızı halka; içinde anlık hız (sınırı
 * aşınca kırmızı) ve altında küçük yazıyla sınır. Tahmini sınırda halka kesik çizgili ve sınırın
 * önünde "~" olur. Sınır bilinmiyorsa halka gridir.
 */
@Composable
fun SpeedBadge(modifier: Modifier = Modifier) {
    val limit = SpeedMonitor.limitKmh
    val estimate = SpeedMonitor.limitIsEstimate
    val red = Color(0xFFD32F2F)
    Box(
        modifier.size(76.dp).shadow(2.dp, CircleShape).background(Color.White, CircleShape).drawBehind {
            if (limit == null) {
                drawCircle(Color.LightGray, radius = size.minDimension / 2 - 1.dp.toPx(), style = Stroke(2.dp.toPx()))
            } else {
                val width = 7.dp.toPx()
                drawCircle(red, radius = (size.minDimension - width) / 2, style = Stroke(
                    width, pathEffect = if (estimate) PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx())) else null,
                ))
            }
        },
        contentAlignment = Alignment.Center,
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text("${SpeedMonitor.speedKmh}", fontWeight = FontWeight.Bold, fontSize = 22.sp, lineHeight = 24.sp,
                color = if (SpeedMonitor.isOverLimit) red else Color.Black)
            Text(
                when {
                    limit == null -> "km/s"
                    estimate -> "~$limit"
                    else -> "sınır $limit"
                },
                fontSize = 10.sp, lineHeight = 12.sp, fontWeight = FontWeight.SemiBold, color = Color.Black.copy(alpha = 0.6f),
            )
        }
    }
}

/** Marka / işletmeci seçimi: seçili olanlar gösterilir, hiçbiri seçili değilse hepsi. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ChoiceEditor(choice: Settings.Choice, addLabel: String) {
    var newName by remember { mutableStateOf("") }
    Column(Modifier.padding(horizontal = 20.dp)) {
        Text(
            if (choice.selected.isEmpty()) "Hiçbiri seçili değil: hepsi gösterilir." else "Yalnızca seçilenler gösterilir.",
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            choice.all.forEach { name ->
                FilterChip(selected = name in choice.selected, onClick = { choice.toggle(name) }, label = { Text(name) })
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(value = newName, onValueChange = { newName = it }, singleLine = true,
                label = { Text(addLabel) }, modifier = Modifier.weight(1f))
            TextButton(onClick = { choice.add(newName); newName = "" }) { Text("Ekle") }
        }
    }
}
