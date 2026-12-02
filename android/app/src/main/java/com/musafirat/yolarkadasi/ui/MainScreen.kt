package com.musafirat.yolarkadasi.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DirectionsCar
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SmallFloatingActionButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.map.OfflineMaps
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.net.PlaceSearch
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import org.maplibre.android.maps.MapLibreMap

private enum class Screen { Map, Menu, Offline, PickRegion }

@Composable
fun MainScreen() {
    val nav = NavigationManager
    val scope = rememberCoroutineScope()
    var followRequest by remember { mutableIntStateOf(0) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var selected by remember { mutableStateOf<Place?>(null) }
    var screen by remember { mutableStateOf(Screen.Map) }
    var mapRef by remember { mutableStateOf<MapLibreMap?>(null) }
    BackHandler(enabled = screen != Screen.Map) {
        screen = if (screen == Screen.Offline) Screen.Menu else if (screen == Screen.PickRegion) Screen.Offline else Screen.Map
    }

    // Yönlendirme sürerken ekran kapanmasın.
    val view = LocalView.current
    LaunchedEffect(nav.isNavigating) { view.keepScreenOn = nav.isNavigating }

    fun preview(place: Place, walking: Boolean) {
        selected = place
        loading = true
        error = null
        scope.launch {
            try {
                nav.preview(place, walking)
            } catch (e: Exception) {
                error = if (nav.location == null) "Konum bekleniyor. Konum iznini ve GPS'i kontrol et."
                else "Rota bulunamadı. İnternet bağlantını kontrol et."
            } finally {
                loading = false
            }
        }
    }

    val bottomPanelPx = with(LocalDensity.current) { 220.dp.roundToPx() }

    Box(Modifier.fillMaxSize()) {
        MapLayer(
            location = nav.location,
            route = nav.route,
            alternatives = nav.alternatives,
            destination = nav.destination,
            isNavigating = nav.isNavigating,
            followRequest = followRequest,
            bottomPaddingPx = bottomPanelPx,
            modifier = Modifier.fillMaxSize(),
            onMap = { mapRef = it },
        )

        if (screen == Screen.PickRegion) {
            RegionPicker(
                map = mapRef,
                onDone = { screen = Screen.Offline },
                modifier = Modifier.align(Alignment.BottomCenter),
            )
            return@Box
        }

        if (nav.isNavigating) {
            ManeuverBanner(Modifier.align(Alignment.TopCenter))
        } else if (nav.route == null) {
            SearchBox(onPick = { preview(it, walking = false) }, onMenu = { screen = Screen.Menu },
                Modifier.align(Alignment.TopCenter))
        }

        Column(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth(),
            horizontalAlignment = Alignment.End,
        ) {
            SmallFloatingActionButton(
                onClick = { followRequest++ },
                modifier = Modifier.padding(end = 16.dp, bottom = 12.dp),
                containerColor = MaterialTheme.colorScheme.surface,
            ) { Icon(Icons.Filled.MyLocation, "Konumuma dön") }

            when {
                nav.isNavigating -> NavigationBar(onEnd = { nav.end() })
                nav.route != null -> PreviewPanel(
                    onMode = { walking -> nav.destination?.let { preview(it, walking) } },
                    onStart = { nav.start(); followRequest = 0 },
                    onClose = { nav.end(); selected = null; followRequest++ },
                )
                loading || error != null -> StatusPanel(
                    title = selected?.name.orEmpty(),
                    loading = loading,
                    error = error,
                    onClose = { error = null; selected = null },
                )
            }
        }

        when (screen) {
            Screen.Menu -> MenuScreen(onBack = { screen = Screen.Map }, onOffline = { screen = Screen.Offline })
            Screen.Offline -> OfflineScreen(onBack = { screen = Screen.Menu }, onAdd = { screen = Screen.PickRegion })
            else -> Unit
        }
    }
}

/** Haritada görünen alanı çevrimdışı bölge olarak indirir. */
@Composable
private fun RegionPicker(map: MapLibreMap?, onDone: () -> Unit, modifier: Modifier = Modifier) {
    var name by remember { mutableStateOf("") }
    var message by remember { mutableStateOf<String?>(null) }
    Column(modifier.fillMaxWidth()) {
        BottomCard {
            Text("Haritayı kaydırıp yakınlaştırarak indirmek istediğin alanı ekrana sığdır.",
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            OutlinedTextField(
                value = name,
                onValueChange = { name = it },
                label = { Text("Bölge adı (ör. İstanbul Avrupa)") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
            )
            message?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = onDone, colors = ButtonDefaults.outlinedButtonColors(),
                    modifier = Modifier.weight(1f)) { Text("Vazgeç") }
                Button(
                    onClick = {
                        val bounds = map?.projection?.visibleRegion?.latLngBounds ?: return@Button
                        if (OfflineMaps.tileCount(bounds) > OfflineMaps.MAX_TILES) {
                            message = "Alan çok büyük. Biraz yakınlaştır ya da şehir şehir indir."
                        } else {
                            OfflineMaps.download(name.ifBlank { "Bölge" }, bounds)
                            onDone()
                        }
                    },
                    modifier = Modifier.weight(1f),
                ) { Text("İndir") }
            }
        }
    }
}

@Composable
private fun SearchBox(onPick: (Place) -> Unit, onMenu: () -> Unit, modifier: Modifier = Modifier) {
    var query by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<Place>>(emptyList()) }
    val focus = LocalFocusManager.current

    LaunchedEffect(query) {
        if (query.trim().length < 3) {
            results = emptyList()
            return@LaunchedEffect
        }
        delay(350) // yazarken her harfte istek atma
        val here = NavigationManager.location
        results = try {
            PlaceSearch.search(query.trim(), here?.latitude, here?.longitude)
        } catch (_: Exception) {
            emptyList()
        }
    }

    Column(modifier.statusBarsPadding().padding(12.dp).fillMaxWidth()) {
        Surface(shape = RoundedCornerShape(16.dp), shadowElevation = 4.dp) {
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                modifier = Modifier.fillMaxWidth(),
                placeholder = { Text("Nereye gidiyoruz?") },
                leadingIcon = { Icon(Icons.Filled.Search, null) },
                trailingIcon = {
                    if (query.isNotEmpty()) IconButton(onClick = { query = "" }) { Icon(Icons.Filled.Close, "Temizle") }
                    else IconButton(onClick = onMenu) { Icon(Icons.Filled.Menu, "Menü") }
                },
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
            )
        }
        if (results.isNotEmpty()) {
            Card(Modifier.padding(top = 8.dp).fillMaxWidth().heightIn(max = 360.dp)) {
                LazyColumn {
                    items(results) { place ->
                        Column(
                            Modifier.fillMaxWidth().clickable {
                                focus.clearFocus()
                                results = emptyList()
                                query = ""
                                onPick(place)
                            }.padding(horizontal = 16.dp, vertical = 12.dp)
                        ) {
                            Text(place.name, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            if (place.subtitle.isNotBlank()) {
                                Text(place.subtitle, style = MaterialTheme.typography.bodySmall, maxLines = 1,
                                    overflow = TextOverflow.Ellipsis, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                        HorizontalDivider()
                    }
                }
            }
        }
    }
}

@Composable
private fun PreviewPanel(onMode: (Boolean) -> Unit, onStart: () -> Unit, onClose: () -> Unit) {
    val nav = NavigationManager
    val route = nav.route ?: return
    BottomCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(nav.destination?.name.orEmpty(), style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    "${Geo.duration(route.duration)} · ${Geo.short(route.distance)} · Varış ${clock(nav.eta)}",
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            IconButton(onClick = onClose) { Icon(Icons.Filled.Close, "Kapat") }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(vertical = 8.dp)) {
            FilterChip(selected = !nav.isWalking, onClick = { if (nav.isWalking) onMode(false) },
                label = { Text("Araç") }, leadingIcon = { Icon(Icons.Filled.DirectionsCar, null, Modifier.size(18.dp)) })
            FilterChip(selected = nav.isWalking, onClick = { if (!nav.isWalking) onMode(true) },
                label = { Text("Yürüyüş") },
                leadingIcon = { Icon(Icons.AutoMirrored.Filled.DirectionsWalk, null, Modifier.size(18.dp)) })
        }
        if (nav.alternatives.size > 1) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(bottom = 8.dp)) {
                nav.alternatives.forEachIndexed { i, option ->
                    FilterChip(selected = option == route, onClick = { nav.select(option) },
                        label = { Text(if (i == 0) "Önerilen · ${Geo.duration(option.duration)}" else Geo.duration(option.duration)) })
                }
            }
        }
        Button(
            onClick = onStart,
            modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp),
            shape = RoundedCornerShape(16.dp),
        ) {
            Icon(Icons.Filled.Navigation, null)
            Spacer(Modifier.width(8.dp))
            Text("Başlat", fontSize = 18.sp, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun StatusPanel(title: String, loading: Boolean, error: String?, onClose: () -> Unit) {
    BottomCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (loading) CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 3.dp)
            Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                Text(title, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(error ?: "Rota hesaplanıyor…", color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (!loading) IconButton(onClick = onClose) { Icon(Icons.Filled.Close, "Kapat") }
        }
    }
}

@Composable
private fun ManeuverBanner(modifier: Modifier = Modifier) {
    val nav = NavigationManager
    val step = nav.upcomingStep ?: return
    Surface(
        modifier = modifier.fillMaxWidth(),
        color = Brand.Navy,
        contentColor = Color.White,
        shadowElevation = 6.dp,
    ) {
        Column(Modifier.statusBarsPadding().padding(horizontal = 20.dp, vertical = 14.dp)) {
            Text(Geo.short(nav.distanceToManeuver), fontSize = 32.sp, fontWeight = FontWeight.Bold, color = Brand.Cyan)
            Text(step.instruction, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, maxLines = 3)
        }
    }
}

@Composable
private fun NavigationBar(onEnd: () -> Unit) {
    val nav = NavigationManager
    BottomCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(clock(nav.eta), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
                Text("${Geo.short(nav.remainingDistance)} · ${nav.destination?.name.orEmpty()}",
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Button(
                onClick = onEnd,
                colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error),
                shape = RoundedCornerShape(16.dp),
                modifier = Modifier.heightIn(min = 52.dp),
            ) { Text("Bitir", fontSize = 17.sp, fontWeight = FontWeight.Bold) }
        }
    }
}

@Composable
private fun BottomCard(content: @Composable () -> Unit) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
        shadowElevation = 8.dp,
    ) {
        Column(Modifier.navigationBarsPadding().padding(16.dp)) { content() }
    }
}

private fun clock(epochMs: Long?): String =
    epochMs?.let { SimpleDateFormat("HH:mm", Locale("tr", "TR")).format(Date(it)) } ?: "--:--"
