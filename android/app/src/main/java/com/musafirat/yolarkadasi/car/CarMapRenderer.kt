package com.musafirat.yolarkadasi.car

import android.app.Presentation
import android.content.Context
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import androidx.car.app.AppManager
import androidx.car.app.CarContext
import androidx.car.app.SurfaceCallback
import androidx.car.app.SurfaceContainer
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.ui.lightStyleUrl
import com.musafirat.yolarkadasi.ui.activateLocation
import com.musafirat.yolarkadasi.ui.addRouteLayers
import com.musafirat.yolarkadasi.ui.applyTraffic
import com.musafirat.yolarkadasi.ui.featureOf
import com.musafirat.yolarkadasi.ui.follow
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.Point

/**
 * Araç ekranına harita çizer. Android Auto bir yüzey (Surface) verir; üzerine sanal bir ekran açılıp
 * telefondaki aynı MapLibre haritası gösterilir.
 */
class CarMapRenderer(private val carContext: CarContext) : SurfaceCallback {
    private var display: VirtualDisplay? = null
    private var presentation: Presentation? = null
    private var mapView: MapView? = null
    private var map: MapLibreMap? = null
    private var style: Style? = null

    fun attach() {
        carContext.getCarService(AppManager::class.java).setSurfaceCallback(this)
    }

    override fun onSurfaceAvailable(surfaceContainer: SurfaceContainer) {
        val surface = surfaceContainer.surface ?: return
        release()
        val manager = carContext.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
        val virtual = manager.createVirtualDisplay(
            "YolArkadasiCar", surfaceContainer.width, surfaceContainer.height, surfaceContainer.dpi,
            surface, DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY,
        )
        display = virtual
        val p = Presentation(carContext, virtual.display)
        val view = MapView(p.context)
        p.setContentView(view)
        p.show()
        presentation = p
        mapView = view
        view.onCreate(null)
        view.onStart()
        view.onResume()
        view.getMapAsync { m ->
            m.uiSettings.isAttributionEnabled = false
            m.uiSettings.isLogoEnabled = false
            m.setStyle(Style.Builder().fromUri(lightStyleUrl())) { s ->
                addRouteLayers(s)
                applyTraffic(s)
                activateLocation(p.context, m, s)
                follow(m, true)
                map = m
                style = s
                update()
            }
        }
    }

    override fun onSurfaceDestroyed(surfaceContainer: SurfaceContainer) = release()

    /** Konum ve rota değişince çağrılır. */
    fun update() {
        val m = map ?: return
        val s = style ?: return
        val nav = NavigationManager
        nav.location?.let { m.locationComponent.forceLocationUpdate(it) }
        s.getSourceAs<GeoJsonSource>("route")?.setGeoJson(featureOf(nav.route))
        s.getSourceAs<GeoJsonSource>("destination")?.setGeoJson(
            FeatureCollection.fromFeatures(listOfNotNull(nav.destination?.let {
                Feature.fromGeometry(Point.fromLngLat(it.longitude, it.latitude))
            }))
        )
    }

    fun release() {
        mapView?.let {
            it.onPause()
            it.onStop()
            it.onDestroy()
        }
        presentation?.dismiss()
        display?.release()
        mapView = null
        presentation = null
        display = null
        map = null
        style = null
    }
}
