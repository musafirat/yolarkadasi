package com.musafirat.yolarkadasi

import android.app.Application
import com.musafirat.yolarkadasi.map.OfflineMaps
import com.musafirat.yolarkadasi.net.Backup
import com.musafirat.yolarkadasi.net.LiveShare
import com.musafirat.yolarkadasi.net.RoadReports
import com.musafirat.yolarkadasi.nav.DepartureScheduler
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.nav.SpeedMonitor
import com.musafirat.yolarkadasi.parking.ParkingDetector
import com.musafirat.yolarkadasi.parking.ParkingStore
import com.musafirat.yolarkadasi.store.Favorites
import com.musafirat.yolarkadasi.store.Predictor
import com.musafirat.yolarkadasi.store.PreferredRoutes
import com.musafirat.yolarkadasi.store.SavedRoutes
import com.musafirat.yolarkadasi.store.Trips
import com.musafirat.yolarkadasi.store.Vehicles
import com.musafirat.yolarkadasi.store.Settings
import org.maplibre.android.MapLibre

class YolApp : Application() {
    override fun onCreate() {
        super.onCreate()
        MapLibre.getInstance(this)
        Settings.init(this)
        Favorites.init(this)
        ParkingStore.init(this)
        SpeedMonitor.init(this)
        Trips.init(this)
        PreferredRoutes.init(this)
        SavedRoutes.init(this)
        Predictor.init(this)
        Vehicles.init(this)
        DepartureScheduler.init(this)
        NavigationManager.init(this)
        OfflineMaps.init(this)
        LiveShare.init(this)
        Backup.init(this)
        RoadReports.init(this)
    }
}
