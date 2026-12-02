package com.musafirat.yolarkadasi

import android.app.Application
import com.musafirat.yolarkadasi.map.OfflineMaps
import com.musafirat.yolarkadasi.nav.NavigationManager
import org.maplibre.android.MapLibre

class YolApp : Application() {
    override fun onCreate() {
        super.onCreate()
        MapLibre.getInstance(this)
        NavigationManager.init(this)
        OfflineMaps.init(this)
    }
}
