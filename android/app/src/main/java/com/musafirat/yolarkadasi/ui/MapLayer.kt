package com.musafirat.yolarkadasi.ui

import android.annotation.SuppressLint
import android.content.Context
import android.location.Location
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.Place
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.location.LocationComponentActivationOptions
import org.maplibre.android.location.modes.CameraMode
import org.maplibre.android.location.modes.RenderMode
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import com.musafirat.yolarkadasi.net.RoadReports
import org.maplibre.android.style.expressions.Expression
import org.maplibre.android.style.layers.CircleLayer
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.layers.PropertyFactory.textColor
import org.maplibre.android.style.layers.PropertyFactory.textField
import org.maplibre.android.style.layers.PropertyFactory.textFont
import org.maplibre.android.style.layers.PropertyFactory.textHaloColor
import org.maplibre.android.style.layers.PropertyFactory.textHaloWidth
import org.maplibre.android.style.layers.PropertyFactory.textOffset
import org.maplibre.android.style.layers.PropertyFactory.textSize
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.Property
import org.maplibre.android.style.layers.PropertyFactory.circleColor
import org.maplibre.android.style.layers.PropertyFactory.circleRadius
import org.maplibre.android.style.layers.PropertyFactory.circleStrokeColor
import org.maplibre.android.style.layers.PropertyFactory.circleStrokeWidth
import org.maplibre.android.style.layers.PropertyFactory.lineCap
import org.maplibre.android.style.layers.PropertyFactory.lineColor
import org.maplibre.android.style.layers.PropertyFactory.lineJoin
import org.maplibre.android.style.layers.PropertyFactory.lineWidth
import org.maplibre.android.style.layers.RasterLayer
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.android.style.sources.RasterSource
import org.maplibre.android.style.sources.TileSet
import com.musafirat.yolarkadasi.net.IbbTraffic
import com.musafirat.yolarkadasi.net.TomTom
import com.musafirat.yolarkadasi.store.Settings
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point
import com.musafirat.yolarkadasi.net.OwnServer

/** Ücretsiz, anahtarsız OpenStreetMap haritası (OpenFreeMap). */
const val STYLE_URL = "https://tiles.openfreemap.org/styles/liberty"
/** Gece için koyu harita. Yüklenemezse (ör. internetsiz) gündüz haritasına dönülür. */
const val DARK_STYLE_URL = "https://tiles.openfreemap.org/styles/dark"

/** Kendi sunucum açıksa oradaki harita (server/README.md), değilse OpenFreeMap. */
fun lightStyleUrl() = OwnServer.base?.let { "$it/stil/liberty" } ?: STYLE_URL
fun darkStyleUrl() = OwnServer.base?.let { "$it/stil/dark" } ?: DARK_STYLE_URL

/**
 * MapLibre haritası. Konum, rota ve hedef Compose durumundan çizilir.
 * `followRequest` her arttığında kamera tekrar konumu izlemeye başlar.
 */
@Composable
fun MapLayer(
    location: Location?,
    route: NavRoute?,
    alternatives: List<NavRoute>,
    destination: Place?,
    parkedCar: Pair<Double, Double>?,
    peers: List<Pair<Double, Double>>,
    reports: List<RoadReports.Report>,
    isNavigating: Boolean,
    /** Konvoyun ortak mola noktası. */
    mola: Place? = null,
    dark: Boolean,
    followRequest: Int,
    bottomPaddingPx: Int,
    modifier: Modifier = Modifier,
    onMap: (MapLibreMap) -> Unit = {},
) {
    val context = LocalContext.current
    val mapView = remember { MapView(context).apply { onCreate(null) } }
    var map by remember { mutableStateOf<MapLibreMap?>(null) }
    var style by remember { mutableStateOf<Style?>(null) }
    val density = LocalDensity.current

    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START -> mapView.onStart()
                Lifecycle.Event.ON_RESUME -> mapView.onResume()
                Lifecycle.Event.ON_PAUSE -> mapView.onPause()
                Lifecycle.Event.ON_STOP -> mapView.onStop()
                else -> Unit
            }
        }
        lifecycle.addObserver(observer)
        onDispose {
            lifecycle.removeObserver(observer)
            mapView.onDestroy()
        }
    }

    var baseMap by remember { mutableStateOf<MapLibreMap?>(null) }
    LaunchedEffect(mapView) {
        mapView.getMapAsync { m ->
            m.uiSettings.isCompassEnabled = true
            m.uiSettings.setAttributionMargins(16, 0, 0, 16)
            baseMap = m
        }
        mapView.addOnDidFailLoadingMapListener {
            val m = baseMap ?: return@addOnDidFailLoadingMapListener
            if (m.style?.uri != STYLE_URL) loadStyle(context, m, STYLE_URL, isNavigating) { s -> style = s }
        }
    }

    // Gündüz / gece haritası; değişince katmanlar yeniden eklenir.
    val styleUrl = if (dark) darkStyleUrl() else lightStyleUrl()
    LaunchedEffect(baseMap, styleUrl) {
        val m = baseMap ?: return@LaunchedEffect
        loadStyle(context, m, styleUrl, isNavigating) { s ->
            style = s
            if (map == null) {
                map = m
                onMap(m)
            }
        }
    }

    // Trafik katmanı: ayar ya da anahtar değişince yeniden kurulur.
    val showTraffic = Settings.showTraffic.value
    val tomtomKey = Settings.tomtomKey.value
    LaunchedEffect(style, showTraffic, tomtomKey) {
        style?.let { applyTraffic(it) }
    }

    // İstanbul'da rotanın olağan trafikte yavaş kesimleri (İBB); TomTom varsa onun katmanı yeterli.
    LaunchedEffect(style, route, tomtomKey) {
        val s = style ?: return@LaunchedEffect
        val sections = if (route != null && tomtomKey.isBlank()) IbbTraffic.slowSections(route) else emptyList()
        s.getSourceAs<GeoJsonSource>("route-traffic")?.setGeoJson(FeatureCollection.fromFeatures(sections.map { (points, level) ->
            Feature.fromGeometry(LineString.fromLngLats(points.map { Point.fromLngLat(it.second, it.first) }))
                .apply { addNumberProperty("level", level) }
        }))
    }

    LaunchedEffect(map, location) {
        val m = map ?: return@LaunchedEffect
        location?.let { m.locationComponent.forceLocationUpdate(it) }
    }

    LaunchedEffect(style, route, alternatives, destination) {
        val s = style ?: return@LaunchedEffect
        s.getSourceAs<GeoJsonSource>("route")?.setGeoJson(featureOf(route))
        s.getSourceAs<GeoJsonSource>("alternatives")?.setGeoJson(
            FeatureCollection.fromFeatures(alternatives.filter { it != route }.map { lineFeature(it) })
        )
        s.getSourceAs<GeoJsonSource>("destination")?.setGeoJson(
            FeatureCollection.fromFeatures(listOfNotNull(destination?.let {
                Feature.fromGeometry(Point.fromLngLat(it.longitude, it.latitude))
            }))
        )
    }

    LaunchedEffect(style, parkedCar) {
        val s = style ?: return@LaunchedEffect
        s.getSourceAs<GeoJsonSource>("parked")?.setGeoJson(
            FeatureCollection.fromFeatures(listOfNotNull(parkedCar?.let {
                Feature.fromGeometry(Point.fromLngLat(it.second, it.first))
            }))
        )
    }

    // Canlı konumda eşleşen cihazlar.
    LaunchedEffect(style, peers) {
        val s = style ?: return@LaunchedEffect
        s.getSourceAs<GeoJsonSource>("peers")?.setGeoJson(
            FeatureCollection.fromFeatures(peers.map { Feature.fromGeometry(Point.fromLngLat(it.second, it.first)) })
        )
    }

    // Konvoy mola noktası.
    LaunchedEffect(style, mola) {
        val s = style ?: return@LaunchedEffect
        s.getSourceAs<GeoJsonSource>("mola")?.setGeoJson(
            FeatureCollection.fromFeatures(listOfNotNull(mola?.let {
                Feature.fromGeometry(Point.fromLngLat(it.longitude, it.latitude)).apply {
                    addStringProperty("etiket", "Mola: ${it.name}")
                }
            }))
        )
    }

    // En az 3 kişinin onayladığı trafik / polis / kaza ihbarları.
    LaunchedEffect(style, reports) {
        val s = style ?: return@LaunchedEffect
        s.getSourceAs<GeoJsonSource>("reports")?.setGeoJson(
            FeatureCollection.fromFeatures(reports.map { r ->
                Feature.fromGeometry(Point.fromLngLat(r.longitude, r.latitude)).apply {
                    addStringProperty("tur", r.kind.key)
                    addStringProperty("etiket", r.kind.title)
                }
            })
        )
    }

    // Önizlemede tüm rotayı göster.
    LaunchedEffect(map, route, isNavigating, bottomPaddingPx) {
        val m = map ?: return@LaunchedEffect
        val r = route ?: return@LaunchedEffect
        if (isNavigating || r.points.size < 2) return@LaunchedEffect
        m.locationComponent.cameraMode = CameraMode.NONE
        val bounds = LatLngBounds.Builder().apply {
            (alternatives + r).flatMap { it.points }.forEach { include(LatLng(it.first, it.second)) }
        }.build()
        val pad = (48 * density.density).toInt()
        val top = (140 * density.density).toInt()
        m.easeCamera(CameraUpdateFactory.newLatLngBounds(bounds, pad, top, pad, bottomPaddingPx + pad), 600)
    }

    // Yönlendirmede araç arkasından eğik görünüm; aksi halde düz takip.
    LaunchedEffect(map, isNavigating, followRequest) {
        val m = map ?: return@LaunchedEffect
        if (route != null && !isNavigating && followRequest == 0) return@LaunchedEffect
        follow(m, isNavigating)
    }

    AndroidView(factory = { mapView }, modifier = modifier)
}

private fun loadStyle(context: Context, map: MapLibreMap, url: String, navigating: Boolean, done: (Style) -> Unit) {
    map.setStyle(Style.Builder().fromUri(url)) { s ->
        addRouteLayers(s)
        applyTraffic(s)
        activateLocation(context, map, s)
        if (navigating) follow(map, true)
        done(s)
    }
}

/** TomTom trafik renklerini ayara göre ekler ya da kaldırır; rota çizgilerinin altında durur. */
internal fun applyTraffic(style: Style) {
    style.removeLayer("traffic")
    style.removeSource("traffic")
    val key = TomTom.key ?: return
    if (!Settings.showTraffic.value) return
    style.addSource(RasterSource("traffic", TileSet("2.2.0", TomTom.flowTiles(key)), 256))
    style.addLayerBelow(RasterLayer("traffic", "traffic"), "alternatives-line")
}

internal fun addRouteLayers(style: Style) {
    style.addSource(GeoJsonSource("alternatives"))
    style.addSource(GeoJsonSource("route"))
    style.addSource(GeoJsonSource("destination"))
    style.addSource(GeoJsonSource("parked"))
    style.addSource(GeoJsonSource("peers"))
    style.addSource(GeoJsonSource("reports"))
    style.addSource(GeoJsonSource("mola"))
    style.addLayer(
        LineLayer("alternatives-line", "alternatives").withProperties(
            lineColor(android.graphics.Color.parseColor("#9AA9B5")),
            lineWidth(6f),
            lineCap(Property.LINE_CAP_ROUND),
            lineJoin(Property.LINE_JOIN_ROUND),
        )
    )
    style.addLayer(
        LineLayer("route-casing", "route").withProperties(
            lineColor(Brand.Blue.toArgb()),
            lineWidth(10f),
            lineCap(Property.LINE_CAP_ROUND),
            lineJoin(Property.LINE_JOIN_ROUND),
        )
    )
    style.addLayer(
        LineLayer("route-line", "route").withProperties(
            lineColor(Brand.Cyan.toArgb()),
            lineWidth(6f),
            lineCap(Property.LINE_CAP_ROUND),
            lineJoin(Property.LINE_JOIN_ROUND),
        )
    )
    style.addSource(GeoJsonSource("route-traffic"))
    style.addLayer(
        LineLayer("route-traffic-line", "route-traffic").withProperties(
            lineColor(Expression.match(Expression.get("level"), Expression.literal(2),
                Expression.color(android.graphics.Color.parseColor("#D32F2F")),
                Expression.color(android.graphics.Color.parseColor("#F57C00")))),
            lineWidth(6f),
            lineCap(Property.LINE_CAP_ROUND),
            lineJoin(Property.LINE_JOIN_ROUND),
        )
    )
    style.addLayer(
        CircleLayer("parked-dot", "parked").withProperties(
            circleRadius(11f),
            circleColor(Brand.Bronze.toArgb()),
            circleStrokeColor(Brand.Navy.toArgb()),
            circleStrokeWidth(4f),
        )
    )
    style.addLayer(
        CircleLayer("peers-dot", "peers").withProperties(
            circleRadius(10f),
            circleColor(android.graphics.Color.parseColor("#2E7D32")),
            circleStrokeColor(android.graphics.Color.WHITE),
            circleStrokeWidth(3f),
        )
    )
    style.addLayer(
        CircleLayer("reports-dot", "reports").withProperties(
            circleRadius(11f),
            circleColor(
                Expression.match(Expression.get("tur"), Expression.literal("polis"),
                    Expression.color(android.graphics.Color.parseColor("#1565C0")),
                    Expression.color(android.graphics.Color.parseColor("#F57C00")))
            ),
            circleStrokeColor(android.graphics.Color.WHITE),
            circleStrokeWidth(3f),
        )
    )
    style.addLayer(
        SymbolLayer("reports-label", "reports").withProperties(
            textField(Expression.get("etiket")),
            textFont(arrayOf("Noto Sans Bold")),
            textSize(13f),
            textOffset(arrayOf(0f, 1.4f)),
            textColor(android.graphics.Color.WHITE),
            textHaloColor(android.graphics.Color.BLACK),
            textHaloWidth(1.5f),
        )
    )
    style.addLayer(
        CircleLayer("mola-dot", "mola").withProperties(
            circleRadius(11f),
            circleColor(android.graphics.Color.parseColor("#7B1FA2")),
            circleStrokeColor(android.graphics.Color.WHITE),
            circleStrokeWidth(3f),
        )
    )
    style.addLayer(
        SymbolLayer("mola-label", "mola").withProperties(
            textField(Expression.get("etiket")),
            textFont(arrayOf("Noto Sans Bold")),
            textSize(13f),
            textOffset(arrayOf(0f, 1.4f)),
            textColor(android.graphics.Color.WHITE),
            textHaloColor(android.graphics.Color.BLACK),
            textHaloWidth(1.5f),
        )
    )
    style.addLayer(
        CircleLayer("destination-dot", "destination").withProperties(
            circleRadius(9f),
            circleColor(Brand.Bronze.toArgb()),
            circleStrokeColor(android.graphics.Color.WHITE),
            circleStrokeWidth(3f),
        )
    )
}

@SuppressLint("MissingPermission")
internal fun activateLocation(context: Context, map: MapLibreMap, style: Style) {
    val component = map.locationComponent
    // Konum, uygulamanın kendi tek konum kaynağından gelir (çift GPS kullanımı olmasın).
    component.activateLocationComponent(
        LocationComponentActivationOptions.builder(context, style)
            .useDefaultLocationEngine(false)
            .build()
    )
    component.isLocationComponentEnabled = true
    component.renderMode = RenderMode.COMPASS
    component.cameraMode = CameraMode.TRACKING
    component.zoomWhileTracking(15.0)
}

internal fun follow(map: MapLibreMap, navigating: Boolean) {
    val component = map.locationComponent
    if (navigating) {
        component.renderMode = RenderMode.GPS
        component.cameraMode = CameraMode.TRACKING_GPS
        component.zoomWhileTracking(17.0)
        component.tiltWhileTracking(45.0)
    } else {
        component.renderMode = RenderMode.COMPASS
        component.cameraMode = CameraMode.TRACKING
        component.tiltWhileTracking(0.0)
        component.zoomWhileTracking(15.0)
    }
}

internal fun lineFeature(route: NavRoute): Feature =
    Feature.fromGeometry(LineString.fromLngLats(route.points.map { Point.fromLngLat(it.second, it.first) }))

internal fun featureOf(route: NavRoute?): FeatureCollection =
    FeatureCollection.fromFeatures(listOfNotNull(route?.let { lineFeature(it) }))
