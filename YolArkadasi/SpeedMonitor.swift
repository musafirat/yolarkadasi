import CoreLocation
import Observation

/// Hız göstergesi, hız sınırı uyarısı ve radar (EDS) uyarıları.
///
/// Hız sınırları ve radar noktaları OpenStreetMap topluluk verisinden gelir; her yolda olmayabilir.
/// Kullanıcının kendi eklediği radar noktaları da cihazda saklanır ve uyarılara katılır.
@MainActor
@Observable
final class SpeedMonitor {
    static let shared = SpeedMonitor()

    private(set) var speedKmh = 0
    private(set) var limitKmh: Int?
    private(set) var cameras: [CLLocationCoordinate2D] = []
    private(set) var userCameras: [Place] = []

    var isOverLimit: Bool {
        guard let limitKmh else { return false }
        return speedKmh > limitKmh + 5
    }

    @ObservationIgnored private var lastLimitQuery: CLLocation?
    @ObservationIgnored private var lastLimitQueryDate = Date.distantPast
    @ObservationIgnored private var lastOverLimitWarning = Date.distantPast
    @ObservationIgnored private var warnedCameras = Set<Int>()
    @ObservationIgnored private var isQueryingLimit = false

    private let userCamerasKey = "userCameras"

    private init() {
        if let data = UserDefaults.standard.data(forKey: userCamerasKey) {
            userCameras = (try? JSONDecoder().decode([Place].self, from: data)) ?? []
        }
    }

    private var allCameras: [CLLocationCoordinate2D] {
        cameras + userCameras.map(\.coordinate)
    }

    // MARK: - Rota boyunca radarlar

    func prepare(for route: NavRoute) async {
        warnedCameras = []
        let points = route.samplePoints(every: 1000, limit: 200)
        guard !points.isEmpty else { return }
        let line = points.map { "\($0.latitude),\($0.longitude)" }.joined(separator: ",")
        let query = "[out:json][timeout:25];node[highway=speed_camera](around:150,\(line));out;"
        guard let elements = try? await Overpass.query(query) else { return }
        cameras = elements.compactMap { element in
            guard let lat = element.lat, let lon = element.lon else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
    }

    func reset() {
        speedKmh = 0
        limitKmh = nil
        cameras = []
        warnedCameras = []
        lastLimitQuery = nil
    }

    func addUserCamera(at coordinate: CLLocationCoordinate2D) {
        userCameras.append(Place(name: "Radar", coordinate: coordinate))
        if let data = try? JSONEncoder().encode(userCameras) {
            UserDefaults.standard.set(data, forKey: userCamerasKey)
        }
    }

    // MARK: - Konum güncellemesi

    func update(_ location: CLLocation) {
        speedKmh = location.speed > 0 ? Int((location.speed * 3.6).rounded()) : 0
        checkCameras(near: location)
        refreshLimit(at: location)

        if isOverLimit, let limitKmh, Date().timeIntervalSince(lastOverLimitWarning) > 30 {
            lastOverLimitWarning = Date()
            NavigationManager.shared.say("Hız sınırı \(limitKmh). Yavaşlayın.", kind: .warning)
        }
    }

    private func checkCameras(near location: CLLocation) {
        for (index, camera) in allCameras.enumerated() {
            let distance = location.distance(from: CLLocation(latitude: camera.latitude, longitude: camera.longitude))
            if distance < 500 && !warnedCameras.contains(index) {
                warnedCameras.insert(index)
                NavigationManager.shared.say("\(NavigationManager.spoken(distance)) ileride hız radarı var.", kind: .warning)
            } else if distance > 1000 {
                warnedCameras.remove(index)
            }
        }
    }

    private func refreshLimit(at location: CLLocation) {
        let moved = lastLimitQuery.map { location.distance(from: $0) } ?? .greatestFiniteMagnitude
        guard !isQueryingLimit, moved > 500 || Date().timeIntervalSince(lastLimitQueryDate) > 60 else { return }
        isQueryingLimit = true
        lastLimitQuery = location
        lastLimitQueryDate = Date()
        let c = location.coordinate
        Task {
            defer { isQueryingLimit = false }
            let query = "[out:json][timeout:10];way(around:25,\(c.latitude),\(c.longitude))[highway][maxspeed];out tags;"
            guard let elements = try? await Overpass.query(query) else { return }
            limitKmh = elements.lazy.compactMap { Self.parseLimit($0.tags?["maxspeed"]) }.first
        }
    }

    /// "50", "TR:urban" gibi OSM hız sınırı değerlerini km/s'ye çevirir.
    static func parseLimit(_ value: String?) -> Int? {
        guard let value else { return nil }
        switch value {
        case "TR:urban": return 50
        case "TR:rural": return 90
        case "TR:trunk": return 110
        case "TR:motorway": return 120
        default: return Int(value.prefix { $0.isNumber })
        }
    }
}
