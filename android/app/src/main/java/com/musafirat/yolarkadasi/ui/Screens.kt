package com.musafirat.yolarkadasi.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.LocalParking
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.Explore
import androidx.compose.material.icons.filled.DirectionsCar
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Settings as SettingsIcon
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Work
import androidx.compose.material3.Switch
import androidx.compose.material3.TextButton
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.material3.OutlinedTextField
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.musafirat.yolarkadasi.map.OfflineMaps
import com.musafirat.yolarkadasi.store.Favorites
import com.musafirat.yolarkadasi.store.PreferredRoutes
import com.musafirat.yolarkadasi.store.Settings
import com.musafirat.yolarkadasi.nav.VoiceMode
import androidx.compose.material3.RadioButton
import com.musafirat.yolarkadasi.parking.ParkingDetector
import androidx.compose.ui.platform.LocalContext
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Tam ekran sayfa iskeleti: geri düğmesi + başlık. */
@Composable
fun Page(title: String, onBack: () -> Unit, content: @Composable () -> Unit) {
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.systemBarsPadding()) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(4.dp)) {
                IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Geri") }
                Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
            content()
        }
    }
}

@Composable
fun MenuRow(icon: ImageVector, title: String, subtitle: String? = null, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 20.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = MaterialTheme.colorScheme.primary)
        Spacer(Modifier.width(16.dp))
        Column(Modifier.weight(1f)) {
            Text(title, fontWeight = FontWeight.SemiBold)
            subtitle?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null)
    }
}

@Composable
fun MenuScreen(
    onBack: () -> Unit,
    onOffline: () -> Unit,
    onFavorites: () -> Unit,
    onSettings: () -> Unit,
    onParkHere: () -> Unit,
    onHistory: () -> Unit,
    onSavedRoutes: () -> Unit,
    onVehicles: () -> Unit,
    onOuting: () -> Unit,
    onLiveShare: () -> Unit,
) {
    Page("Menü", onBack) {
        MenuRow(Icons.Filled.Explore, "Gezi modu", "Havaya göre yakın çevrede gezi, kahvaltı, akşam yemeği", onOuting)
        HorizontalDivider()
        MenuRow(Icons.Filled.Star, "Sık kullanılanlar", "Ev, iş, kayıtlı yerler ve son gidilenler", onFavorites)
        HorizontalDivider()
        MenuRow(Icons.Filled.Person, "Canlı konum",
            if (com.musafirat.yolarkadasi.net.LiveShare.isActive) "Açık · kod ${com.musafirat.yolarkadasi.net.LiveShare.code}"
            else "Eşleşen cihazla birbirinizi haritada görün", onLiveShare)
        HorizontalDivider()
        MenuRow(Icons.Filled.DirectionsCar, "Araçlarım ve yakıt", "Yakıt tahmini, dolum, bakım hatırlatması", onVehicles)
        HorizontalDivider()
        MenuRow(Icons.Filled.Directions, "Kayıtlı rotalar", "İnternetsiz sürülebilir", onSavedRoutes)
        HorizontalDivider()
        MenuRow(Icons.Filled.History, "Yolculuk geçmişi", "Mesafe, süre, hız", onHistory)
        HorizontalDivider()
        MenuRow(Icons.Filled.LocalParking, "Buraya park ettim", "Aracın yerini şimdi kaydet", onParkHere)
        HorizontalDivider()
        MenuRow(Icons.Filled.Download, "Çevrimdışı haritalar", "Bölge indir, internet harcamasın", onOffline)
        HorizontalDivider()
        MenuRow(Icons.Filled.SettingsIcon, "Ayarlar", "Rota tercihleri ve öneriler", onSettings)
        HorizontalDivider()
    }
}

@Composable
fun FavoritesScreen(onBack: () -> Unit) {
    Page("Sık kullanılanlar", onBack) {
        Text(
            "Bir yeri kaydetmek için arayıp rota önizlemesindeki yıldıza dokun.",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
        )
        LazyColumn {
            Favorites.home?.let { home ->
                item { PlaceRow(Icons.Filled.Home, home.name) { Favorites.saveHome(null) } }
            }
            Favorites.work?.let { work ->
                item { PlaceRow(Icons.Filled.Work, work.name) { Favorites.saveWork(null) } }
            }
            items(Favorites.favorites) { place ->
                PlaceRow(Icons.Filled.Star, place.name) { Favorites.removeFavorite(place) }
            }
            if (Favorites.recents.isNotEmpty()) {
                item {
                    Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 16.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Text("Son gidilenler", fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                        TextButton(onClick = { Favorites.clearRecents() }) { Text("Temizle") }
                    }
                }
                items(Favorites.recents) { place ->
                    Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 10.dp)) {
                        Icon(Icons.Filled.History, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                        Spacer(Modifier.width(16.dp))
                        Text(place.name)
                    }
                }
            }
        }
    }
}

@Composable
private fun PlaceRow(icon: ImageVector, name: String, onDelete: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = MaterialTheme.colorScheme.primary)
        Spacer(Modifier.width(16.dp))
        Text(name, modifier = Modifier.weight(1f))
        IconButton(onClick = onDelete) { Icon(Icons.Filled.Delete, "Sil") }
    }
    HorizontalDivider()
}

@Composable
fun SettingsScreen(onBack: () -> Unit) {
    Page("Ayarlar", onBack) {
        Column(Modifier.verticalScroll(rememberScrollState())) {
            SectionTitle("Rota")
            Toggle("Ücretli yollardan kaçın", Settings.avoidTolls)
            Toggle("Otoyollardan kaçın", Settings.avoidHighways)
            Toggle("Sık gittiğim yolu öğren", Settings.learnRoutes)
            Text("Aynı yere aynı yoldan iki kez gidince o yol \"Tercih ettiğiniz rota\" olarak önerilir. " +
                "Sürülen yollar yalnızca telefonda tutulur.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 20.dp))
            var cleared by remember { mutableStateOf(PreferredRoutes.isEmpty) }
            TextButton(onClick = { PreferredRoutes.clear(); cleared = true }, enabled = !cleared,
                modifier = Modifier.padding(horizontal = 8.dp)) { Text("Öğrenilen yolları sil") }
            SectionTitle("Trafik")
            TrafficSettings()
            SectionTitle("Sesli bildirim")
            VoiceModeOptions()
            SectionTitle("Yönlendirme ekranı")
            Toggle("Hız göstergesi ve hız sınırı", Settings.navShowSpeed)
            Toggle("Radar ekle düğmesi", Settings.navShowRadarButton)
            Toggle("Alternatif rota düğmesi", Settings.navShowDetourButton)
            Toggle("İhbar düğmesi (trafik, polis, kaza)", Settings.navShowReportButton)
            Toggle("Kalan yol için yakıt tahmini", Settings.navShowFuel)
            ManeuverPositionPicker()
            SectionTitle("Kendi sunucum")
            OwnServerSettings()
            SectionTitle("Sürüş")
            Toggle("2 saatte bir mola öner", Settings.breakReminder)
            Toggle("Gün batımından sonra gece modu", Settings.autoNightMode)
            SectionTitle("Akaryakıt markaları")
            ChoiceEditor(Settings.fuelBrands, "Marka ekle")
            SectionTitle("Otopark işletmecileri")
            ChoiceEditor(Settings.parkingOperators, "İşletmeci ekle")
            SectionTitle("Park")
            ParkingToggle()
            SectionTitle("Öneriler")
            Toggle("Sık gidilen yeri kaydetmeyi öner", Settings.suggestFavorites)
            Toggle("Bu saatte sık gittiğin yere rotayı hazırla", Settings.suggestFrequentRoute)
            Toggle("Gezi modunda kahvaltı önerileri", Settings.suggestBreakfast)
            Toggle("Gezi modunda akşam yemeği önerileri", Settings.suggestDinner)
            Toggle("Hafta sonu haritada Gezi düğmesi", Settings.showWeekendTourButton)
        }
    }
}

@Composable
private fun TrafficSettings() {
    var key by remember { mutableStateOf(Settings.tomtomKey.value) }
    Toggle("Haritada trafik renkleri", Settings.showTraffic)
    OutlinedTextField(value = key, onValueChange = { key = it }, singleLine = true,
        label = { Text("TomTom anahtarı") },
        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp))
    if (key.trim() != Settings.tomtomKey.value) {
        TextButton(onClick = { Settings.tomtomKey.value = key.trim() },
            modifier = Modifier.padding(horizontal = 12.dp)) { Text("Kaydet") }
    }
    SmallHint("developer.tomtom.com adresinden ücretsiz anahtar alınır. Anahtar girilince haritada canlı " +
        "trafik görünür ve varış süresi güncel trafiğe göre hesaplanır.")
    Toggle("İstanbul'da olağan trafik (İBB)", Settings.ibbTraffic)
    SmallHint("TomTom anahtarı yokken İstanbul'da rota, İBB verisine göre o saatin olağan trafiğiyle " +
        "renklenir ve süresi buna göre hesaplanır. Kendi sunucun gerekir (Canlı konum adresi).")
}

@Composable
private fun OwnServerSettings() {
    val share = com.musafirat.yolarkadasi.net.LiveShare
    var url by remember { mutableStateOf(share.serverUrl) }
    var token by remember { mutableStateOf(share.token) }
    OutlinedTextField(value = url, onValueChange = { url = it }, singleLine = true,
        label = { Text("Sunucu adresi (https://…)") },
        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp))
    OutlinedTextField(value = token, onValueChange = { token = it }, singleLine = true,
        label = { Text("Sunucu şifresi (TOKEN, varsa)") },
        visualTransformation = androidx.compose.ui.text.input.PasswordVisualTransformation(),
        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp))
    if (url.trim() != share.serverUrl || token.trim() != share.token) {
        TextButton(onClick = { share.updateServer(url.trim()); share.updateToken(token.trim()) },
            modifier = Modifier.padding(horizontal = 12.dp)) { Text("Kaydet") }
    }
    SmallHint("Canlı konum ile aynı sunucu. Kurulum: server/README.md")
    Toggle("Harita, arama ve rota için kullan", Settings.ownMapServer)
    if (Settings.ownMapServer.value) SmallHint("Sunucuya ulaşılamazsa genel servisler kullanılır.")
    BackupSettings()
}

@Composable
private fun BackupSettings() {
    val backup = com.musafirat.yolarkadasi.net.Backup
    var joinCode by remember { mutableStateOf("") }
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text("Yedekle ve eşitle", modifier = Modifier.weight(1f))
        Switch(checked = backup.enabled, onCheckedChange = { on ->
            if (!on) backup.turnOff() else if (backup.code.isNotEmpty()) backup.setUp(backup.code)
            else backup.setUp(null)
        })
    }
    SmallHint("Sık kullanılanlar, geçmiş, araçlar ve dolum kaydı sunucuna yedeklenir. Aynı yedek kodunu giren iPhone ve Android cihazlar eşitlenir.")
    if (!backup.enabled) return
    Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("Yedek kodu: ", style = MaterialTheme.typography.bodyMedium)
        Text(backup.code.chunked(4).joinToString("-"), fontWeight = FontWeight.Bold,
            fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace, modifier = Modifier.weight(1f))
        TextButton(onClick = { backup.syncSoon() }, enabled = !backup.syncing) {
            Text(if (backup.syncing) "Eşitleniyor…" else "Şimdi eşitle")
        }
    }
    val status = backup.lastError ?: if (backup.lastSync > 0)
        "Son eşitleme: " + SimpleDateFormat("d MMM HH:mm", Locale("tr", "TR")).format(Date(backup.lastSync))
    else null
    status?.let {
        Text(it, style = MaterialTheme.typography.bodySmall,
            color = if (backup.lastError != null) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp))
    }
    Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
        OutlinedTextField(value = joinCode, onValueChange = { joinCode = it }, singleLine = true,
            label = { Text("Başka cihazın yedek kodu") }, modifier = Modifier.weight(1f))
        TextButton(onClick = { backup.setUp(joinCode); joinCode = "" },
            enabled = backup.normalize(joinCode).length >= 8) { Text("Bağlan") }
    }
    SmallHint("Bağlanınca iki cihazdaki kayıtlar birleşir, hiçbiri silinmez.")
}

@Composable
private fun SmallHint(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp))
}

@Composable
private fun ParkingToggle() {
    val context = LocalContext.current
    val enable = rememberParkingEnabler()
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text("Otomatik park hatırlatması")
            if (Settings.autoParking.value && !ParkingDetector.hasPermissions(context)) {
                Text("İzin eksik: konum için \"Her zaman izin ver\" ve fiziksel etkinlik gerekli.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
            }
        }
        Switch(checked = Settings.autoParking.value, onCheckedChange = { on ->
            if (on) enable() else {
                Settings.autoParking.value = false
                ParkingDetector.stop(context)
            }
        })
    }
}

@Composable
private fun VoiceModeOptions() {
    VoiceMode.entries.forEach { mode ->
        Row(
            Modifier.fillMaxWidth().clickable { Settings.voiceMode = mode }.padding(horizontal = 20.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f)) {
                Text(mode.title)
                Text(mode.detail, style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            RadioButton(selected = Settings.voiceMode == mode, onClick = { Settings.voiceMode = mode })
        }
    }
}

@Composable
fun SectionTitle(text: String) {
    Text(text, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary,
        modifier = Modifier.padding(start = 20.dp, top = 20.dp, bottom = 4.dp))
}

@Composable
fun Toggle(title: String, flag: Settings.Flag) {
    Row(
        Modifier.fillMaxWidth().clickable { flag.value = !flag.value }.padding(horizontal = 20.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, modifier = Modifier.weight(1f))
        Switch(checked = flag.value, onCheckedChange = { flag.value = it })
    }
}

@Composable
fun OfflineScreen(onBack: () -> Unit, onAdd: () -> Unit) {
    Page("Çevrimdışı haritalar", onBack) {
        Text(
            "İndirdiğin bölgelerde harita internetsiz görünür ve her 30 günde bir Wi-Fi'deyken kendiliğinden " +
                "güncellenir. Gezdiğin yerler de önbellekte kalır, tekrar indirilmez. Arama ve rota hesabı " +
                "için yine internet gerekir.",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
        )
        Button(onClick = onAdd, modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp).fillMaxWidth()) {
            Icon(Icons.Filled.Add, null)
            Spacer(Modifier.width(8.dp))
            Text("Yeni bölge indir")
        }
        LazyColumn {
            items(OfflineMaps.regions, key = { it.id }) { region ->
                Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(region.name, fontWeight = FontWeight.SemiBold)
                        val detail = when {
                            region.complete -> "${megabytes(region.sizeBytes)} · ${date(region.downloadedAt)}"
                            region.failed -> "İndirme durdu, bağlantı gelince devam eder"
                            else -> "İndiriliyor %${(region.progress * 100).toInt()} · ${megabytes(region.sizeBytes)}"
                        }
                        Text(detail, style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                        if (!region.complete) {
                            LinearProgressIndicator(progress = { region.progress },
                                modifier = Modifier.fillMaxWidth().padding(top = 6.dp))
                        }
                    }
                    if (region.complete) {
                        IconButton(onClick = { OfflineMaps.refresh(region.id) }) { Icon(Icons.Filled.Refresh, "Şimdi güncelle") }
                    }
                    IconButton(onClick = { OfflineMaps.delete(region.id) }) { Icon(Icons.Filled.Delete, "Sil") }
                }
                HorizontalDivider()
            }
        }
    }
}

private fun megabytes(bytes: Long) = "%.1f MB".format(Locale("tr", "TR"), bytes / 1_048_576.0)
private fun date(ms: Long) = SimpleDateFormat("d MMM yyyy", Locale("tr", "TR")).format(Date(ms))
