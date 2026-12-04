package com.musafirat.yolarkadasi.car

import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.CarIcon
import androidx.car.app.model.DateTimeWithZone
import androidx.car.app.model.Distance
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.SearchTemplate
import androidx.car.app.model.Template
import androidx.car.app.navigation.model.Maneuver
import androidx.car.app.navigation.model.NavigationTemplate
import androidx.car.app.navigation.model.RoutingInfo
import androidx.car.app.navigation.model.Step
import androidx.car.app.navigation.model.TravelEstimate
import androidx.core.graphics.drawable.IconCompat
import androidx.lifecycle.lifecycleScope
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.R
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.net.PlaceSearch
import com.musafirat.yolarkadasi.parking.ParkingStore
import com.musafirat.yolarkadasi.store.Favorites
import com.musafirat.yolarkadasi.ui.turnIcon
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.TimeZone

private fun distance(meters: Double): Distance =
    if (meters >= 1000) Distance.create(meters / 1000, Distance.UNIT_KILOMETERS)
    else Distance.create(((meters / 10).toInt() * 10).toDouble(), Distance.UNIT_METERS)

/** Rotayı hesaplayıp yönlendirmeyi başlatır; araç ekranında hata gösterir. */
private fun Screen.go(place: Place, walking: Boolean = false, then: () -> Unit = {}) {
    lifecycleScope.launch {
        try {
            NavigationManager.preview(place, walking)
            NavigationManager.start()
            then()
        } catch (_: Exception) {
            CarToast.makeText(carContext, "Rota bulunamadı", CarToast.LENGTH_LONG).show()
        }
    }
}

/** Ana araç ekranı: harita + yönlendirme bilgisi. */
class CarNavScreen(carContext: CarContext) : Screen(carContext) {
    override fun onGetTemplate(): Template {
        val nav = NavigationManager
        val builder = NavigationTemplate.Builder()
        val strip = ActionStrip.Builder()
        if (nav.isNavigating) {
            strip.addAction(Action.Builder().setTitle("Bitir").setOnClickListener { nav.end() }.build())
            val step = nav.upcomingStep
            if (step != null) {
                val type = maneuverType(step.turn, step.roundaboutExit)
                val maneuver = Maneuver.Builder(type)
                    .apply { if (type == Maneuver.TYPE_ROUNDABOUT_ENTER_AND_EXIT_CCW) setRoundaboutExitNumber(step.roundaboutExit) }
                    .setIcon(CarIcon.Builder(IconCompat.createWithResource(carContext, turnIcon(step.turn))).build())
                    .build()
                builder.setNavigationInfo(
                    RoutingInfo.Builder()
                        .setCurrentStep(Step.Builder(step.instruction).setManeuver(maneuver).build(), distance(nav.distanceToManeuver))
                        .build()
                )
            }
            val eta = nav.eta
            val route = nav.route
            if (eta != null && route != null) {
                val remaining = ((eta - System.currentTimeMillis()) / 1000).coerceAtLeast(0)
                builder.setDestinationTravelEstimate(
                    TravelEstimate.Builder(distance(nav.remainingDistance), DateTimeWithZone.create(eta, TimeZone.getDefault()))
                        .setRemainingTimeSeconds(remaining)
                        .build()
                )
            }
        } else {
            strip.addAction(Action.Builder().setTitle("Hedefler").setOnClickListener {
                screenManager.push(CarDestinationsScreen(carContext))
            }.build())
            strip.addAction(Action.Builder().setTitle("Ara").setOnClickListener {
                screenManager.push(CarSearchScreen(carContext))
            }.build())
        }
        return builder.setActionStrip(strip.build()).build()
    }

    private fun maneuverType(turn: NavRoute.Turn, roundaboutExit: Int) = when (turn) {
        NavRoute.Turn.Left -> Maneuver.TYPE_TURN_NORMAL_LEFT
        NavRoute.Turn.Right -> Maneuver.TYPE_TURN_NORMAL_RIGHT
        NavRoute.Turn.SlightLeft -> Maneuver.TYPE_TURN_SLIGHT_LEFT
        NavRoute.Turn.SlightRight -> Maneuver.TYPE_TURN_SLIGHT_RIGHT
        NavRoute.Turn.SharpLeft -> Maneuver.TYPE_TURN_SHARP_LEFT
        NavRoute.Turn.SharpRight -> Maneuver.TYPE_TURN_SHARP_RIGHT
        NavRoute.Turn.KeepLeft -> Maneuver.TYPE_KEEP_LEFT
        NavRoute.Turn.KeepRight -> Maneuver.TYPE_KEEP_RIGHT
        NavRoute.Turn.ExitLeft -> Maneuver.TYPE_OFF_RAMP_NORMAL_LEFT
        NavRoute.Turn.ExitRight -> Maneuver.TYPE_OFF_RAMP_NORMAL_RIGHT
        NavRoute.Turn.UTurn -> Maneuver.TYPE_U_TURN_LEFT
        NavRoute.Turn.Arrive -> Maneuver.TYPE_DESTINATION
        // Türkiye'de sağdan trafik: döner kavşak saat yönünün tersine.
        NavRoute.Turn.Roundabout ->
            if (roundaboutExit > 0) Maneuver.TYPE_ROUNDABOUT_ENTER_AND_EXIT_CCW else Maneuver.TYPE_ROUNDABOUT_ENTER_CCW
        NavRoute.Turn.Straight -> Maneuver.TYPE_STRAIGHT
    }
}

/** Ev, iş, araç, sık kullanılanlar ve son gidilenler. */
class CarDestinationsScreen(carContext: CarContext) : Screen(carContext) {
    override fun onGetTemplate(): Template {
        val items = ItemList.Builder().setNoItemsMessage("Kayıtlı yer yok. Telefondan ev, iş ya da favori ekle.")
        val places = buildList {
            Favorites.home?.let { add(it to false) }
            Favorites.work?.let { add(it to false) }
            ParkingStore.parkedCar?.let { add(Place("Aracım", "Park yeri", it.latitude, it.longitude) to true) }
            Favorites.favorites.forEach { add(it to false) }
            Favorites.recents.filterNot { r -> Favorites.favorites.contains(r) }.take(6).forEach { add(it to false) }
        }
        places.take(6).forEach { (place, walking) ->
            items.addItem(
                Row.Builder().setTitle(place.name)
                    .apply { if (place.subtitle.isNotBlank()) addText(place.subtitle) }
                    .setOnClickListener { go(place, walking) { screenManager.popToRoot() } }
                    .build()
            )
        }
        @Suppress("DEPRECATION")
        return ListTemplate.Builder().setTitle("Hedefler").setHeaderAction(Action.BACK)
            .setSingleList(items.build()).build()
    }
}

class CarSearchScreen(carContext: CarContext) : Screen(carContext) {
    private var results: List<Place> = emptyList()
    private var loading = false
    private var job: Job? = null

    override fun onGetTemplate(): Template {
        val builder = SearchTemplate.Builder(object : SearchTemplate.SearchCallback {
            override fun onSearchTextChanged(searchText: String) = search(searchText, delayMs = 500)
            override fun onSearchSubmitted(searchText: String) = search(searchText, delayMs = 0)
        }).setHeaderAction(Action.BACK).setShowKeyboardByDefault(true).setSearchHint("Nereye?")
        if (loading) {
            builder.setLoading(true)
        } else {
            val items = ItemList.Builder().setNoItemsMessage("Bir yer adı yaz")
            results.take(6).forEach { place ->
                items.addItem(
                    Row.Builder().setTitle(place.name)
                        .apply { if (place.subtitle.isNotBlank()) addText(place.subtitle) }
                        .setOnClickListener { go(place) { screenManager.popToRoot() } }
                        .build()
                )
            }
            builder.setItemList(items.build())
        }
        return builder.build()
    }

    private fun search(text: String, delayMs: Long) {
        job?.cancel()
        if (text.trim().length < 3) return
        job = lifecycleScope.launch {
            delay(delayMs)
            loading = true
            invalidate()
            val here = NavigationManager.location
            results = runCatching { PlaceSearch.search(text.trim(), here?.latitude, here?.longitude) }.getOrDefault(emptyList())
            loading = false
            invalidate()
        }
    }
}
