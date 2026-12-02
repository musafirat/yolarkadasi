package com.musafirat.yolarkadasi.car

import android.content.Intent
import androidx.car.app.CarAppService
import androidx.car.app.Screen
import androidx.car.app.Session
import androidx.car.app.navigation.NavigationManagerCallback
import androidx.car.app.validation.HostValidator
import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.lifecycleScope
import com.musafirat.yolarkadasi.nav.NavigationManager
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import androidx.car.app.navigation.NavigationManager as CarNavigationManager

/** Android Auto girişi. */
class YolCarService : CarAppService() {
    // Kişisel uygulama: Android Auto'nun "bilinmeyen kaynaklar" ayarıyla çalışır.
    override fun createHostValidator(): HostValidator = HostValidator.ALLOW_ALL_HOSTS_VALIDATOR

    override fun onCreateSession(): Session = YolCarSession()
}

class YolCarSession : Session() {
    private lateinit var renderer: CarMapRenderer
    private lateinit var home: CarNavScreen

    override fun onCreateScreen(intent: Intent): Screen {
        renderer = CarMapRenderer(carContext)
        renderer.attach()
        home = CarNavScreen(carContext)
        val carNav = carContext.getCarService(CarNavigationManager::class.java)
        carNav.setNavigationManagerCallback(object : NavigationManagerCallback {
            override fun onStopNavigation() = NavigationManager.end()
        })

        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onCreate(owner: LifecycleOwner) {
                NavigationManager.carActive = true
            }

            override fun onDestroy(owner: LifecycleOwner) {
                NavigationManager.carActive = false
                renderer.release()
            }
        })
        NavigationManager.carActive = true

        // Telefondaki navigasyon durumu değişince araç ekranını yenile.
        lifecycleScope.launch {
            snapshotFlow { NavigationManager.isNavigating }.distinctUntilChanged().collect { navigating ->
                if (navigating) carNav.navigationStarted() else carNav.navigationEnded()
            }
        }
        lifecycleScope.launch {
            snapshotFlow {
                listOf(NavigationManager.location, NavigationManager.route, NavigationManager.isNavigating,
                    NavigationManager.upcomingIndex, (NavigationManager.distanceToManeuver / 10).toInt())
            }.collect {
                renderer.update()
                home.invalidate()
            }
        }
        return home
    }
}
