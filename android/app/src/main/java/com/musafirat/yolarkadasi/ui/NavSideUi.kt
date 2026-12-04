package com.musafirat.yolarkadasi.ui

import android.widget.Toast
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AltRoute
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.net.RoadReports
import com.musafirat.yolarkadasi.store.Settings
import kotlinx.coroutines.launch

/** Yönlendirmede sağ kenardaki yuvarlak düğmeler: alternatif rota ve sarı ihbar düğmesi. */
@Composable
fun NavSideButtons(modifier: Modifier = Modifier) {
    val nav = NavigationManager
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var finding by remember { mutableStateOf(false) }
    var detours by remember { mutableStateOf<List<NavRoute>>(emptyList()) }
    var reporting by remember { mutableStateOf(false) }
    fun toast(text: String) = Toast.makeText(context, text, Toast.LENGTH_LONG).show()

    Column(modifier.padding(end = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (Settings.navShowDetourButton.value) {
            FloatingActionButton(
                onClick = {
                    if (finding) return@FloatingActionButton
                    finding = true
                    scope.launch {
                        try {
                            detours = nav.findDetours()
                            if (detours.isEmpty()) {
                                nav.say("Daha iyi bir rota bulunamadı.")
                                toast("Şu an başka bir rota yok.")
                            }
                        } catch (_: Exception) {
                            toast("Alternatif rota bulunamadı.")
                        } finally {
                            finding = false
                        }
                    }
                },
                shape = CircleShape,
                containerColor = MaterialTheme.colorScheme.surface,
                modifier = Modifier.size(52.dp),
            ) {
                if (finding) CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
                else Icon(Icons.Filled.AltRoute, "Alternatif rota")
            }
        }
        if (Settings.navShowReportButton.value) {
            FloatingActionButton(
                onClick = { reporting = true },
                shape = CircleShape,
                containerColor = Color(0xFFFFD60A),
                contentColor = Color.Black,
                modifier = Modifier.size(52.dp),
            ) { Icon(Icons.Filled.Feedback, "İhbar et") }
        }
    }

    if (detours.isNotEmpty()) {
        AlertDialog(
            onDismissRequest = { detours = emptyList() },
            title = { Text("Alternatif rota") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Süre farkı şimdiki rotaya göre.")
                    detours.forEach { detour ->
                        OutlinedButton(
                            onClick = { nav.switchTo(detour); detours = emptyList() },
                            modifier = Modifier.fillMaxWidth(),
                        ) { Text("${nav.timeDifference(detour)} · ${Geo.short(detour.distance)}") }
                    }
                }
            },
            confirmButton = {},
            dismissButton = { TextButton(onClick = { detours = emptyList() }) { Text("Bu rotada kal") } },
        )
    }

    if (reporting) {
        AlertDialog(
            onDismissRequest = { reporting = false },
            title = { Text("Ne bildirmek istiyorsun?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("En az 3 kişi aynı yeri bildirince diğer sürücülere gösterilir.")
                    RoadReports.Kind.entries.forEach { kind ->
                        OutlinedButton(
                            onClick = {
                                reporting = false
                                val here = nav.location ?: return@OutlinedButton
                                scope.launch {
                                    val problem = RoadReports.send(kind, here.latitude, here.longitude)
                                    if (problem != null) toast(problem) else nav.say("${kind.title} bildirildi. Teşekkürler.")
                                }
                            },
                            modifier = Modifier.fillMaxWidth(),
                        ) { Text(kind.title) }
                    }
                }
            },
            confirmButton = {},
            dismissButton = { TextButton(onClick = { reporting = false }) { Text("Vazgeç") } },
        )
    }
}
