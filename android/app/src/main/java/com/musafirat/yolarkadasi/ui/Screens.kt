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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.musafirat.yolarkadasi.map.OfflineMaps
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
fun MenuScreen(onBack: () -> Unit, onOffline: () -> Unit) {
    Page("Menü", onBack) {
        MenuRow(Icons.Filled.Download, "Çevrimdışı haritalar", "Bölge indir, internet harcamasın", onOffline)
        HorizontalDivider()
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
