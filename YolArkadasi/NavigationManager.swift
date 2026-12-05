import CoreLocation
import MapKit
import Observation

/// Telefon ve CarPlay ekranlarının paylaştığı navigasyon durumu.
///
/// Her adımın talimatı, o adımın başındaki manevrayı anlatır. `upcomingIndex`, sıradaki manevranın adımıdır.
/// `stops` sırayla gidilecek yerlerdir: önce ara noktalar, en sonda asıl hedef. `route` her zaman ilk durağa gider.
@MainActor
@Observable
final class NavigationManager: NSObject, CLLocationManagerDelegate {
    static let shared = NavigationManager()

    private(set) var location: CLLocation?
    private(set) var stops: [Place] = []
    private(set) var route: NavRoute?
    private(set) var isNavigating = false
    private(set) var upcomingIndex = 0
    private(set) var distanceToManeuver: CLLocationDistance = 0
    private(set) var transportType: MKDirectionsTransportType = .automobile
    /// Önizlemedeki rota seçenekleri (ilki MapKit'in önerdiği). Yönlendirme başlayınca boşalır.
    private(set) var alternatives: [NavRoute] = []
    /// Önizlemede, buradan oraya alışkanlık hâline gelmiş yolu izleyen seçenek (varsa `alternatives` içinde).
    private(set) var preferredRoute: NavRoute?
    /// Yönlendirme sırasında "Alternatif rota" ile bulunan, şimdiki rotadan farklı seçenekler.
    private(set) var detours: [NavRoute] = []
    /// 2 saatten uzun sürüşte mola önerisi gösterilsin mi.
    var suggestBreak = false
    /// Benzinlik / şarj durağına varıldı: "Ne kadar aldın?" sorulsun.
    var askFuelLog = false
    /// Benzinlik ya da şarj listesinden seçilen durakların kimlikleri.
    @ObservationIgnored var fuelStops: Set<UUID> = []

    /// CarPlay ekranı durum değişikliklerini buradan dinler.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let locationManager = CLLocationManager()
    @ObservationIgnored private let speech = SpeechGuide()
    @ObservationIgnored private var announcedApproach = false
    @ObservationIgnored private var isRerouting = false
    @ObservationIgnored private var lastReroute = Date.distantPast
    @ObservationIgnored private var lastOffRouteCheck = Date.distantPast
    @ObservationIgnored private var drivingSince: Date?
    @ObservationIgnored private var stoppedSince: Date?
    /// Son güncel süre tahmini ve o an sıradaki durağa kalan mesafe.
    @ObservationIgnored private var liveEstimate: (time: TimeInterval, distance: CLLocationDistance)?
    @ObservationIgnored private var lastEstimateRefresh = Date.distantPast
    @ObservationIgnored private var isRefreshingEstimate = false
    /// Rota çizgisinde en son üstünde olunan parça; ilerleme hep ileri doğru aranır.
    @ObservationIgnored private var progressSegment = 0

    /// Asıl hedef (son durak).
    var destination: Place? { stops.last }

    /// Asıl hedefe değil, sıradaki durağa kalan mesafe.
    var remainingDistance: CLLocationDistance {
        guard let route else { return 0 }
        guard isNavigating else { return route.distance }
        return distanceToManeuver + route.steps.dropFirst(upcomingIndex).reduce(0) { $0 + $1.distance }
    }

    /// Sıradaki durağa kalan süre. Yolda giderken Apple'ın güncel trafikli tahmini düzenli yenilenir;
    /// iki yenileme arasında kalan mesafeyle orantılı azalır.
    var remainingTime: TimeInterval? {
        guard let route else { return nil }
        if isNavigating, let liveEstimate, liveEstimate.distance > 0 {
            return liveEstimate.time * min(1, remainingDistance / liveEstimate.distance)
        }
        let ratio = route.distance > 0 ? remainingDistance / route.distance : 1
        return route.expectedTravelTime * ratio
    }

    /// Tahmini varış saati (sıradaki durağa).
    var eta: Date? {
        remainingTime.map { Date().addingTimeInterval($0) }
    }

    var upcomingStep: NavRoute.Step? {
        guard isNavigating, let route, upcomingIndex < route.steps.count else { return nil }
        return route.steps[upcomingIndex]
    }

    private override init() {
        super.init()
        locationManager.delegate = self
        useIdleAccuracy()
        locationManager.activityType = .automotiveNavigation
        // İlk açılışta izin, rehberde nedeni anlatıldıktan sonra istenir.
        if SettingsStore.shared.onboardingDone { requestLocationPermission() }
    }

    func requestLocationPermission() {
        locationManager.requestWhenInUseAuthorization()
    }

    /// Varsayılan tür kullanıcının dokunuşuna yanıttır; uyarılar `.warning` ile çağırmalı.
    func say(_ text: String, kind: VoiceKind = .feedback) {
        speech.speak(text, kind: kind)
    }

    /// Sesli bildirim modunu değiştirir. Sessize alınca o an okunan cümle de susar.
    func setVoiceMode(_ mode: VoiceMode) {
        SettingsStore.shared.voiceMode = mode
        speech.stop()
        guard mode != .silent else { return }
        speech.speak("Sesli bildirim: \(mode.title).", kind: .feedback)
    }

    // MARK: - Rota

    /// Hedefe araç ya da yürüyüş rotası hesaplar ve önizleme olarak gösterir.
    func preview(to place: Place, by transportType: MKDirectionsTransportType) async throws {
        let routes = try await calculateRoutes(to: place, by: transportType, alternates: true)
        end()
        self.transportType = transportType
        stops = [place]
        route = routes[0]
        alternatives = routes
        FavoritesStore.shared.addRecent(place)
        onChange?()
        if transportType == .automobile { Task { await suggestPreferredRoute(to: place, options: routes) } }
    }

    /// Aynı yere aynı yoldan en az iki kez gidildiyse o yolu "Tercih ettiğiniz rota" olarak öne çıkarır.
    private func suggestPreferredRoute(to place: Place, options: [NavRoute]) async {
        guard SettingsStore.shared.learnRoutes, let here = location,
              let track = PreferredRoutes.shared.habitualTrack(from: here.coordinate, to: place.coordinate),
              let preferred = await PreferredRoutes.shared.route(following: track, options: options, to: place),
              // Bu arada başka yere rota istendiyse ya da yola çıkıldıysa dokunma.
              !isNavigating, stops == [place], alternatives.first === options.first else { return }
        if !alternatives.contains(where: { $0 === preferred }) {
            alternatives.insert(preferred, at: 0)
        }
        preferredRoute = preferred
        // Kullanıcı henüz başka seçeneğe geçmediyse alışık olduğu yolu seç.
        if route === options.first { route = preferred }
        onChange?()
    }

    /// Önizlemede başka bir rota seçeneğine geçer.
    func select(_ option: NavRoute) {
        guard !isNavigating, alternatives.contains(where: { $0 === option }) else { return }
        route = option
        onChange?()
    }

    /// Bulunduğun yerden hedefe rota hesaplar, önizlemeyi değiştirmeden (kayıtlı rotalara eklemek için).
    func routeForSaving(to place: Place, walking: Bool) async throws -> NavRoute {
        try await calculateRoute(to: place, by: walking ? .walking : .automobile)
    }

    /// Kayıtlı bir rotayı internet gerekmeden başlatır.
    func startSaved(_ saved: NavRoute, to place: Place) {
        end()
        transportType = saved.isWalking ? .walking : .automobile
        stops = [place]
        route = saved
        start()
    }

    /// Mevcut rotaya, asıl hedeften önce uğranacak bir ara nokta ekler.
    func addWaypoint(_ place: Place) async throws {
        let newRoute = try await calculateRoute(to: place, by: transportType)
        stops.insert(place, at: 0)
        // Ara noktalı yolculuk alışılmış yolu temsil etmez.
        PreferredRoutes.shared.discard()
        alternatives = []
        preferredRoute = nil
        if isNavigating {
            begin(newRoute, intro: "Ara nokta eklendi.")
        } else {
            route = newRoute
            onChange?()
        }
    }

    private var isWalking: Bool { transportType == .walking }

    func start() {
        guard let route, !route.steps.isEmpty else { return }
        isNavigating = true
        alternatives = []
        preferredRoute = nil
        drivingSince = Date()
        stoppedSince = nil
        locationManager.activityType = isWalking ? .fitness : .automotiveNavigation
        // Pil: en yüksek hassasiyet sadece yönlendirme sırasında.
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        TripRecorder.shared.begin(destination: destination?.name ?? "Hedef", from: location, walking: isWalking)
        if isWalking { PreferredRoutes.shared.discard() } else { PreferredRoutes.shared.begin() }
        begin(route, intro: "Rota başladı.")
        if let activityState {
            LiveActivityController.shared.start(destination: destination?.name ?? "Hedef", state: activityState)
        }
    }

    /// Yönlendirmeyi bitirir ve rotayı temizler.
    func end() {
        isNavigating = false
        locationManager.allowsBackgroundLocationUpdates = false
        useIdleAccuracy()
        route = nil
        stops = []
        alternatives = []
        preferredRoute = nil
        drivingSince = nil
        detours = []
        RoadReports.shared.clear()
        liveEstimate = nil
        SpeedMonitor.shared.reset()
        TripRecorder.shared.finish()
        PreferredRoutes.shared.discard()
        LiveActivityController.shared.end()
        onChange?()
    }

    /// Yönlendirme yokken haritada konum göstermek için yeterli, GPS'i yormayan ayar.
    private func useIdleAccuracy() {
        locationManager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        locationManager.distanceFilter = 15
    }

    private func calculateRoute(to place: Place, by transportType: MKDirectionsTransportType) async throws -> NavRoute {
        try await calculateRoutes(to: place, by: transportType, alternates: false)[0]
    }

    private func calculateRoutes(to place: Place, by transportType: MKDirectionsTransportType,
                                 alternates: Bool) async throws -> [NavRoute] {
        let request = MKDirections.Request()
        request.source = .forCurrentLocation()
        request.destination = place.mapItem
        request.transportType = transportType
        request.requestsAlternateRoutes = alternates
        if transportType == .automobile {
            let settings = SettingsStore.shared
            request.tollPreference = settings.avoidTolls ? .avoid : .any
            request.highwayPreference = settings.avoidHighways ? .avoid : .any
        }
        let response = try await MKDirections(request: request).calculate()
        guard !response.routes.isEmpty else { throw MKError(.directionsNotFound) }
        let routes = response.routes.prefix(3).map { NavRoute($0) }
        // TomTom anahtarı varsa süreler onun güncel trafiğine göre ayarlanır (önerilen rotanınki TomTom'unkine eşitlenir).
        if transportType == .automobile, let from = location?.coordinate,
           let tomtom = await TomTomService.travelTime(from: from, to: place.coordinate),
           let factor = TomTomService.factor(tomtom: tomtom, apple: routes[0].expectedTravelTime) {
            routes.forEach { $0.scaleTravelTime(by: factor) }
        }
        return routes
    }

    private func begin(_ route: NavRoute, intro: String) {
        self.route = route
        // Yeni rota az önce hesaplandı; süresi zaten güncel.
        liveEstimate = nil
        lastEstimateRefresh = Date()
        progressSegment = 0
        if !isWalking {
            Task { await SpeedMonitor.shared.prepare(for: route) }
        }
        // İlk adım genelde boş talimatlı başlangıç noktasıdır.
        upcomingIndex = route.steps.count > 1 ? 1 : 0
        let step = route.steps[upcomingIndex]
        distanceToManeuver = location.map { $0.distance(from: step.startLocation) } ?? step.distance
        announcedApproach = distanceToManeuver < approachDistance
        speech.speak("\(intro) \(Self.spoken(distanceToManeuver)) sonra \(step.instructions)",
                     kind: callKind(for: step, final: announcedApproach))
        onChange?()
    }

    /// Bir durağa varıldı: ara noktaysa sıradakine devam et, asıl hedefse bitir.
    private func arrivedAtStop() {
        if let stop = stops.first, fuelStops.remove(stop.id) != nil {
            askFuelLog = true
        }
        guard stops.count > 1 else {
            let arrived = destination
            speech.speak("Hedefe ulaştınız.", kind: .route)
            PreferredRoutes.shared.finish()
            end()
            if let arrived {
                FavoritesStore.shared.recordArrival(at: arrived)
                DestinationPredictor.shared.record(arrived)
            }
            return
        }
        stops.removeFirst()
        speech.speak("Ara noktaya ulaştınız. Rota \(stops[0].name) için hesaplanıyor.", kind: .route)
        let next = stops[0]
        Task {
            do {
                let newRoute = try await calculateRoute(to: next, by: transportType)
                guard isNavigating else { return }
                begin(newRoute, intro: "")
            } catch {
                speech.speak("Rota hesaplanamadı.", kind: .route)
            }
        }
    }

    // MARK: - Konum

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                manager.startUpdatingLocation()
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        MainActor.assumeIsolated { handle(last) }
    }

    private func handle(_ location: CLLocation) {
        self.location = location
        guard isNavigating, let route, upcomingIndex < route.steps.count else { return }
        if !isWalking {
            SpeedMonitor.shared.update(location)
            checkBreak(location)
            RoadReports.shared.update(location) { speech.speak($0, kind: .warning) }
        }
        TripRecorder.shared.add(location)
        if !isWalking { PreferredRoutes.shared.add(location) }

        // Durağın yanına gelindiyse rota sonu biraz uzakta kalsa da varılmış say.
        let arrivalRadius: CLLocationDistance = isWalking ? 25 : 50
        if let stop = stops.first,
           location.distance(from: CLLocation(latitude: stop.latitude, longitude: stop.longitude)) < arrivalRadius {
            arrivedAtStop()
            return
        }

        // Manevra noktasının yakınından geçilmediyse (GPS sapması, köşe dönme) sıra takılı kalmasın:
        // rota çizgisinde geçilen manevraları atla.
        if location.horizontalAccuracy >= 0, location.horizontalAccuracy < 50,
           let segment = route.segment(near: location, from: progressSegment,
                                       tolerance: max(25, location.horizontalAccuracy)) {
            progressSegment = segment
            let starts = route.stepPointIndices
            var next = upcomingIndex
            while next < route.steps.count - 1, starts[next] <= segment { next += 1 }
            if next > upcomingIndex {
                upcomingIndex = next
                let skippedTo = route.steps[next]
                distanceToManeuver = location.distance(from: skippedTo.startLocation)
                announcedApproach = distanceToManeuver < approachDistance
                speech.speak("\(Self.spoken(distanceToManeuver)) sonra \(skippedTo.instructions)",
                             kind: callKind(for: skippedTo, final: announcedApproach))
            }
        }

        let step = route.steps[upcomingIndex]
        distanceToManeuver = location.distance(from: step.startLocation)

        // Hızlı giderken güncellemeler arasında manevra noktası kaçmasın diye eşik hızla büyür.
        let isLastStep = upcomingIndex == route.steps.count - 1
        let reachedThreshold = isLastStep ? arrivalRadius : (isWalking ? 15 : max(30, location.speed * 2))
        if distanceToManeuver < reachedThreshold {
            if isLastStep {
                arrivedAtStop()
                return
            }
            upcomingIndex += 1
            let next = route.steps[upcomingIndex]
            distanceToManeuver = step.distance
            announcedApproach = step.distance < approachDistance
            speech.speak("\(Self.spoken(step.distance)) sonra \(next.instructions)",
                         kind: callKind(for: next, final: announcedApproach))
        } else if !announcedApproach && distanceToManeuver < approachDistance {
            announcedApproach = true
            speech.speak("\(Self.spoken(distanceToManeuver)) sonra \(step.instructions)",
                         kind: callKind(for: step, final: true))
        } else if location.horizontalAccuracy < 50,
                  Date().timeIntervalSince(lastOffRouteCheck) > 3 {
            // Rota çizgisini taramak uzun rotalarda pahalı; 3 saniyede bir yeterli.
            lastOffRouteCheck = Date()
            if Self.distance(from: location, to: route.polyline) > (isWalking ? 40 : 60) {
                reroute()
            }
        }
        if Date().timeIntervalSince(lastEstimateRefresh) > 120 { refreshEstimate() }
        if let activityState { LiveActivityController.shared.update(activityState) }
        onChange?()
    }

    /// Rota başta hesaplanan süreyle kalırsa trafik açıldığında ya da beklenenden hızlı gidince
    /// varış saati gerçeği yansıtmaz. 2 dakikada bir bulunulan yerden Apple'a güncel süre sorulur.
    private func refreshEstimate() {
        guard !isRefreshingEstimate, !isRerouting, let target = stops.first else { return }
        isRefreshingEstimate = true
        lastEstimateRefresh = Date()
        let request = MKDirections.Request()
        request.source = .forCurrentLocation()
        request.destination = target.mapItem
        request.transportType = transportType
        if transportType == .automobile {
            let settings = SettingsStore.shared
            request.tollPreference = settings.avoidTolls ? .avoid : .any
            request.highwayPreference = settings.avoidHighways ? .avoid : .any
        }
        let distanceNow = remainingDistance
        let routeNow = route
        Task {
            defer { isRefreshingEstimate = false }
            var time = try? await MKDirections(request: request).calculateETA().expectedTravelTime
            // TomTom anahtarı varsa onun güncel trafikli süresi tercih edilir.
            if transportType == .automobile, let from = location?.coordinate,
               let tomtom = await TomTomService.travelTime(from: from, to: target.coordinate) {
                time = tomtom
            }
            guard let time, isNavigating, route === routeNow else { return }
            liveEstimate = (time, distanceNow)
            onChange?()
        }
    }

    /// 2 saat aralıksız sürüşte mola önerir. 10 dakikadan uzun durmak molayı sayılır.
    private func checkBreak(_ location: CLLocation) {
        let now = Date()
        if location.speed >= 0 && location.speed < 1 {
            let since = stoppedSince ?? now
            stoppedSince = since
            if now.timeIntervalSince(since) > 600 { drivingSince = now }
        } else {
            stoppedSince = nil
        }
        guard SettingsStore.shared.breakReminder, let drivingSince,
              now.timeIntervalSince(drivingSince) > 2 * 3600 else { return }
        self.drivingSince = now
        suggestBreak = true
        speech.speak("İki saattir yoldasın. Mola vermek ister misin?", kind: .warning)
    }

    private var activityState: TripActivityAttributes.ContentState? {
        guard let step = upcomingStep, let eta else { return nil }
        return TripActivityAttributes.ContentState(instruction: step.instructions,
                                                   distanceToManeuver: distanceToManeuver,
                                                   eta: eta,
                                                   remainingDistance: remainingDistance)
    }

    /// Yönlendirme sırasında bulunduğun yerden sıradaki durağa başka rotalar arar.
    /// Şimdiki rotaya benzeyenler (mesafe farkı %3'ten az) elenir. Bulunamazsa boş döner.
    func findDetours() async throws -> [NavRoute] {
        guard isNavigating, let target = stops.first else { return [] }
        let routes = try await calculateRoutes(to: target, by: transportType, alternates: true)
        let current = remainingDistance
        detours = routes.filter { abs($0.distance - current) > max(current * 0.03, 100) }
        return detours
    }

    /// "Alternatif rota"dan seçilen rotaya geçer.
    func switchTo(_ detour: NavRoute) {
        guard isNavigating, detours.contains(where: { $0 === detour }) else { return }
        detours = []
        begin(detour, intro: "Alternatif rotaya geçildi.")
    }

    /// Alternatif rotanın şimdiki rotaya göre süre farkı: "+4 dk", "−2 dk", "aynı süre".
    func timeDifference(of detour: NavRoute) -> String {
        guard let eta else { return "" }
        let minutes = Int(((Date().addingTimeInterval(detour.expectedTravelTime).timeIntervalSince(eta)) / 60).rounded())
        if minutes == 0 { return "aynı süre" }
        return minutes > 0 ? "+\(minutes) dk" : "−\(-minutes) dk"
    }

    private func reroute() {
        guard !isRerouting, Date().timeIntervalSince(lastReroute) > 15, let target = stops.first else { return }
        isRerouting = true
        lastReroute = Date()
        speech.speak("Rota yeniden hesaplanıyor.", kind: .route)
        Task {
            defer { isRerouting = false }
            guard let newRoute = try? await calculateRoute(to: target, by: transportType), isNavigating else { return }
            begin(newRoute, intro: "")
        }
    }

    // MARK: - Yardımcılar

    /// Manevradan bu kadar önce bir kez daha hatırlatılır.
    private var approachDistance: CLLocationDistance { isWalking ? 50 : 150 }

    /// Manevraya yakınken yapılan anons son anonstur; "Sadece kritik dönüşler" modu yalnız onu okur.
    private func callKind(for step: NavRoute.Step, final: Bool) -> VoiceKind {
        final ? .finalCall(critical: step.maneuver.kind != .straight) : .earlyCall
    }

    static func spoken(_ meters: CLLocationDistance) -> String {
        if meters >= 1000 {
            let km = (meters / 100).rounded() / 10
            return km.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "tr_TR"))) + " kilometre"
        }
        return "\(Int(max(10, (meters / 10).rounded() * 10))) metre"
    }

    /// Konumun rota çizgisine en kısa uzaklığı (metre).
    private static func distance(from location: CLLocation, to polyline: MKPolyline) -> CLLocationDistance {
        let p = MKMapPoint(location.coordinate)
        let points = polyline.points()
        guard polyline.pointCount > 1 else { return 0 }
        var best = CLLocationDistance.greatestFiniteMagnitude
        for i in 0..<(polyline.pointCount - 1) {
            let a = points[i], b = points[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared, 0), 1) : 0
            best = min(best, p.distance(to: MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)))
        }
        return best
    }
}
