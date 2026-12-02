import CoreLocation
import MapKit
import Observation

/// Telefon ve CarPlay ekranlarının paylaştığı navigasyon durumu.
///
/// MapKit'in `MKRoute.Step` yapısında her adımın talimatı, o adımın çizgisinin
/// başındaki manevrayı anlatır. `upcomingIndex`, sıradaki manevranın adımıdır.
@MainActor
@Observable
final class NavigationManager: NSObject, CLLocationManagerDelegate {
    static let shared = NavigationManager()

    private(set) var location: CLLocation?
    private(set) var destination: MKMapItem?
    private(set) var route: MKRoute?
    private(set) var isNavigating = false
    private(set) var upcomingIndex = 0
    private(set) var distanceToManeuver: CLLocationDistance = 0
    private(set) var transportType: MKDirectionsTransportType = .automobile

    /// CarPlay ekranı durum değişikliklerini buradan dinler.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let locationManager = CLLocationManager()
    @ObservationIgnored private let speech = SpeechGuide()
    @ObservationIgnored private var announcedApproach = false
    @ObservationIgnored private var isRerouting = false
    @ObservationIgnored private var lastReroute = Date.distantPast

    var upcomingStep: MKRoute.Step? {
        guard isNavigating, let route, upcomingIndex < route.steps.count else { return nil }
        return route.steps[upcomingIndex]
    }

    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .automotiveNavigation
        locationManager.requestWhenInUseAuthorization()
    }

    // MARK: - Rota

    /// Hedefe araç ya da yürüyüş rotası hesaplar ve önizleme olarak gösterir.
    func route(to item: MKMapItem, by transportType: MKDirectionsTransportType) async throws {
        let newRoute = try await calculateRoute(to: item, by: transportType)
        end()
        self.transportType = transportType
        destination = item
        route = newRoute
        onChange?()
    }

    private var isWalking: Bool { transportType == .walking }

    func start() {
        guard let route, !route.steps.isEmpty else { return }
        isNavigating = true
        locationManager.activityType = isWalking ? .fitness : .automotiveNavigation
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        begin(route, intro: "Rota başladı.")
    }

    /// Yönlendirmeyi bitirir ve rotayı temizler.
    func end() {
        isNavigating = false
        locationManager.allowsBackgroundLocationUpdates = false
        route = nil
        destination = nil
        onChange?()
    }

    private func calculateRoute(to item: MKMapItem, by transportType: MKDirectionsTransportType) async throws -> MKRoute {
        let request = MKDirections.Request()
        request.source = .forCurrentLocation()
        request.destination = item
        request.transportType = transportType
        let response = try await MKDirections(request: request).calculate()
        guard let first = response.routes.first else { throw MKError(.directionsNotFound) }
        return first
    }

    private func begin(_ route: MKRoute, intro: String) {
        self.route = route
        // İlk adım genelde boş talimatlı başlangıç noktasıdır.
        upcomingIndex = route.steps.count > 1 ? 1 : 0
        let step = route.steps[upcomingIndex]
        distanceToManeuver = location.map { $0.distance(from: step.startLocation) } ?? step.distance
        announcedApproach = distanceToManeuver < approachDistance
        speech.speak("\(intro) \(Self.spoken(distanceToManeuver)) sonra \(step.instructions)")
        onChange?()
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

        let step = route.steps[upcomingIndex]
        distanceToManeuver = location.distance(from: step.startLocation)

        // Hızlı giderken güncellemeler arasında manevra noktası kaçmasın diye eşik hızla büyür.
        let reachedThreshold = isWalking ? 15 : max(30, location.speed * 2)
        if distanceToManeuver < reachedThreshold {
            if upcomingIndex == route.steps.count - 1 {
                speech.speak("Hedefe ulaştınız.")
                end()
                return
            }
            upcomingIndex += 1
            let next = route.steps[upcomingIndex]
            distanceToManeuver = step.distance
            announcedApproach = step.distance < approachDistance
            speech.speak("\(Self.spoken(step.distance)) sonra \(next.instructions)")
        } else if !announcedApproach && distanceToManeuver < approachDistance {
            announcedApproach = true
            speech.speak("\(Self.spoken(distanceToManeuver)) sonra \(step.instructions)")
        } else if location.horizontalAccuracy < 50,
                  Self.distance(from: location, to: route.polyline) > (isWalking ? 40 : 60) {
            reroute()
        }
        onChange?()
    }

    private func reroute() {
        guard !isRerouting, Date().timeIntervalSince(lastReroute) > 15, let destination else { return }
        isRerouting = true
        lastReroute = Date()
        speech.speak("Rota yeniden hesaplanıyor.")
        Task {
            defer { isRerouting = false }
            guard let newRoute = try? await calculateRoute(to: destination, by: transportType), isNavigating else { return }
            begin(newRoute, intro: "")
        }
    }

    // MARK: - Yardımcılar

    /// Manevradan bu kadar önce bir kez daha hatırlatılır.
    private var approachDistance: CLLocationDistance { isWalking ? 50 : 150 }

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

private extension MKRoute.Step {
    var startLocation: CLLocation {
        let c = polyline.points()[0].coordinate
        return CLLocation(latitude: c.latitude, longitude: c.longitude)
    }
}
