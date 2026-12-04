import CoreLocation
import MapKit
import Observation

/// Okul bölgesi ve yaya geçidi uyarıları (sesli + ekranda kısa bir şerit).
///
/// Veri OpenStreetMap'ten (Overpass) gelir ve yalnızca rota üzerindekiler dikkate alınır:
/// - Okul: `amenity=school/kindergarten` alanları ve `hazard=school_zone` işaretleri.
/// - Yaya geçidi: rotanın üstündeki `highway=crossing` noktaları. Işıklı geçitler atlanır
///   (ışık zaten uyarıyor), yavaş giderken ve kısa aralıklarla tekrar uyarılmaz.
/// Rota parça parça (30 km) indirilir; sürücü ilerledikçe sıradaki parça alınır.
@MainActor
@Observable
final class HazardMonitor {
    static let shared = HazardMonitor()

    enum Kind: String {
        case school, crossing

        var title: String { self == .school ? "Okul bölgesi" : "Yaya geçidi" }
        var symbol: String { self == .school ? "figure.and.child.holdinghands" : "figure.walk" }
    }

    struct Alert: Equatable {
        let kind: Kind
        let distance: Int
        let id = UUID()
    }

    /// Ekranda gösterilen uyarı; birkaç saniye sonra kendiliğinden kalkar.
    private(set) var alert: Alert?

    private struct Hazard {
        let kind: Kind
        /// Rotanın başından itibaren metre.
        let position: CLLocationDistance
    }

    @ObservationIgnored private var points: [CLLocation] = []
    @ObservationIgnored private var along: [CLLocationDistance] = []
    @ObservationIgnored private var hazards: [Hazard] = []
    @ObservationIgnored private var warned = Set<Int>()
    @ObservationIgnored private var progressIndex = 0
    @ObservationIgnored private var fetchedUntil: CLLocationDistance = 0
    @ObservationIgnored private var isFetching = false
    @ObservationIgnored private var lastWarning: [Kind: Date] = [:]
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var lastFailure = Date.distantPast

    private let chunk: CLLocationDistance = 30_000

    private init() {}

    // MARK: - Rota

    func prepare(for route: NavRoute) {
        reset()
        let polyline = route.polyline
        points = UnsafeBufferPointer(start: polyline.points(), count: polyline.pointCount).map {
            CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
        along = Self.cumulativeDistances(points)
        fetchNextChunk()
    }

    func reset() {
        generation += 1
        points = []
        along = []
        hazards = []
        warned = []
        progressIndex = 0
        fetchedUntil = 0
        isFetching = false
        alert = nil
    }

    private var settings: SettingsStore { .shared }

    private func fetchNextChunk() {
        let start = fetchedUntil
        let end = start + chunk
        guard !isFetching, start < (along.last ?? 0), Date().timeIntervalSince(lastFailure) > 30,
              settings.warnSchoolZones || settings.warnCrossings else { return }
        isFetching = true
        let line = sample(from: start, to: end, every: 80)
        let generation = generation
        Task {
            let elements = try? await Overpass.query(Self.query(line: line))
            guard generation == self.generation else { return }
            isFetching = false
            guard let elements else {   // Ağ hatası: 30 sn sonra yeniden dener.
                lastFailure = Date()
                return
            }
            fetchedUntil = end
            for element in elements {
                guard let kind = Self.kind(for: element.tags ?? [:]),
                      let lat = element.lat ?? element.center?.lat,
                      let lon = element.lon ?? element.center?.lon,
                      let position = routePosition(of: CLLocation(latitude: lat, longitude: lon), from: start, to: end)
                else { continue }
                hazards.append(Hazard(kind: kind, position: position))
            }
        }
    }

    /// Rotanın [from, to] aralığından yaklaşık `every` metrede bir nokta (en çok 400).
    private func sample(from: CLLocationDistance, to: CLLocationDistance, every spacing: CLLocationDistance) -> [CLLocationCoordinate2D] {
        var result: [CLLocationCoordinate2D] = []
        var last = -CLLocationDistance.greatestFiniteMagnitude
        for (index, distance) in along.enumerated() where distance >= from - spacing && distance <= to + spacing {
            if distance - last >= spacing {
                result.append(points[index].coordinate)
                last = distance
            }
        }
        if result.count > 400 {
            let stride = Double(result.count) / 400
            result = (0..<400).map { result[Int(Double($0) * stride)] }
        }
        return result
    }

    /// Noktanın rota üzerindeki konumu (en yakın rota noktası), bölümün dışındaysa nil.
    private func routePosition(of location: CLLocation, from: CLLocationDistance, to: CLLocationDistance) -> CLLocationDistance? {
        var best: (distance: CLLocationDistance, position: CLLocationDistance)?
        for (index, point) in points.enumerated() where along[index] >= from - 200 && along[index] <= to + 200 {
            let d = point.distance(from: location)
            if d < (best?.distance ?? .greatestFiniteMagnitude) { best = (d, along[index]) }
        }
        return best?.position
    }

    // MARK: - Konum güncellemesi

    func update(_ location: CLLocation) {
        guard !points.isEmpty else { return }
        advanceProgress(to: location)
        let progress = along[progressIndex]
        if progress > fetchedUntil - 5000 { fetchNextChunk() }

        let speed = max(location.speed, 0)
        for (index, hazard) in hazards.enumerated() where !warned.contains(index) {
            let ahead = hazard.position - progress
            switch hazard.kind {
            case .school:
                guard settings.warnSchoolZones, ahead > -50, ahead < 300 else { continue }
            case .crossing:
                // Yavaş giderken (trafik, park yeri arama) geçitler zaten dikkatle geçiliyor.
                guard settings.warnCrossings, speed * 3.6 >= 20,
                      ahead > 0, ahead < max(80, speed * 7) else { continue }
            }
            warned.insert(index)
            warn(hazard.kind, distance: max(0, ahead))
        }
    }

    /// Rotadaki ilerlemeyi bir önceki noktadan ileri doğru arar (geri dönüş ve paralel yollar karışmasın).
    private func advanceProgress(to location: CLLocation) {
        let window = points.indices.clamped(to: max(0, progressIndex - 5)..<min(points.count, progressIndex + 300))
        var best = progressIndex
        var bestDistance = CLLocationDistance.greatestFiniteMagnitude
        for index in window {
            let d = points[index].distance(from: location)
            if d < bestDistance { bestDistance = d; best = index }
        }
        progressIndex = best
    }

    private func warn(_ kind: Kind, distance: CLLocationDistance) {
        // Sık geçitli caddelerde art arda konuşmasın: aynı türde en az 45 sn (okulda 2 dk) ara.
        let cooldown: TimeInterval = kind == .school ? 120 : 45
        if let last = lastWarning[kind], Date().timeIntervalSince(last) < cooldown { return }
        lastWarning[kind] = Date()
        let shown = Alert(kind: kind, distance: Int(distance))
        alert = shown
        let rounded = Int((distance / 10).rounded()) * 10
        NavigationManager.shared.say(rounded >= 50 ? "\(rounded) metre ileride \(kind.title.lowercased())." : "\(kind.title).")
        Task {
            try? await Task.sleep(for: .seconds(6))
            if alert == shown { alert = nil }
        }
    }

    // MARK: - OSM

    static func query(line: [CLLocationCoordinate2D]) -> String {
        let coords = line.map { "\($0.latitude),\($0.longitude)" }.joined(separator: ",")
        return """
        [out:json][timeout:25];
        (node[highway=crossing](around:12,\(coords));
        nwr[amenity~"^(school|kindergarten)$"](around:60,\(coords));
        node[hazard=school_zone](around:30,\(coords)););
        out center;
        """
    }

    /// OSM etiketlerinden uyarı türü. Işıklı ya da "geçit yok" olarak işaretli geçitler atlanır.
    static func kind(for tags: [String: String]) -> Kind? {
        if tags["amenity"] == "school" || tags["amenity"] == "kindergarten" || tags["hazard"] == "school_zone" {
            return .school
        }
        guard tags["highway"] == "crossing" else { return nil }
        if tags["crossing"] == "traffic_signals" || tags["crossing"] == "no" || tags["crossing_signals"] == "yes" {
            return nil
        }
        return .crossing
    }

    static func cumulativeDistances(_ points: [CLLocation]) -> [CLLocationDistance] {
        var total: CLLocationDistance = 0
        return points.indices.map { index in
            if index > 0 { total += points[index].distance(from: points[index - 1]) }
            return total
        }
    }
}
