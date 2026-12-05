package com.musafirat.yolarkadasi.ui

import android.content.Intent
import android.text.format.DateUtils
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.AssistChip
import androidx.compose.material3.AssistChipDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.musafirat.yolarkadasi.net.LiveShare
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private val PeerGreen = Color(0xFF2E7D32)

/** Canlı konum: sunucu ayarı, eşleşme kodu oluşturma / katılma, paylaşımı durdurma. */
@Composable
fun LiveShareScreen(onBack: () -> Unit) {
    val share = LiveShare
    Page("Canlı konum", onBack) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(bottom = 24.dp)) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Text("Canlı konum paylaşımı", Modifier.weight(1f))
                Switch(checked = share.enabled, onCheckedChange = { share.updateEnabled(it) })
            }
            Hint("Aynı kodu giren cihazlar birbirini haritada görür. Konumun yalnızca senin sunucuna gider, süre dolunca ya da durdurunca silinir. Uygulama kapalıyken de birkaç dakikada bir konum gider.")
            if (share.enabled) {
                val code = share.code
                if (code != null) ActiveShare(code) else StartShare()
                SectionTitle("Sunucu")
                Field(share.name, "Adın (karşı tarafta görünür)") { share.updateName(it) }
                Field(share.serverUrl, "Sunucu adresi (https://…)", KeyboardType.Uri) { share.updateServer(it) }
                Field(share.token, "Sunucu şifresi (TOKEN, varsa)", KeyboardType.Password, secret = true) { share.updateToken(it) }
                Hint("Kurulum: depodaki server/README.md. Eşleşen iki cihaz aynı sunucuyu kullanmalı.")
            }
        }
    }
}

@Composable
private fun StartShare() {
    var durationIndex by remember { mutableIntStateOf(0) }
    var joinCode by remember { mutableStateOf("") }
    val ready = LiveShare.serverUrl.trim().startsWith("http")
    val duration = LiveShare.durations[durationIndex].second
    SectionTitle("Eşleş")
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        LiveShare.durations.forEachIndexed { i, (title, _) ->
            FilterChip(selected = i == durationIndex, onClick = { durationIndex = i }, label = { Text(title) })
        }
    }
    Button(onClick = { LiveShare.start(durationMs = duration) }, enabled = ready,
        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp)) {
        Text("Yeni kod oluştur ve paylaş")
    }
    Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
        OutlinedTextField(
            value = joinCode, onValueChange = { joinCode = it }, singleLine = true,
            label = { Text("Karşı tarafın kodu") }, modifier = Modifier.weight(1f),
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters),
        )
        Spacer(Modifier.width(8.dp))
        OutlinedButton(
            onClick = { LiveShare.start(joining = joinCode, durationMs = duration); joinCode = "" },
            enabled = ready && LiveShare.normalize(joinCode).length >= 4,
        ) { Text("Katıl") }
    }
    if (!ready) Hint("Önce aşağıya sunucu adresini yaz.")
}

@Composable
private fun ActiveShare(code: String) {
    val context = LocalContext.current
    SectionTitle("Paylaşım açık")
    Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(code, style = MaterialTheme.typography.headlineMedium, fontFamily = FontFamily.Monospace,
            fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        TextButton(onClick = {
            val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                .putExtra(Intent.EXTRA_TEXT, "Yol Arkadaşı eşleşme kodum: $code")
            context.startActivity(Intent.createChooser(send, "Kodu gönder"))
        }) { Text("Kodu gönder") }
    }
    Hint("Bitiş: " + (LiveShare.until?.let { clockText(it) } ?: "Ben durdurana kadar"))
    if (!LiveShare.hasBackgroundPermission(context)) {
        Text("Uygulama kapalıyken de görünmek için konum iznini \"Her zaman izin ver\" yap.",
            color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp))
        TextButton(onClick = {
            context.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                android.net.Uri.fromParts("package", context.packageName, null)))
        }, modifier = Modifier.padding(horizontal = 12.dp)) { Text("İzni aç") }
    }
    if (LiveShare.peers.isEmpty()) Hint("Karşı tarafın katılması bekleniyor…")
    LiveShare.peers.forEach { peer ->
        Row(Modifier.padding(horizontal = 20.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Person, null, tint = PeerGreen)
            Spacer(Modifier.width(12.dp))
            Column {
                Text(peer.name, fontWeight = FontWeight.SemiBold)
                Text(peerDetail(peer), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
    LiveShare.lastError?.let {
        Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp))
    }
    OutlinedButton(onClick = { LiveShare.stop() },
        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp)) {
        Text("Paylaşımı durdur", color = MaterialTheme.colorScheme.error)
    }
    ConvoySection()
}

/** Konvoy: aynı koda en fazla 8 kişi; biri mola noktası önerince herkese sorulur. */
@Composable
private fun ConvoySection() {
    val nav = com.musafirat.yolarkadasi.nav.NavigationManager
    SectionTitle("Konvoy")
    LiveShare.mola?.let { mola ->
        Text("Mola noktası: ${mola.name}", fontWeight = FontWeight.SemiBold,
            modifier = Modifier.padding(horizontal = 20.dp))
        Hint(mola.byText)
        TextButton(onClick = { LiveShare.clearMola() }, modifier = Modifier.padding(horizontal = 12.dp)) {
            Text("Molayı kaldır", color = MaterialTheme.colorScheme.error)
        }
    }
    if (nav.stops.size > 1) {
        OutlinedButton(onClick = { LiveShare.shareMola(nav.stops.first()) },
            modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 4.dp)) {
            Text("Sıradaki durağı mola noktası öner")
        }
    }
    nav.location?.let { here ->
        OutlinedButton(onClick = { LiveShare.shareMola(com.musafirat.yolarkadasi.Place("Mola yeri", "", here.latitude, here.longitude)) },
            modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 4.dp)) {
            Text("Bulunduğum yeri mola noktası öner")
        }
    }
    Hint("Aynı koda en fazla 8 kişi katılabilir. Önerdiğin mola noktası herkesin haritasında görünür, rotasına eklemek isteyip istemediği sorulur.")
}

/** Haritada eşleşen kişiler; dokununca harita o kişiye gider. */
@Composable
fun PeerChips(onPeer: (LiveShare.Peer) -> Unit, modifier: Modifier = Modifier) {
    if (LiveShare.peers.isEmpty()) return
    Row(modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        LiveShare.peers.forEach { peer ->
            AssistChip(
                onClick = { onPeer(peer) },
                label = { Text(peer.name + (peer.eta?.let { " · ${clockText(it)}" } ?: "")) },
                leadingIcon = { Icon(Icons.Filled.Person, null, tint = Color.White) },
                colors = AssistChipDefaults.assistChipColors(containerColor = PeerGreen, labelColor = Color.White),
            )
        }
    }
}

/** "Kadıköy yolunda, varış 22:40 · 1 dakika önce" */
private fun peerDetail(peer: LiveShare.Peer): String = buildList {
    peer.eta?.let { add((peer.destination?.let { d -> "$d yolunda, " } ?: "") + "varış ${clockText(it)}") }
    add(DateUtils.getRelativeTimeSpanString(peer.updatedAt).toString())
}.joinToString(" · ")

private fun clockText(ms: Long): String = SimpleDateFormat("HH:mm", Locale("tr", "TR")).format(Date(ms))

@Composable
private fun Hint(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp))
}

@Composable
private fun Field(
    value: String,
    label: String,
    keyboard: KeyboardType = KeyboardType.Text,
    secret: Boolean = false,
    onChange: (String) -> Unit,
) {
    OutlinedTextField(
        value = value, onValueChange = onChange, singleLine = true, label = { Text(label) },
        keyboardOptions = KeyboardOptions(keyboardType = keyboard),
        visualTransformation = if (secret) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 4.dp),
    )
}
