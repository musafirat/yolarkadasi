package com.musafirat.yolarkadasi

import android.app.Application
import com.musafirat.yolarkadasi.map.OfflineMaps
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.store.Favorites
import com.musafirat.yolarkadasi.store.Settings
import org.maplibre.android.MapLibre

class YolApp : Application() {
    override fun onCreate() {
        super.onCreate()
        MapLibre.getInstance(this)
        Settings.init(this)
        Favorites.init(this)
        NavigationManager.init(this)
        OfflineMaps.init(this)
    }
}
