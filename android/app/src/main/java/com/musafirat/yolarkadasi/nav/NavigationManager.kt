package com.musafirat.yolarkadasi.nav

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.Place
import com.musafirat.yolarkadasi.net.RoadReports
import com.musafirat.yolarkadasi.net.IbbTraffic
import com.musafirat.yolarkadasi.net.Router
import com.musafirat.yolarkadasi.net.TomTom
import com.musafirat.yolarkadasi.store.Favorites
import com.musafirat.yolarkadasi.store.Predictor
import com.musafirat.yolarkadasi.store.PreferredRoutes
import com.musafirat.yolarkadasi.store.Trips
import com.musafirat.yolarkadasi.store.Vehicles
import com.musafirat.yolarkadasi.store.Settings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max

/**
 * Uygulamanın navigasyon durumu (iOS'taki NavigationManager'ın karşılığı).
 *
 * `stops` sırayla gidilecek yerlerdir: önce ara noktalar, en sonda asıl hedef. `route` her zaman ilk durağa gider.
 * `upcomingIndex`, sıradaki manevranın adımıdır.
 */
@SuppressLint("StaticFieldLeak") // Yalnızca uygulama bağlamı tutulur.
object NavigationManager {
    var location by mutableStateOf<Location?>(null)
        private set
    var stops by mutableStateOf<List<Place>>(emptyList())
        private set
    var route by mutableStateOf<NavRoute?>(null)
        private set
    var alternatives by mutableStateOf<List<NavRoute>>(emptyList())
        private set
    /** Önizlemede, buradan oraya alışkanlık hâline gelmiş yolu izleyen seçenek (varsa `alternatives` içinde). */
    var preferredRoute by mutableStateOf<NavRoute?>(null)
        private set
    var isNavigating by mutableStateOf(false)
        private set
    /** Yönlendirme sırasında "Alternatif rota" ile bulunan, şimdiki rotadan farklı seçenekler. */
    var detours by mutableStateOf<List<NavRoute>>(emptyList())
        private set
    var isWalking by mutableStateOf(false)
        private set
    var upcomingIndex by mutableIntStateOf(0)
        private set
    var distanceToManeuver by mutableDoubleStateOf(0.0)
        private set
    /** Benzinlik / şarj durağına varıldı: "Ne kadar aldın?" sorulsun. */
    var askFuelLog by mutableStateOf(false)
    /** Benzinlik ya da şarj listesinden seçilen duraklar. */
    val fuelStops = mutableSetOf<Place>()
    /** 2 saatten uzun sürüşte mola önerisi gösterilsin mi. */
    var suggestBreak by mutableStateOf(false)
    private var drivingSince: Long? = null
    private var stoppedSince: Long? = null

    val destination: Place? get() = stops.lastOrNull()

    val upcomingStep: NavRoute.Step?
        get() = route?.takeIf { isNavigating }?.steps?.getOrNull(upcomingIndex)

    /** Sıradaki durağa kalan mesafe (metre). */
    val remainingDistance: Double
        get() {
            val route = route ?: return 0.0
            if (!isNavigating) return route.distance
            return distanceToManeuver + route.steps.drop(upcomingIndex).sumOf { it.distance }
        }

    /** Sıradaki durağa kalan süre (saniye); kalan mesafeyle orantılı azalır. */
    val remainingTime: Double?
        get() {
            val route = route ?: return null
            val ratio = if (route.distance > 0) remainingDistance / route.distance else 1.0
            return route.duration * ratio
        }

    /** Tahmini varış (epoch ms). */
    val eta: Long?
        get() = remainingTime?.let { System.currentTimeMillis() + (it * 1000).toLong() }

    private lateinit var context: Context
    private lateinit var locationManager: LocationManager
    private lateinit var speech: SpeechGuide
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var announcedApproach = false
    private var isRerouting = false
    private var lastReroute = 0L
    private var lastOffRouteCheck = 0L
    /** Rota çizgisinde en son üstünde olunan parça; ilerleme hep ileri doğru aranır. */
    private var progressSegment = 0
    private var listening = false
    private var appVisible = true
    /** Android Auto ekranı açık: uygulama arkadayken de konum dinlensin. */
    var carActive = false
        set(value) {
            field = value
            listen()
        }

    val hasTurkishVoice: Boolean get() = speech.hasTurkishVoice

    fun init(context: Context) {
        this.context = context.applicationContext
        locationManager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        speech = SpeechGuide(this.context)
    }

    /** Varsayılan tür kullanıcının dokunuşuna yanıttır; uyarılar `VoiceKind.Warning` ile çağırmalı. */
    fun say(text: String, kind: VoiceKind = VoiceKind.Feedback) = speech.speak(text, kind)

    /** Sesli bildirim modunu değiştirir. Sessize alınca o an okunan cümle de susar. */
    fun setVoiceMode(mode: VoiceMode) {
        Settings.voiceMode = mode
        speech.stop()
        if (mode != VoiceMode.Silent) speech.speak("Sesli bildirim: ${mode.title}.", VoiceKind.Feedback)
    }

    // region Rota

    /** Hedefe araç ya da yürüyüş rotası hesaplar ve önizleme olarak gösterir. */
    suspend fun preview(place: Place, walking: Boolean) {
        val from = location ?: throw IllegalStateException("Konum henüz bulunamadı.")
        val routes = routeBetween(listOf(from.latitude to from.longitude, place.latitude to place.longitude),
            walking, alternates = 2)
        end()
        isWalking = walking
        stops = listOf(place)
        route = routes.first()
        alternatives = routes
        Favorites.addRecent(place)
        if (!walking) scope.launch { suggestPreferredRoute(place, from.latitude to from.longitude, routes) }
    }

    /** Aynı yere aynı yoldan en az iki kez gidildiyse o yolu "Tercih ettiğiniz rota" olarak öne çıkarır. */
    private suspend fun suggestPreferredRoute(place: Place, from: Pair<Double, Double>, options: List<NavRoute>) {
        if (!Settings.learnRoutes.value) return
        val track = PreferredRoutes.habitualTrack(from, place.latitude to place.longitude) ?: return
        val preferred = PreferredRoutes.routeFollowing(track, options, from, place,
            Settings.avoidTolls.value, Settings.avoidHighways.value) ?: return
        // Bu arada başka yere rota istendiyse ya da yola çıkıldıysa dokunma.
        if (isNavigating || stops != listOf(place) || alternatives.firstOrNull() !== options.first()) return
        if (alternatives.none { it === preferred }) alternatives = listOf(preferred) + alternatives
        preferredRoute = preferred
        // Kullanıcı henüz başka seçeneğe geçmediyse alışık olduğu yolu seç.
        if (route === options.first()) route = preferred
    }

    /** Mevcut rotaya, asıl hedeften önce uğranacak bir ara nokta ekler. */
    suspend fun addWaypoint(place: Place) {
        val newRoute = calculateRoute(place)
        stops = listOf(place) + stops
        // Ara noktalı yolculuk alışılmış yolu temsil etmez.
        PreferredRoutes.discard()
        alternatives = emptyList()
        preferredRoute = null
        if (isNavigating) begin(newRoute, "Ara nokta eklendi.") else route = newRoute
    }

    private suspend fun routeBetween(points: List<Pair<Double, Double>>, walking: Boolean, alternates: Int = 0) =
        Router.route(points, walking, alternates,
            avoidTolls = Settings.avoidTolls.value, avoidHighways = Settings.avoidHighways.value)
            .let {
                when {
                    walking -> it
                    TomTom.key != null -> TomTom.adjust(points, it)
                    else -> IbbTraffic.adjust(it)
                }
            }

    /** Önizlemede başka bir rota seçeneğine geçer. */
    fun select(option: NavRoute) {
        if (!isNavigating && option in alternatives) route = option
    }

    fun start() {
        val route = route ?: return
        if (route.steps.isEmpty()) return
        isNavigating = true
        alternatives = emptyList()
        preferredRoute = null
        // Pil: en sık konum güncellemesi yalnızca yönlendirme sırasında.
        listen()
        ContextCompat.startForegroundService(context, Intent(context, NavigationService::class.java))
        Trips.begin(destination?.name ?: "Hedef", isWalking)
        if (isWalking) PreferredRoutes.discard() else PreferredRoutes.begin()
        drivingSince = System.currentTimeMillis()
        stoppedSince = null
        begin(route, "Rota başladı.")
    }

    /** Kayıtlı bir rotayı internet gerekmeden başlatır. */
    fun startSaved(saved: NavRoute, place: Place) {
        end()
        isWalking = saved.isWalking
        stops = listOf(place)
        route = saved
        start()
    }

    /** Yönlendirmeyi bitirir ve rotayı temizler. */
    fun end() {
        val wasNavigating = isNavigating
        isNavigating = false
        route = null
        stops = emptyList()
        alternatives = emptyList()
        preferredRoute = null
        detours = emptyList()
        RoadReports.clear()
        SpeedMonitor.reset()
        PreferredRoutes.discard()
        Trips.finish()?.let { if (!it.walking) Vehicles.addDistance(it.distance) }
        if (wasNavigating) {
            context.stopService(Intent(context, NavigationService::class.java))
            listen()
        }
    }

    private suspend fun calculateRoute(to: Place): NavRoute {
        val from = location ?: throw IllegalStateException("Konum yok")
        return routeBetween(listOf(from.latitude to from.longitude, to.latitude to to.longitude), isWalking).first()
    }

    /**
     * Yönlendirme sırasında bulunduğun yerden sıradaki durağa başka rotalar arar.
     * Şimdiki rotaya benzeyenler (mesafe farkı %3'ten az) elenir. Bulunamazsa boş döner.
     */
    suspend fun findDetours(): List<NavRoute> {
        val target = stops.firstOrNull() ?: return emptyList()
        val from = location ?: return emptyList()
        if (!isNavigating) return emptyList()
        val routes = routeBetween(listOf(from.latitude to from.longitude, target.latitude to target.longitude),
            isWalking, alternates = 2)
        val current = remainingDistance
        detours = routes.filter { abs(it.distance - current) > max(current * 0.03, 100.0) }
        return detours
    }

    /** "Alternatif rota"dan seçilen rotaya geçer. */
    fun switchTo(detour: NavRoute) {
        if (!isNavigating || detour !in detours) return
        detours = emptyList()
        begin(detour, "Alternatif rotaya geçildi.")
    }

    /** Alternatif rotanın şimdiki rotaya göre süre farkı: "+4 dk", "−2 dk", "aynı süre". */
    fun timeDifference(detour: NavRoute): String {
        val eta = eta ?: return ""
        val minutes = Math.round((System.currentTimeMillis() + detour.duration * 1000 - eta) / 60_000.0).toInt()
        return when {
            minutes == 0 -> "aynı süre"
            minutes > 0 -> "+$minutes dk"
            else -> "−${-minutes} dk"
        }
    }

    private fun begin(route: NavRoute, intro: String) {
        this.route = route
        if (!isWalking) SpeedMonitor.prepare(route)
        // İlk adım başlangıç noktasıdır ("... yönünde ilerleyin").
        upcomingIndex = if (route.steps.size > 1) 1 else 0
        progressSegment = 0
        val step = route.steps[upcomingIndex]
        distanceToManeuver = location?.let { Geo.distance(it.latitude, it.longitude, step.latitude, step.longitude) }
            ?: step.distance
        announcedApproach = distanceToManeuver < approachDistance
        speech.speak("$intro ${Geo.spoken(distanceToManeuver)} sonra ${spokenInstruction(step)}".trim(),
            callKind(step, announcedApproach))
        NavigationService.refresh(context)
    }

    /** Bir durağa varıldı: ara noktaysa sıradakine devam et, asıl hedefse bitir. */
    private fun arrivedAtStop() {
        stops.firstOrNull()?.let { if (fuelStops.remove(it)) askFuelLog = true }
        if (stops.size <= 1) {
            val arrived = destination
            speech.speak("Hedefe ulaştınız.", VoiceKind.Route)
            PreferredRoutes.finish()
            end()
            arrived?.let {
                Favorites.recordArrival(it)
                Predictor.record(it)
            }
            return
        }
        stops = stops.drop(1)
        speech.speak("Ara noktaya ulaştınız. Rota ${stops[0].name} için hesaplanıyor.", VoiceKind.Route)
        val next = stops[0]
        scope.launch {
            try {
                val newRoute = calculateRoute(next)
                if (isNavigating) begin(newRoute, "")
            } catch (e: Exception) {
                speech.speak("Rota hesaplanamadı.", VoiceKind.Route)
            }
        }
    }

    // endregion

    // region Konum

    /** Konum izni verilince ve uygulama öne/arkaya geçince çağrılır. */
    fun setAppVisible(visible: Boolean) {
        appVisible = visible
        listen()
    }

    private val listener = LocationListener { handle(it) }

    /**
     * Konum dinlemeyi duruma göre ayarlar. Yönlendirme yokken uygulama arka plandaysa GPS tamamen kapanır;
     * öndeyken seyrek güncelleme yeterli.
     */
    @SuppressLint("MissingPermission")
    fun listen() {
        if (!::locationManager.isInitialized) return
        if (listening) {
            locationManager.removeUpdates(listener)
            listening = false
        }
        if (!isNavigating && !appVisible && !carActive) return
        if (!LocationPermission.granted(context)) return
        val provider = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            locationManager.hasProvider(LocationManager.FUSED_PROVIDER)) LocationManager.FUSED_PROVIDER
        else LocationManager.GPS_PROVIDER
        val (interval, minDistance) = if (isNavigating) 1000L to 0f else 3000L to 15f
        try {
            if (location == null) {
                listOf(provider, LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER)
                    .firstNotNullOfOrNull { runCatching { locationManager.getLastKnownLocation(it) }.getOrNull() }
                    ?.let { location = it }
            }
            locationManager.requestLocationUpdates(provider, interval, minDistance, listener, Looper.getMainLooper())
            listening = true
        } catch (e: Exception) {
            listening = false
        }
    }

    private fun handle(location: Location) {
        this.location = location
        val route = route ?: return
        if (!isNavigating || upcomingIndex >= route.steps.size) return

        if (!isWalking) {
            SpeedMonitor.update(location)
            checkBreak(location)
            RoadReports.update(location) { speech.speak(it, VoiceKind.Warning) }
        }
        Trips.add(location)
        if (!isWalking) PreferredRoutes.add(location)

        // Durağın yanına gelindiyse rota sonu biraz uzakta kalsa da varılmış say.
        val arrivalRadius = if (isWalking) 25.0 else 50.0
        val stop = stops.firstOrNull()
        if (stop != null && Geo.distance(location.latitude, location.longitude, stop.latitude, stop.longitude) < arrivalRadius) {
            arrivedAtStop()
            return
        }

        // Manevra noktasının yakınından geçilmediyse (GPS sapması, köşe dönme) sıra takılı kalmasın:
        // rota çizgisinde geçilen manevraları atla.
        if (location.hasAccuracy() && location.accuracy < 50) {
            val segment = Geo.segmentNear(location.latitude, location.longitude, route.points, progressSegment,
                max(25.0, location.accuracy.toDouble()))
            if (segment != null) {
                progressSegment = segment
                val starts = route.stepPointIndices
                var next = upcomingIndex
                while (next < route.steps.size - 1 && starts[next] <= segment) next++
                if (next > upcomingIndex) {
                    upcomingIndex = next
                    val skippedTo = route.steps[next]
                    distanceToManeuver = Geo.distance(location.latitude, location.longitude, skippedTo.latitude, skippedTo.longitude)
                    announcedApproach = distanceToManeuver < approachDistance
                    speech.speak("${Geo.spoken(distanceToManeuver)} sonra ${spokenInstruction(skippedTo)}",
                        callKind(skippedTo, announcedApproach))
                }
            }
        }

        val step = route.steps[upcomingIndex]
        distanceToManeuver = Geo.distance(location.latitude, location.longitude, step.latitude, step.longitude)

        // Hızlı giderken güncellemeler arasında manevra noktası kaçmasın diye eşik hızla büyür.
        val isLastStep = upcomingIndex == route.steps.size - 1
        val reachedThreshold = if (isLastStep) arrivalRadius else if (isWalking) 15.0 else max(30.0, location.speed * 2.0)
        val now = System.currentTimeMillis()
        if (distanceToManeuver < reachedThreshold) {
            if (isLastStep) {
                arrivedAtStop()
                return
            }
            upcomingIndex += 1
            val next = route.steps[upcomingIndex]
            distanceToManeuver = step.distance
            announcedApproach = step.distance < approachDistance
            speech.speak("${Geo.spoken(step.distance)} sonra ${spokenInstruction(next)}", callKind(next, announcedApproach))
        } else if (!announcedApproach && distanceToManeuver < approachDistance) {
            announcedApproach = true
            speech.speak("${Geo.spoken(distanceToManeuver)} sonra ${spokenInstruction(step)}", callKind(step, true))
        } else if (location.accuracy < 50 && now - lastOffRouteCheck > 3000) {
            // Rota çizgisini taramak uzun rotalarda pahalı; 3 saniyede bir yeterli.
            lastOffRouteCheck = now
            val off = Geo.distanceToPolyline(location.latitude, location.longitude, route.points)
            if (off > (if (isWalking) 40 else 60)) reroute()
        }
        NavigationService.refresh(context)
    }

    /** 2 saat aralıksız sürüşte mola önerir. 10 dakikadan uzun durmak molayı sayılır. */
    private fun checkBreak(location: Location) {
        val now = System.currentTimeMillis()
        if (location.hasSpeed() && location.speed < 1) {
            val since = stoppedSince ?: now
            stoppedSince = since
            if (now - since > 10 * 60_000) drivingSince = now
        } else {
            stoppedSince = null
        }
        val since = drivingSince ?: return
        if (!Settings.breakReminder.value || now - since < 2 * 3600_000) return
        drivingSince = now
        suggestBreak = true
        speech.speak("İki saattir yoldasın. Mola vermek ister misin?", VoiceKind.Warning)
    }

    private fun reroute() {
        val target = stops.firstOrNull() ?: return
        val now = System.currentTimeMillis()
        if (isRerouting || now - lastReroute < 15_000) return
        isRerouting = true
        lastReroute = now
        speech.speak("Rota yeniden hesaplanıyor.", VoiceKind.Route)
        scope.launch {
            try {
                val newRoute = calculateRoute(target)
                if (isNavigating) begin(newRoute, "")
            } catch (_: Exception) {
            } finally {
                isRerouting = false
            }
        }
    }

    // endregion

    /** Manevradan bu kadar önce bir kez daha hatırlatılır. */
    private val approachDistance: Double get() = if (isWalking) 50.0 else 150.0

    private val turkish = Locale("tr", "TR")

    /** "Sağa dönün." → "sağa dönün" (mesafeden sonra okunacak). */
    /** Manevraya yakınken yapılan anons son anonstur; "Sadece kritik dönüşler" modu yalnız onu okur. */
    private fun callKind(step: NavRoute.Step, final: Boolean): VoiceKind = when {
        !final -> VoiceKind.EarlyCall
        isCriticalManeuver(step.type) -> VoiceKind.CriticalFinalCall
        else -> VoiceKind.FinalCall
    }

    private fun spokenInstruction(step: NavRoute.Step): String =
        step.instruction.trimEnd('.').replaceFirstChar { it.lowercase(turkish) }
}
