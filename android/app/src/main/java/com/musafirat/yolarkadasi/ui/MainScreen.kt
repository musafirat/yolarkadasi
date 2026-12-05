package com.musafirat.yolarkadasi.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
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
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.Work
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.AssistChip
import androidx.compose.material3.AssistChipDefaults
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.TextButton
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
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
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.R
import com.musafirat.yolarkadasi.map.OfflineMaps
import com.musafirat.yolarkadasi.store.Favorites
import com.musafirat.yolarkadasi.nav.DepartureScheduler
import androidx.compose.material.icons.filled.Explore
import androidx.compose.material.icons.filled.Schedule
import java.util.Calendar
import com.musafirat.yolarkadasi.store.Vehicles
import com.musafirat.yolarkadasi.store.Predictor
import com.musafirat.yolarkadasi.store.SavedRoutes
import com.musafirat.yolarkadasi.QuickActions
import com.musafirat.yolarkadasi.net.LiveShare
import com.musafirat.yolarkadasi.net.RoadReports
import com.musafirat.yolarkadasi.net.RouteShare
import android.widget.Toast
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import com.musafirat.yolarkadasi.net.PoiKind
import com.musafirat.yolarkadasi.nav.SpeedMonitor
import androidx.compose.material.icons.filled.CameraAlt
import com.musafirat.yolarkadasi.store.Settings
import com.musafirat.yolarkadasi.parking.ParkingDetector
import com.musafirat.yolarkadasi.parking.ParkingStore
import androidx.compose.material.icons.filled.LocalParking
import androidx.compose.ui.platform.LocalContext
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.nav.VoiceMode
import androidx.compose.material.icons.automirrored.filled.VolumeDown
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.Warning
import androidx.compose.ui.graphics.vector.ImageVector
import com.musafirat.yolarkadasi.net.PlaceSearch
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import org.maplibre.android.maps.MapLibreMap
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import kotlin.math.roundToInt

private enum class Screen { Map, Menu, Offline, PickRegion, Favorites, Settings, History, SavedRoutes, Vehicles, Outing, LiveShare }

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
    var navSearch by remember { mutableStateOf(false) }
    var waypointCandidate by remember { mutableStateOf<Place?>(null) }
    var saving by remember { mutableStateOf<Place?>(null) }
    var showCar by remember { mutableStateOf(false) }
    var poiKind by remember { mutableStateOf<PoiKind?>(null) }
    var planning by remember { mutableStateOf(false) }
    var cancelPlan by remember { mutableStateOf(false) }
    BackHandler(enabled = poiKind != null) { poiKind = null }
    val context = LocalContext.current
    val enableParking = rememberParkingEnabler()
    val takePhoto = rememberPhotoTaker()
    LaunchedEffect(ParkingStore.requestPhoto) {
        if (ParkingStore.requestPhoto) {
            ParkingStore.requestPhoto = false
            showCar = true
            takePhoto()
        }
    }
    BackHandler(enabled = screen != Screen.Map) {
        screen = when (screen) {
            Screen.Offline, Screen.Favorites, Screen.Settings, Screen.History, Screen.SavedRoutes, Screen.Vehicles, Screen.Outing, Screen.LiveShare -> Screen.Menu
            Screen.PickRegion -> Screen.Offline
            else -> Screen.Map
        }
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

    // Ana ekran aracı / kısayol: "eve git" vb. Konum hazır olunca rotayı başlat.
    // Paylaşılan rota bağlantısı: konum hazır olunca önizlemeye al, "Başlat" kullanıcıda.
    LaunchedEffect(RouteShare.pending, nav.location != null) {
        val shared = RouteShare.pending ?: return@LaunchedEffect
        if (nav.location == null) return@LaunchedEffect
        RouteShare.pending = null
        try {
            nav.preview(shared.destination, shared.walking)
            // Ara nokta hep en başa eklenir; sondan başlayınca sıra korunur.
            shared.via.reversed().forEach { nav.addWaypoint(it) }
        } catch (_: Exception) {
            error = "Paylaşılan rota hesaplanamadı. İnternet bağlantını kontrol et."
        }
    }

    LaunchedEffect(QuickActions.pending, nav.location != null) {
        val target = QuickActions.pending ?: return@LaunchedEffect
        if (nav.location == null) return@LaunchedEffect
        QuickActions.pending = null
        val (place, walking) = QuickActions.resolve(target) ?: run {
            error = if (target == QuickActions.CAR) "Kayıtlı park yeri yok." else "Önce ev / iş adresini kaydet."
            return@LaunchedEffect
        }
        try {
            nav.preview(place, walking)
            nav.start()
        } catch (_: Exception) {
            error = "Rota bulunamadı. İnternet bağlantını kontrol et."
        }
    }

    // Planlı çıkış saati geldi (bildirime dokunuldu ya da uygulama açıkken saat geldi).
    LaunchedEffect(DepartureScheduler.due, nav.location != null) {
        val plan = DepartureScheduler.plan
        val due = DepartureScheduler.due || (plan != null && plan.time <= System.currentTimeMillis())
        if (!due || nav.location == null || nav.isNavigating) return@LaunchedEffect
        val p = DepartureScheduler.take() ?: return@LaunchedEffect
        try {
            nav.preview(p.place, p.walking)
            nav.start()
        } catch (_: Exception) {
            nav.say("Rota hesaplanamadı.")
        }
    }

    // Açılışta: bu saatte sık gidilen yer varsa rotasını hazırla.
    var predicted by remember { mutableStateOf(false) }
    LaunchedEffect(nav.location != null) {
        val here = nav.location ?: return@LaunchedEffect
        if (predicted) return@LaunchedEffect
        predicted = true
        if (!Settings.suggestFrequentRoute.value || nav.route != null || QuickActions.pending != null) return@LaunchedEffect
        Predictor.predict(here.latitude, here.longitude)?.let { preview(it, walking = false) }
    }

    val bottomPanelPx = with(LocalDensity.current) { 220.dp.roundToPx() }

    Box(Modifier.fillMaxSize()) {
        MapLayer(
            location = nav.location,
            route = nav.route,
            alternatives = nav.alternatives,
            destination = nav.destination,
            parkedCar = ParkingStore.parkedCar?.let { it.latitude to it.longitude },
            peers = LiveShare.peers.map { it.latitude to it.longitude },
            reports = RoadReports.reports,
            isNavigating = nav.isNavigating,
            mola = LiveShare.mola?.place,
            dark = isNight(),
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

        if (nav.isNavigating && navSearch) {
            SearchBox(onPick = { navSearch = false; waypointCandidate = it }, onMenu = null,
                Modifier.align(Alignment.TopCenter), autoFocus = true, onDismiss = { navSearch = false })
        } else if (nav.isNavigating) {
            val position = Settings.maneuverArrowPosition.value
            Column(Modifier.align(Alignment.TopCenter).fillMaxWidth()) {
                ManeuverBanner(showIcon = position == "banner")
                val step = nav.upcomingStep
                if (step != null && position != "banner") {
                    Box(Modifier.fillMaxWidth().padding(12.dp), contentAlignment = when (position) {
                        "center" -> Alignment.TopCenter
                        "right" -> Alignment.TopEnd
                        else -> Alignment.TopStart
                    }) { ManeuverCard(step, nav.distanceToManeuver) }
                }
            }
        } else if (nav.route == null) {
            SearchBox(onPick = { preview(it, walking = false) }, onMenu = { screen = Screen.Menu },
                Modifier.align(Alignment.TopCenter),
                onOuting = { screen = Screen.Outing }, onPlan = { cancelPlan = true })
        }

        if (nav.isNavigating && !nav.isWalking && !navSearch) {
            NavSideButtons(Modifier.align(Alignment.CenterEnd))
        }

        Column(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth(),
            horizontalAlignment = Alignment.End,
        ) {
            if (ParkingStore.parkedCar != null && !nav.isNavigating && nav.route == null && !showCar) {
                SmallFloatingActionButton(
                    onClick = { showCar = true },
                    modifier = Modifier.padding(end = 16.dp, bottom = 12.dp),
                    containerColor = Brand.Bronze,
                    contentColor = Color.White,
                ) { Icon(Icons.Filled.LocalParking, "Aracım") }
            }
            if (nav.isNavigating && !nav.isWalking) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.Bottom) {
                    if (Settings.navShowSpeed.value) SpeedBadge()
                    Spacer(Modifier.weight(1f))
                    if (Settings.navShowRadarButton.value) {
                        SmallFloatingActionButton(
                            onClick = {
                                nav.location?.let { SpeedMonitor.addUserCamera(it.latitude, it.longitude) }
                                nav.say("Radar eklendi.")
                            },
                            containerColor = MaterialTheme.colorScheme.surface,
                        ) { Icon(Icons.Filled.CameraAlt, "Radar ekle") }
                    }
                }
            }
            PeerChips(onPeer = { peer ->
                mapRef?.let { m ->
                    m.locationComponent.cameraMode = org.maplibre.android.location.modes.CameraMode.NONE
                    m.easeCamera(org.maplibre.android.camera.CameraUpdateFactory.newLatLngZoom(
                        org.maplibre.android.geometry.LatLng(peer.latitude, peer.longitude), 15.0), 600)
                }
            }, modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp))
            SmallFloatingActionButton(
                onClick = { followRequest++ },
                modifier = Modifier.padding(end = 16.dp, bottom = 12.dp),
                containerColor = MaterialTheme.colorScheme.surface,
            ) { Icon(Icons.Filled.MyLocation, "Konumuma dön") }

            when {
                nav.isNavigating -> NavigationBar(onEnd = { nav.end() }, onSearch = { navSearch = true },
                    onRoadside = { poiKind = it }, onShare = { shareEta(context) })
                showCar && ParkingStore.parkedCar != null && nav.route == null && !loading -> ParkedCarPanel(
                    onWalk = {
                        val car = ParkingStore.parkedCar!!
                        showCar = false
                        preview(Place("Aracın", "", car.latitude, car.longitude), walking = true)
                    },
                    onPhoto = takePhoto,
                    onForget = { ParkingDetector.forget(context); showCar = false },
                    onClose = { showCar = false },
                )
                nav.route != null -> PreviewPanel(
                    onSave = { saving = nav.destination },
                    onRoadside = { poiKind = it },
                    onSaveRoute = {
                        val route = nav.route
                        val place = nav.destination
                        if (route != null && place != null) {
                            SavedRoutes.save(place, route)
                            Toast.makeText(context, "Rota kaydedildi", Toast.LENGTH_SHORT).show()
                        }
                    },
                    onShare = { shareEta(context) },
                    onPlan = { planning = true },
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

        poiKind?.let { kind ->
            PoiScreen(kind, onBack = { poiKind = null }, onPick = { place ->
                poiKind = null
                if (kind == PoiKind.Fuel || kind == PoiKind.Charging) nav.fuelStops += place
                if (nav.isNavigating) {
                    waypointCandidate = place
                } else {
                    scope.launch {
                        try { nav.addWaypoint(place) } catch (_: Exception) { error = "Ara nokta eklenemedi." }
                    }
                }
            })
        }

        when (screen) {
            Screen.Menu -> MenuScreen(
                onBack = { screen = Screen.Map },
                onOffline = { screen = Screen.Offline },
                onFavorites = { screen = Screen.Favorites },
                onSettings = { screen = Screen.Settings },
                onHistory = { screen = Screen.History },
                onVehicles = { screen = Screen.Vehicles },
                onOuting = { screen = Screen.Outing },
                onSavedRoutes = { screen = Screen.SavedRoutes },
                onLiveShare = { screen = Screen.LiveShare },
                onParkHere = {
                    nav.location?.let { ParkingDetector.park(context, it.latitude, it.longitude); showCar = true }
                    screen = Screen.Map
                },
            )
            Screen.LiveShare -> LiveShareScreen(onBack = { screen = Screen.Menu })
            Screen.Favorites -> FavoritesScreen(onBack = { screen = Screen.Menu })
            Screen.Settings -> SettingsScreen(onBack = { screen = Screen.Menu })
            Screen.History -> HistoryScreen(onBack = { screen = Screen.Menu })
            Screen.Vehicles -> VehiclesScreen(onBack = { screen = Screen.Menu })
            Screen.Outing -> OutingScreen(onBack = { screen = Screen.Menu }, onPick = {
                screen = Screen.Map
                preview(it, walking = false)
            })
            Screen.SavedRoutes -> SavedRoutesScreen(onBack = { screen = Screen.Menu }, onStart = { screen = Screen.Map })
            Screen.Offline -> OfflineScreen(onBack = { screen = Screen.Menu }, onAdd = { screen = Screen.PickRegion })
            else -> Unit
        }
    }

    waypointCandidate?.let { place ->
        AlertDialog(
            onDismissRequest = { waypointCandidate = null },
            title = { Text("Ara nokta olarak ekleyeyim mi?") },
            text = { Text("${place.name} rotaya eklenir, sonra ${nav.destination?.name ?: "hedefe"} devam edilir.") },
            confirmButton = {
                TextButton(onClick = {
                    waypointCandidate = null
                    scope.launch {
                        try { nav.addWaypoint(place) } catch (_: Exception) { nav.say("Ara nokta eklenemedi.") }
                    }
                }) { Text("Ara nokta ekle") }
            },
            dismissButton = {
                TextButton(onClick = { waypointCandidate = null; preview(place, nav.isWalking) }) { Text("Yeni hedef yap") }
            },
        )
    }

    // Konvoy: başkası mola noktası önerince sor.
    LiveShare.molaToAsk?.let { mola ->
        AlertDialog(
            onDismissRequest = { LiveShare.molaToAsk = null },
            title = { Text("Konvoy molası") },
            text = { Text("${mola.name} · ${mola.byText}") },
            confirmButton = {
                TextButton(onClick = {
                    LiveShare.molaToAsk = null
                    scope.launch {
                        try {
                            if (nav.route != null) nav.addWaypoint(mola.place) else nav.preview(mola.place, walking = false)
                        } catch (_: Exception) {
                            error = "Mola noktasına rota bulunamadı."
                        }
                    }
                }) { Text("Rotaya ekle") }
            },
            dismissButton = { TextButton(onClick = { LiveShare.molaToAsk = null }) { Text("Kapat") } },
        )
    }

    saving?.let { place -> SavePlaceDialog(place, onDismiss = { saving = null }) }

    if (planning) {
        val place = nav.destination
        val route = nav.route
        if (place != null && route != null) {
            DeparturePlanDialog(place, route.duration, nav.isWalking, onDismiss = {
                planning = false
                if (DepartureScheduler.plan != null) { nav.end(); selected = null }
            })
        } else planning = false
    }

    if (cancelPlan) {
        val plan = DepartureScheduler.plan
        AlertDialog(
            onDismissRequest = { cancelPlan = false },
            title = { Text("Planlı çıkış") },
            text = { Text(plan?.let { "${it.place.name}: ${clock(it.time)}" } ?: "") },
            confirmButton = { TextButton(onClick = { cancelPlan = false }) { Text("Tamam") } },
            dismissButton = { TextButton(onClick = { DepartureScheduler.cancel(context); cancelPlan = false }) { Text("Planı iptal et") } },
        )
    }

    if (nav.suggestBreak) {
        AlertDialog(
            onDismissRequest = { nav.suggestBreak = false },
            title = { Text("Mola zamanı") },
            text = { Text("İki saattir yoldasın. Yakında bir mola yeri bakalım mı?") },
            confirmButton = { TextButton(onClick = { nav.suggestBreak = false; poiKind = PoiKind.Rest }) { Text("Mola yeri bul") } },
            dismissButton = { TextButton(onClick = { nav.suggestBreak = false }) { Text("Sonra") } },
        )
    }

    if (nav.askFuelLog && Vehicles.selected != null) FuelLogDialog(onDismiss = { nav.askFuelLog = false })

    // İlk açılışta bir kez: park hatırlatması izinleri.
    if (!Settings.parkingAsked.value && screen == Screen.Map) {
        AlertDialog(
            onDismissRequest = { Settings.parkingAsked.value = true },
            title = { Text("Park yerini hatırlayayım mı?") },
            text = {
                Text("Araçtan inince park yerini kendiliğinden kaydeder, fotoğraf çekmeni önerir ve araca " +
                    "200 metre kalınca haber verir. Bunun için konum izninde \"Her zaman izin ver\"i seçmen gerekir. " +
                    "Sonra Menü > Ayarlar'dan kapatabilirsin.")
            },
            confirmButton = { TextButton(onClick = enableParking) { Text("Evet") } },
            dismissButton = { TextButton(onClick = { Settings.parkingAsked.value = true }) { Text("Şimdi değil") } },
        )
    }

    Favorites.suggestion?.let { place ->
        var name by remember(place) { mutableStateOf(place.name) }
        AlertDialog(
            onDismissRequest = { Favorites.suggestion = null },
            title = { Text("Sık kullanılanlara ekleyeyim mi?") },
            text = {
                Column {
                    Text("Buraya daha önce de gelmiştin.")
                    OutlinedTextField(value = name, onValueChange = { name = it }, singleLine = true,
                        label = { Text("Ad") }, modifier = Modifier.padding(top = 8.dp))
                }
            },
            confirmButton = {
                TextButton(onClick = { Favorites.addFavorite(place, name); Favorites.suggestion = null }) { Text("Ekle") }
            },
            dismissButton = { TextButton(onClick = { Favorites.declineSuggestion(place) }) { Text("Hayır") } },
        )
    }
}

/** Yeri ev, iş ya da adıyla sık kullanılan olarak kaydeder. */
@Composable
private fun SavePlaceDialog(place: Place, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(place.name) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Kaydet") },
        text = {
            Column {
                OutlinedTextField(value = name, onValueChange = { name = it }, singleLine = true,
                    label = { Text("Ad") }, modifier = Modifier.fillMaxWidth())
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 12.dp)) {
                    FilterChip(selected = false, onClick = { Favorites.saveHome(place); onDismiss() },
                        label = { Text("Ev olarak") }, leadingIcon = { Icon(Icons.Filled.Home, null, Modifier.size(18.dp)) })
                    FilterChip(selected = false, onClick = { Favorites.saveWork(place); onDismiss() },
                        label = { Text("İş olarak") }, leadingIcon = { Icon(Icons.Filled.Work, null, Modifier.size(18.dp)) })
                }
            }
        },
        confirmButton = { TextButton(onClick = { Favorites.addFavorite(place, name); onDismiss() }) { Text("Sık kullanılanlara ekle") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Vazgeç") } },
    )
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
private fun SearchBox(
    onPick: (Place) -> Unit,
    onMenu: (() -> Unit)?,
    modifier: Modifier = Modifier,
    autoFocus: Boolean = false,
    onDismiss: (() -> Unit)? = null,
    onOuting: (() -> Unit)? = null,
    onPlan: (() -> Unit)? = null,
) {
    var query by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<Place>>(emptyList()) }
    var focused by remember { mutableStateOf(false) }
    val focus = LocalFocusManager.current
    val focusRequester = remember { FocusRequester() }
    LaunchedEffect(autoFocus) { if (autoFocus) focusRequester.requestFocus() }

    fun pick(place: Place) {
        focus.clearFocus()
        results = emptyList()
        query = ""
        onPick(place)
    }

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
                modifier = Modifier.fillMaxWidth().focusRequester(focusRequester)
                    .onFocusChanged { focused = it.isFocused },
                placeholder = { Text(if (onMenu == null) "Yol üstünde nereye uğrayalım?" else "Nereye gidiyoruz?") },
                leadingIcon = { Icon(Icons.Filled.Search, null) },
                trailingIcon = {
                    if (query.isNotEmpty()) IconButton(onClick = { query = "" }) { Icon(Icons.Filled.Close, "Temizle") }
                    else if (onDismiss != null) IconButton(onClick = onDismiss) { Icon(Icons.Filled.Close, "Kapat") }
                    else if (onMenu != null) IconButton(onClick = onMenu) { Icon(Icons.Filled.Menu, "Menü") }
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
                            Modifier.fillMaxWidth().clickable { pick(place) }.padding(horizontal = 16.dp, vertical = 12.dp)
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
        } else if (query.isEmpty()) {
            val shortcuts = listOfNotNull(Favorites.home, Favorites.work) + Favorites.favorites
            if (focused) {
                // Arama kutusuna dokununca: kayıtlı yerler ve son gidilenler.
                val quick = shortcuts + Favorites.recents.filterNot { r -> shortcuts.any { it == r } }
                if (quick.isNotEmpty()) {
                    Card(Modifier.padding(top = 8.dp).fillMaxWidth().heightIn(max = 360.dp)) {
                        LazyColumn {
                            items(quick) { place ->
                                Row(
                                    Modifier.fillMaxWidth().clickable { pick(place) }
                                        .padding(horizontal = 16.dp, vertical = 12.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    val icon = when (place) {
                                        Favorites.home -> Icons.Filled.Home
                                        Favorites.work -> Icons.Filled.Work
                                        in Favorites.favorites -> Icons.Filled.Star
                                        else -> Icons.Filled.History
                                    }
                                    Icon(icon, null, tint = MaterialTheme.colorScheme.primary)
                                    Spacer(Modifier.width(12.dp))
                                    Text(place.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                }
                                HorizontalDivider()
                            }
                        }
                    }
                }
            } else if (onMenu != null) {
                // Tek dokunuşla eve / işe; planlı çıkış ve hafta sonu gezi kısayolu.
                val plan = DepartureScheduler.plan
                val weekend = Calendar.getInstance().get(Calendar.DAY_OF_WEEK).let { it == Calendar.SATURDAY || it == Calendar.SUNDAY }
                LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 8.dp)) {
                    if (plan != null && onPlan != null) item {
                        AssistChip(onClick = onPlan, label = { Text("${clock(plan.time)} · ${plan.place.name}", maxLines = 1) },
                            leadingIcon = { Icon(Icons.Filled.Schedule, null, Modifier.size(18.dp)) },
                            colors = AssistChipDefaults.assistChipColors(containerColor = MaterialTheme.colorScheme.surface))
                    }
                    if (weekend && Settings.showWeekendTourButton.value && onOuting != null) item {
                        AssistChip(onClick = onOuting, label = { Text("Bugün gezelim mi?") },
                            leadingIcon = { Icon(Icons.Filled.Explore, null, Modifier.size(18.dp)) },
                            colors = AssistChipDefaults.assistChipColors(containerColor = MaterialTheme.colorScheme.surface))
                    }
                    items(shortcuts) { place ->
                        AssistChip(
                            onClick = { pick(place) },
                            label = { Text(place.name, maxLines = 1) },
                            leadingIcon = {
                                Icon(
                                    when (place) {
                                        Favorites.home -> Icons.Filled.Home
                                        Favorites.work -> Icons.Filled.Work
                                        else -> Icons.Filled.Star
                                    }, null, Modifier.size(18.dp),
                                )
                            },
                            colors = AssistChipDefaults.assistChipColors(containerColor = MaterialTheme.colorScheme.surface),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun PreviewPanel(
    onSave: () -> Unit,
    onRoadside: (PoiKind) -> Unit,
    onSaveRoute: () -> Unit,
    onShare: () -> Unit,
    onPlan: () -> Unit,
    onMode: (Boolean) -> Unit, onStart: () -> Unit, onClose: () -> Unit) {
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
                if (!nav.isWalking) Vehicles.estimate(route.distance)?.let {
                    Text(it.text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            if (!nav.isWalking) RoadsideButton(onRoadside)
            val saved = nav.destination?.let { Favorites.isSaved(it) } == true
            IconButton(onClick = onSave, enabled = !saved) {
                Icon(if (saved) Icons.Filled.Star else Icons.Filled.StarBorder, "Kaydet",
                    tint = if (saved) Brand.Bronze else LocalContentColor.current)
            }
            val context = LocalContext.current
            val canShareRoute = RouteShare.link(nav.stops, nav.isWalking) != null
            OverflowMenu(listOfNotNull("Sonra çık (saat planla)" to onPlan, "Rotayı kaydet" to onSaveRoute,
                ("Rotayı paylaş" to { RouteShare.share(context) }).takeIf { canShareRoute },
                "Varış saatini paylaş" to onShare))
            IconButton(onClick = onClose) { Icon(Icons.Filled.Close, "Kapat") }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(vertical = 8.dp)) {
            FilterChip(selected = !nav.isWalking, onClick = { if (nav.isWalking) onMode(false) },
                label = { Text("Araç") }, leadingIcon = { Icon(Icons.Filled.DirectionsCar, null, Modifier.size(18.dp)) })
            FilterChip(selected = nav.isWalking, onClick = { if (!nav.isWalking) onMode(true) },
                label = { Text("Yürüyüş") },
                leadingIcon = { Icon(Icons.AutoMirrored.Filled.DirectionsWalk, null, Modifier.size(18.dp)) })
        }
        if (nav.alternatives.size > 1 || nav.preferredRoute != null) {
            val preferred = nav.preferredRoute
            // Tercih edilen rota sonradan başa eklenmiş olabilir: "önerilen", sunucunun ilk seçeneğidir.
            val suggested = nav.alternatives.firstOrNull { it.name == null }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.padding(bottom = 8.dp).horizontalScroll(rememberScrollState())) {
                nav.alternatives.forEach { option ->
                    val time = Geo.duration(option.duration)
                    val label = when {
                        option === preferred && suggested != null -> {
                            val extra = ((option.duration - suggested.duration) / 60).roundToInt()
                            if (extra > 0) "Tercih ettiğiniz · $time (+$extra dk)" else "Tercih ettiğiniz · $time"
                        }
                        option === preferred -> "Tercih ettiğiniz · $time"
                        option === suggested -> "Önerilen · $time"
                        else -> time
                    }
                    FilterChip(selected = option == route, onClick = { nav.select(option) }, label = { Text(label) })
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
private fun ManeuverBanner(showIcon: Boolean, modifier: Modifier = Modifier) {
    val nav = NavigationManager
    val step = nav.upcomingStep ?: return
    Surface(
        modifier = modifier.fillMaxWidth(),
        color = Brand.Navy,
        contentColor = Color.White,
        shadowElevation = 6.dp,
    ) {
        Row(Modifier.statusBarsPadding().padding(horizontal = 20.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically) {
            if (showIcon) {
                ManeuverGlyph(step.turn, step.roundaboutExit, Brand.Cyan, Modifier.size(52.dp))
                Spacer(Modifier.width(14.dp))
            }
            Column {
                Text(Geo.short(nav.distanceToManeuver), fontSize = 32.sp, fontWeight = FontWeight.Bold, color = Brand.Cyan)
                Text(step.instruction, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, maxLines = 3)
            }
        }
    }
}

@Composable
private fun NavigationBar(onEnd: () -> Unit, onSearch: () -> Unit, onRoadside: (PoiKind) -> Unit, onShare: () -> Unit) {
    val nav = NavigationManager
    BottomCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(clock(nav.eta) + (nav.remainingTime?.let { " · ${Geo.duration(it)}" } ?: ""),
                    style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
                Text("${Geo.short(nav.remainingDistance)} · ${nav.destination?.name.orEmpty()}",
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (!nav.isWalking && Settings.navShowFuel.value) Vehicles.estimate(nav.remainingDistance)?.let {
                    Text(it.text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            VoiceModeButton()
            if (!nav.isWalking) RoadsideButton(onRoadside)
            OverflowMenu(listOf("Yol üstünde bir yer ara" to onSearch, "Varış saatini paylaş" to onShare))
            Button(
                onClick = onEnd,
                colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error),
                shape = RoundedCornerShape(16.dp),
                modifier = Modifier.heightIn(min = 52.dp),
            ) { Text("Bitir", fontSize = 17.sp, fontWeight = FontWeight.Bold) }
        }
    }
}

/** Yönlendirmede sesli bildirim modunu hızlıca değiştirmek için. */
@Composable
private fun VoiceModeButton() {
    var open by remember { mutableStateOf(false) }
    val mode = Settings.voiceMode
    Box {
        IconButton(onClick = { open = true }) {
            Icon(voiceModeIcon(mode), "Sesli bildirim: ${mode.title}")
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            VoiceMode.entries.forEach { option ->
                DropdownMenuItem(
                    text = { Text(option.title, fontWeight = if (option == mode) FontWeight.Bold else null) },
                    leadingIcon = { Icon(voiceModeIcon(option), null) },
                    onClick = { open = false; NavigationManager.setVoiceMode(option) },
                )
            }
        }
    }
}

private fun voiceModeIcon(mode: VoiceMode): ImageVector = when (mode) {
    VoiceMode.All -> Icons.AutoMirrored.Filled.VolumeUp
    VoiceMode.Directions -> Icons.Filled.Directions
    VoiceMode.Warnings -> Icons.Filled.Warning
    VoiceMode.Critical -> Icons.AutoMirrored.Filled.VolumeDown
    VoiceMode.Silent -> Icons.AutoMirrored.Filled.VolumeOff
}

@Composable
private fun OverflowMenu(items: List<Pair<String, () -> Unit>>) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { open = true }) { Icon(Icons.Filled.MoreVert, "Diğer") }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            items.forEach { (title, action) ->
                DropdownMenuItem(text = { Text(title) }, onClick = { open = false; action() })
            }
        }
    }
}

@Composable
fun BottomCard(content: @Composable ColumnScope.() -> Unit) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
        shadowElevation = 8.dp,
    ) {
        Column(Modifier.navigationBarsPadding().padding(16.dp)) { content() }
    }
}

/** Manevra ok simgesi (telefon ve araç ekranı). */
fun turnIcon(turn: NavRoute.Turn): Int = when (turn) {
    NavRoute.Turn.Left, NavRoute.Turn.SlightLeft, NavRoute.Turn.SharpLeft,
    NavRoute.Turn.KeepLeft, NavRoute.Turn.ExitLeft -> R.drawable.ic_turn_left
    NavRoute.Turn.Right, NavRoute.Turn.SlightRight, NavRoute.Turn.SharpRight,
    NavRoute.Turn.KeepRight, NavRoute.Turn.ExitRight -> R.drawable.ic_turn_right
    NavRoute.Turn.UTurn -> R.drawable.ic_turn_uturn
    NavRoute.Turn.Roundabout -> R.drawable.ic_turn_roundabout
    NavRoute.Turn.Arrive -> R.drawable.ic_turn_arrive
    NavRoute.Turn.Straight -> R.drawable.ic_turn_straight
}

private fun clock(epochMs: Long?): String =
    epochMs?.let { SimpleDateFormat("HH:mm", Locale("tr", "TR")).format(Date(it)) } ?: "--:--"
