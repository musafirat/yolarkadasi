import CoreLocation
import MapKit

/// Araçla gidilen yolu kaydeder; aynı yerden aynı yere en az iki kez aynı yoldan gidildiyse
/// bir sonraki rotada bu yolu "Tercih ettiğiniz rota" olarak önerir. Her şey telefonda kalır.
@MainActor
final class PreferredRoutes {
    static let shared = PreferredRoutes()

    struct Track: Codable {
        var date: Date
        var latitudes: [Double]
        var longitudes: [Double]

        var coordinates: [CLLocationCoordinate2D] {
            zip(latitudes, longitudes).map { CLLocationCoordinate2D(latitude: $0, longitude: $1) }
        }
    }

    static let routeName = "Tercih ettiğiniz rota"

    /// Yeniden eskiye.
    private var tracks: [Track] = []
    private var recording: [CLLocationCoordinate2D]?

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("driven-tracks.json")
    }

    private init() {
        if let data = try? Data(contentsOf: fileURL) {
            tracks = (try? JSONDecoder().decode([Track].self, from: data)) ?? []
        }
    }

    var isEmpty: Bool { tracks.isEmpty }

    // MARK: - Kayıt

    func begin() {
        recording = SettingsStore.shared.learnRoutes ? [] : nil
    }

    func add(_ location: CLLocation) {
        guard recording != nil, location.horizontalAccuracy >= 0, location.horizontalAccuracy < 30 else { return }
        if let last = recording?.last, RouteLearning.distance(last, location.coordinate) < 50 { return }
        recording?.append(location.coordinate)
    }

    /// Ara nokta eklendi ya da yolculuk yarıda bitti: bu yol öğrenilmez.
    func discard() {
        recording = nil
    }

    /// Hedefe varıldı: yolu sakla.
    func finish() {
        guard let points = recording else { return }
        recording = nil
        guard points.count >= 10 else { return }
        let kept = RouteLearning.sample(points, spacing: 50, limit: 400)
        tracks.insert(Track(date: Date(), latitudes: kept.map(\.latitude), longitudes: kept.map(\.longitude)), at: 0)
        tracks = Array(tracks.prefix(150))
        save()
    }

    func clear() {
        tracks = []
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tracks) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - Öneri

    /// Buradan oraya alışkanlık hâline gelmiş yol (yakınındaki son 6 yolculuktan en az 2'si aynıysa).
    /// Bulunduğun yere en yakın noktadan başlar.
    func habitualTrack(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> [CLLocationCoordinate2D]? {
        let candidates = tracks.lazy.map(\.coordinates).filter { track in
            guard let first = track.first, let last = track.last else { return false }
            return RouteLearning.distance(first, start) < 500 && RouteLearning.distance(last, end) < 300
        }.prefix(6)
        let list = Array(candidates)
        guard let index = RouteLearning.habitual(list) else { return nil }
        let track = list[index]
        let nearest = track.indices.min { RouteLearning.distance(track[$0], start) < RouteLearning.distance(track[$1], start) } ?? 0
        return Array(track[nearest...])
    }

    /// Seçeneklerden biri zaten bu yolu izliyorsa onu, yoksa yolun saptığı yerlerden geçen yeni bir rota döndürür.
    func route(following track: [CLLocationCoordinate2D], options: [NavRoute], to place: Place) async -> NavRoute? {
        if let match = options.first(where: { RouteLearning.detours(of: track, from: Self.shape($0)).isEmpty }) {
            return match
        }
        guard let fastest = options.first else { return nil }
        var vias: [Int] = []
        var candidate = fastest
        // İlk denemede kaçan sapmalar için bir tur daha.
        for _ in 0..<2 {
            let found = RouteLearning.detours(of: track, from: Self.shape(candidate))
            if found.isEmpty { break }
            vias = Array(Array(Set(vias + found)).sorted().prefix(6))
            guard let joined = try? await Self.route(through: vias.map { track[$0] }, to: place) else { return nil }
            candidate = joined
        }
        guard candidate !== fastest else { return nil }
        // Ara nokta yanlış şeride düşüp rota dönüş yaptıysa öneri bozuk: gösterme.
        let shape = Self.shape(candidate)
        guard RouteLearning.isSame(track, shape, minimum: 0.8) else { return nil }
        return candidate
    }

    private static func shape(_ route: NavRoute) -> [CLLocationCoordinate2D] {
        RouteLearning.sample(route.coordinates, spacing: 25, limit: 2000)
    }

    /// Bulunduğun yerden, sırayla ara noktalardan geçip hedefe giden araç rotası.
    private static func route(through vias: [CLLocationCoordinate2D], to place: Place) async throws -> NavRoute {
        let ends: [MKMapItem] = [.forCurrentLocation()]
            + vias.map { MKMapItem(placemark: MKPlacemark(coordinate: $0)) }
            + [place.mapItem]
        let settings = SettingsStore.shared
        var legs: [NavRoute] = []
        for i in 0..<(ends.count - 1) {
            let request = MKDirections.Request()
            request.source = ends[i]
            request.destination = ends[i + 1]
            request.transportType = .automobile
            request.tollPreference = settings.avoidTolls ? .avoid : .any
            request.highwayPreference = settings.avoidHighways ? .avoid : .any
            let response = try await MKDirections(request: request).calculate()
            guard let route = response.routes.first else { throw MKError(.directionsNotFound) }
            legs.append(NavRoute(route))
        }
        return NavRoute.joining(legs, name: routeName)
    }
}
