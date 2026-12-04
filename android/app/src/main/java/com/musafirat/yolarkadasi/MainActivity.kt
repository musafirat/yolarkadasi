package com.musafirat.yolarkadasi

import android.Manifest
import android.content.Intent
import com.musafirat.yolarkadasi.nav.DepartureScheduler
import com.musafirat.yolarkadasi.parking.ParkingDetector
import com.musafirat.yolarkadasi.parking.ParkingStore
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.net.Backup
import com.musafirat.yolarkadasi.net.RouteShare
import com.musafirat.yolarkadasi.ui.MainScreen
import com.musafirat.yolarkadasi.ui.YolTheme

class MainActivity : ComponentActivity() {
    private val permissionRequest =
        registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
            NavigationManager.listen()
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val permissions = buildList {
            add(Manifest.permission.ACCESS_FINE_LOCATION)
            add(Manifest.permission.ACCESS_COARSE_LOCATION)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) add(Manifest.permission.POST_NOTIFICATIONS)
        }
        permissionRequest.launch(permissions.toTypedArray())
        handle(intent)
        setContent {
            YolTheme { MainScreen() }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    /** Park bildirimindeki "Fotoğraf çek" düğmesi. */
    private fun handle(intent: Intent?) {
        if (intent?.getBooleanExtra(DepartureScheduler.EXTRA_DEPART, false) == true) {
            intent.removeExtra(DepartureScheduler.EXTRA_DEPART)
            DepartureScheduler.due = true
        }
        intent?.getStringExtra(QuickActions.EXTRA_GO)?.let {
            intent.removeExtra(QuickActions.EXTRA_GO)
            QuickActions.pending = it
        }
        val uri = intent?.data
        if (uri != null) {
            RouteShare.parse(uri)?.let { RouteShare.pending = it }
            intent.data = null
        }
        if (intent?.getBooleanExtra(ParkingDetector.EXTRA_TAKE_PHOTO, false) == true) {
            intent.removeExtra(ParkingDetector.EXTRA_TAKE_PHOTO)
            ParkingStore.requestPhoto = true
        }
    }

    override fun onStart() {
        super.onStart()
        NavigationManager.setAppVisible(true)
        ParkingDetector.start(this)
        QuickActions.updateShortcuts(this)
        Backup.syncSoon()
    }

    override fun onStop() {
        super.onStop()
        // Yönlendirme yoksa arka planda GPS kapanır.
        NavigationManager.setAppVisible(false)
    }
}
