package com.musafirat.yolarkadasi.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.filled.School
import androidx.compose.material3.Surface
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
import com.musafirat.yolarkadasi.nav.HazardMonitor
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
 * Hız göstergesi: solda hız sınırı levhası (beyaz daire, kırmızı halka), sağda anlık hız.
 * Sınır aşılınca arka plan kırmızı olur. Tahmini sınırda halka kesik çizgilidir.
 * Sınır bilinmiyorsa yalnızca anlık hız görünür.
 */
@Composable
fun SpeedBadge(modifier: Modifier = Modifier) {
    val limit = SpeedMonitor.limitKmh
    val estimate = SpeedMonitor.limitIsEstimate
    val over = SpeedMonitor.isOverLimit
    val red = Color(0xFFD32F2F)
    val textColor = if (over) Color.White else MaterialTheme.colorScheme.onSurface
    Row(
        modifier.shadow(2.dp, CircleShape)
            .background(if (over) red else MaterialTheme.colorScheme.surface, CircleShape)
            .padding(4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (limit != null) {
            Box(
                Modifier.size(46.dp).background(Color.White, CircleShape).drawBehind {
                    val width = 5.dp.toPx()
                    drawCircle(red, radius = (size.minDimension - width) / 2, style = Stroke(
                        width, pathEffect = if (estimate) PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.dp.toPx())) else null,
                    ))
                },
                contentAlignment = Alignment.Center,
            ) { Text("$limit", color = Color.Black, fontWeight = FontWeight.Bold, fontSize = 17.sp) }
        }
        Column(
            Modifier.padding(start = if (limit == null) 10.dp else 0.dp, end = 10.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text("${SpeedMonitor.speedKmh}", fontWeight = FontWeight.Bold, fontSize = 22.sp, lineHeight = 24.sp, color = textColor)
            Text("km/s", fontSize = 10.sp, lineHeight = 12.sp, color = textColor)
        }
    }
}

/** Yönlendirme ekranının üstünde birkaç saniye görünen "Okul bölgesi" / "Yaya geçidi" uyarısı. */
@Composable
fun HazardBanner(modifier: Modifier = Modifier) {
    val current = HazardMonitor.alert
    // Kapanırken içerik boşalmasın diye son uyarı hatırlanır.
    val last = remember { arrayOfNulls<HazardMonitor.Alert>(1) }
    if (current != null) last[0] = current
    AnimatedVisibility(current != null, modifier, enter = slideInVertically() + fadeIn(), exit = slideOutVertically() + fadeOut()) {
        val alert = last[0] ?: return@AnimatedVisibility
        Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
            shape = RoundedCornerShape(14.dp), shadowElevation = 6.dp) {
            Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(
                    Modifier.size(44.dp).background(Color(0xFFFFD600), RoundedCornerShape(8.dp))
                        .border(3.dp, Color(0xFFD32F2F), RoundedCornerShape(8.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(if (alert.kind == HazardMonitor.Kind.School) Icons.Filled.School else Icons.AutoMirrored.Filled.DirectionsWalk,
                        null, tint = Color.Black)
                }
                Spacer(Modifier.width(12.dp))
                Column {
                    Text(alert.kind.title, fontWeight = FontWeight.Bold, fontSize = 20.sp)
                    if (alert.distance >= 20) {
                        Text("${alert.distance} m ileride", style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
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
