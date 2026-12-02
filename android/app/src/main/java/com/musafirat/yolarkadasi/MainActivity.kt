package com.musafirat.yolarkadasi

import android.Manifest
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import com.musafirat.yolarkadasi.nav.NavigationManager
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
        setContent {
            YolTheme { MainScreen() }
        }
    }

    override fun onStart() {
        super.onStart()
        NavigationManager.setAppVisible(true)
    }

    override fun onStop() {
        super.onStop()
        // Yönlendirme yoksa arka planda GPS kapanır.
        NavigationManager.setAppVisible(false)
    }
}
