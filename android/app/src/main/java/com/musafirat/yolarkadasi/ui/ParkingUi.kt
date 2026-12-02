package com.musafirat.yolarkadasi.ui

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.LocalParking
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.musafirat.yolarkadasi.parking.ParkingDetector
import com.musafirat.yolarkadasi.parking.ParkingStore
import com.musafirat.yolarkadasi.store.Settings
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Otomatik park algılamayı açar: önce fiziksel etkinlik + bildirim izni, sonra konuma "Her zaman izin ver".
 */
@Composable
fun rememberParkingEnabler(): () -> Unit {
    val context = LocalContext.current
    val background = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        Settings.autoParking.value = true
        ParkingDetector.start(context)
    }
    val first = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            background.launch(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        } else {
            Settings.autoParking.value = true
            ParkingDetector.start(context)
        }
    }
    return remember {
        {
            Settings.parkingAsked.value = true
            val permissions = buildList {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) add(Manifest.permission.ACTIVITY_RECOGNITION)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) add(Manifest.permission.POST_NOTIFICATIONS)
                add(Manifest.permission.ACCESS_FINE_LOCATION)
            }
            first.launch(permissions.toTypedArray())
        }
    }
}

/** Kamerayı açar; fotoğraf park klasörüne yazılır. */
@Composable
fun rememberPhotoTaker(): () -> Unit {
    val context = LocalContext.current
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok ->
        if (ok) ParkingStore.photoSaved()
    }
    return remember {
        {
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", ParkingStore.photoFile)
            runCatching { camera.launch(uri) }
        }
    }
}

@Composable
fun ParkedCarPanel(onWalk: () -> Unit, onPhoto: () -> Unit, onForget: () -> Unit, onClose: () -> Unit) {
    val car = ParkingStore.parkedCar ?: return
    val version = ParkingStore.photoVersion
    val photo = remember(version) { ParkingStore.loadPhoto() }
    BottomCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.LocalParking, null, tint = Brand.Bronze, modifier = Modifier.size(32.dp))
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text("Aracın", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                Text("Park: " + SimpleDateFormat("d MMM HH:mm", Locale("tr", "TR")).format(Date(car.time)),
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            IconButton(onClick = onClose) { Icon(Icons.Filled.Close, "Kapat") }
        }
        photo?.let {
            Image(
                it.asImageBitmap(), "Park yeri fotoğrafı",
                contentScale = ContentScale.Crop,
                modifier = Modifier.padding(top = 8.dp).fillMaxWidth().height(180.dp).clip(RoundedCornerShape(12.dp)),
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 12.dp)) {
            Button(onClick = onWalk, modifier = Modifier.weight(1f)) {
                Icon(Icons.AutoMirrored.Filled.DirectionsWalk, null)
                Spacer(Modifier.width(6.dp))
                Text("Yürüyerek git")
            }
            OutlinedButton(onClick = onPhoto, modifier = Modifier.weight(1f)) {
                Icon(Icons.Filled.CameraAlt, null)
                Spacer(Modifier.width(6.dp))
                Text(if (photo == null) "Fotoğraf çek" else "Yeniden çek")
            }
        }
        TextButton(onClick = onForget, modifier = Modifier.align(Alignment.CenterHorizontally)) { Text("Aracımı aldım, unut") }
    }
}
