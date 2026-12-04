import CoreLocation
import Observation

/// Hız göstergesi, hız sınırı uyarısı ve radar (EDS) uyarıları.
///
/// Hız sınırları ve radar noktaları OpenStreetMap topluluk verisinden gelir. Önce üzerinde gidilen
/// yolun levha bilgisi (yöne göre de) kullanılır; yolda bilgi yoksa yol türüne ve yerleşim yeri
/// olup olmadığına göre yasal genel sınır tahmin edilir ve "tahmini" olarak gösterilir.
/// Kullanıcının kendi eklediği radar noktaları da cihazda saklanır ve uyarılara katılır.
@MainActor
@Observable
final class SpeedMonitor {
    static let shared = SpeedMonitor()

    private(set) var speedKmh = 0
    private(set) var limitKmh: Int?
    /// Sınır levha bilgisinden değil, yol türünden tahmin edildi.
    private(set) var limitIsEstimate = false
    private(set) var cameras: [CLLocationCoordinate2D] = []
    private(set) var userCameras: [Place] = []

    var isOverLimit: Bool {
        guard let limitKmh else { return false }
        return speedKmh > limitKmh + 5
    }

    @ObservationIgnored private var lastLimitQuery: CLLocation?
    @ObservationIgnored private var lastLimitQueryDate = Date.distantPast
    @ObservationIgnored private var nearbyRoads: [Road] = []
    @ObservationIgnored private var isUrban = false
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
        limitIsEstimate = false
        cameras = []
        warnedCameras = []
        lastLimitQuery = nil
        nearbyRoads = []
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
        refreshRoads(at: location)
        applyLimit(at: location)

        // Tahmini sınırda yalnızca gösterge kırmızı olur; yanlış olabileceği için sesli uyarı yok.
        if isOverLimit, !limitIsEstimate, let limitKmh, Date().timeIntervalSince(lastOverLimitWarning) > 30 {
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

    /// Çevredeki yolları (geometri + etiketler) ve yerleşim yeri olup olmadığını indirir.
    /// Her konumda yeniden sorgulamak yerine bu önbellekten en uygun yol seçilir; böylece yol
    /// değişince sınır hemen güncellenir.
    private func refreshRoads(at location: CLLocation) {
        let moved = lastLimitQuery.map { location.distance(from: $0) } ?? .greatestFiniteMagnitude
        guard !isQueryingLimit, moved > 250 || nearbyRoads.isEmpty, Date().timeIntervalSince(lastLimitQueryDate) > 10 else { return }
        isQueryingLimit = true
        lastLimitQuery = location
        lastLimitQueryDate = Date()
        let c = location.coordinate
        let query = """
        [out:json][timeout:15];
        way(around:400,\(c.latitude),\(c.longitude))[highway~"^(\(Self.roadTypes))(_link)?$"];
        out geom;
        way(around:150,\(c.latitude),\(c.longitude))[building];
        out ids \(Self.urbanBuildingCount);
        """
        Task {
            defer { isQueryingLimit = false }
            guard let elements = try? await Overpass.query(query) else { return }
            nearbyRoads = elements.compactMap { e in
                guard let tags = e.tags, let geometry = e.geometry, geometry.count > 1 else { return nil }
                return Road(tags: tags, points: geometry.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
            }
            // Binalar yalnızca kimlikle gelir (geometrisiz).
            let buildings = elements.filter { $0.geometry == nil }.count
            isUrban = buildings >= Self.urbanBuildingCount
        }
    }

    private func applyLimit(at location: CLLocation) {
        let course = location.course >= 0 && location.speed > 2 ? location.course : nil
        let result = Self.limit(on: nearbyRoads, at: location.coordinate, course: course, urban: isUrban)
        limitKmh = result?.kmh
        limitIsEstimate = result?.isEstimate ?? false
    }

    // MARK: - Hız sınırı hesabı (test edilebilir, saf fonksiyonlar)

    struct Road {
        let tags: [String: String]
        let points: [CLLocationCoordinate2D]
    }

    struct Limit: Equatable {
        let kmh: Int
        let isEstimate: Bool
    }

    static let roadTypes = "motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service|road"
    /// 150 m içinde bu kadar bina varsa yerleşim yeri sayılır.
    static let urbanBuildingCount = 10

    /// Üzerinde gidilen yolu bulur, varsa levha sınırını, yoksa tahmini yasal sınırı döndürür.
    static func limit(on roads: [Road], at point: CLLocationCoordinate2D, course: Double?, urban: Bool) -> Limit? {
        guard let match = matchRoad(roads, at: point, course: course) else { return nil }
        if let posted = postedLimit(match.road.tags, forward: match.forward) {
            return Limit(kmh: posted, isEstimate: false)
        }
        return estimatedLimit(match.road.tags, urban: urban).map { Limit(kmh: $0, isEstimate: true) }
    }

    /// En yakın yol; gidiş yönüyle uyuşmayan (ör. kesişen) yollar geri plana atılır.
    /// `forward`: yolun çizim yönünde mi gidiliyor (yön bilinmiyorsa nil).
    static func matchRoad(_ roads: [Road], at point: CLLocationCoordinate2D, course: Double?) -> (road: Road, forward: Bool?)? {
        let k = cos(point.latitude * .pi / 180) * 111_320
        var best: (score: Double, distance: Double, road: Road, forward: Bool?)?
        for road in roads {
            for i in 0..<(road.points.count - 1) {
                let a = road.points[i], b = road.points[i + 1]
                let ax = (a.longitude - point.longitude) * k, ay = (a.latitude - point.latitude) * 111_320
                let bx = (b.longitude - point.longitude) * k, by = (b.latitude - point.latitude) * 111_320
                let dx = bx - ax, dy = by - ay
                let lengthSquared = dx * dx + dy * dy
                let t = lengthSquared > 0 ? min(max(-(ax * dx + ay * dy) / lengthSquared, 0), 1) : 0
                let distance = hypot(ax + t * dx, ay + t * dy)
                var score = distance
                var forward: Bool?
                if let course, lengthSquared > 0 {
                    let bearing = atan2(dx, dy) * 180 / .pi
                    let diff = abs((course - bearing + 540).truncatingRemainder(dividingBy: 360) - 180)
                    forward = diff < 90
                    if min(diff, 180 - diff) > 45 { score += 40 }
                }
                if best == nil || score < best!.score {
                    best = (score, distance, road, forward)
                }
            }
        }
        guard let best, best.distance <= 40 else { return nil }
        return (best.road, best.forward)
    }

    /// Yolda yazılı sınır: yöne özel, genel, ya da "TR:urban" gibi yasal kategori etiketi.
    static func postedLimit(_ tags: [String: String], forward: Bool?) -> Int? {
        var keys = ["maxspeed", "maxspeed:type", "source:maxspeed", "zone:maxspeed"]
        if let forward { keys.insert(forward ? "maxspeed:forward" : "maxspeed:backward", at: 0) }
        return keys.lazy.compactMap { parseLimit(tags[$0]) }.first
    }

    /// Levha bilgisi yoksa Türkiye'deki otomobil için genel yasal sınır:
    /// yerleşim yeri 50, şehirlerarası 90, bölünmüş yol 110, otoyol 120.
    static func estimatedLimit(_ tags: [String: String], urban: Bool) -> Int? {
        let type = (tags["highway"] ?? "").replacingOccurrences(of: "_link", with: "")
        switch type {
        case "motorway":
            return 120
        case "residential", "living_street":
            return 50
        case "trunk", "primary", "secondary", "tertiary", "unclassified", "road":
            if urban { return 50 }
            let divided = tags["oneway"] == "yes" || tags["dual_carriageway"] == "yes"
            return divided && (type == "trunk" || type == "primary") ? 110 : 90
        default:
            return nil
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
        default:
            let digits = value.hasPrefix("TR:") ? value.dropFirst(3) : Substring(value)
            return Int(digits.prefix { $0.isNumber })
        }
    }
}
