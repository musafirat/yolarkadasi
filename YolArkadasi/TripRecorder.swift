import CoreLocation
import Observation

struct Trip: Codable, Identifiable {
    var id = UUID()
    var date: Date
    /// Başlangıç noktasının adı (eski kayıtlarda yok).
    var origin: String?
    var destination: String
    var distance: CLLocationDistance
    var duration: TimeInterval
    var maxSpeedKmh: Int
    /// Seçili araca göre tahmini yakıt maliyeti (TL). Yürüyüşte ve araç yokken nil.
    var fuelCost: Double?
    /// Android'den yedekle gelen yürüyüş bilgisi (korunur).
    var walking: Bool?

    var averageSpeedKmh: Int {
        duration > 0 ? Int((distance / duration * 3.6).rounded()) : 0
    }
}

/// Yönlendirmeli yolculukları kaydeder: mesafe, süre, en yüksek hız.
@MainActor
@Observable
final class TripRecorder {
    static let shared = TripRecorder()

    private(set) var trips: [Trip] = []

    @ObservationIgnored private var current: Trip?
    @ObservationIgnored private var lastLocation: CLLocation?
    @ObservationIgnored private var isWalking = false
    private let key = "trips"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key) {
            trips = (try? JSONDecoder().decode([Trip].self, from: data)) ?? []
        }
    }

    var totalDistance: CLLocationDistance { trips.reduce(0) { $0 + $1.distance } }
    var totalDuration: TimeInterval { trips.reduce(0) { $0 + $1.duration } }
    var totalFuelCost: Double { trips.reduce(0) { $0 + ($1.fuelCost ?? 0) } }

    func begin(destination: String, from start: CLLocation?, walking: Bool) {
        isWalking = walking
        let trip = Trip(date: Date(), destination: destination, distance: 0, duration: 0, maxSpeedKmh: 0)
        current = trip
        lastLocation = nil
        guard let start else { return }
        Task {
            let name = await Self.name(of: start)
            setOrigin(name, for: trip.id)
        }
    }

    /// Ev, iş ya da sık kullanılan bir yerin yakınındaysa onun adı; değilse sokak / semt adı.
    private static func name(of location: CLLocation) async -> String? {
        let favorites = FavoritesStore.shared
        let known = [favorites.home.map { ("Ev", $0) }, favorites.work.map { ("İş", $0) }].compactMap { $0 }
            + favorites.favorites.map { ($0.name, $0) }
        if let match = known.first(where: { $0.1.location.distance(from: location) < 150 }) {
            return match.0
        }
        guard let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        let parts = [placemark.thoroughfare ?? placemark.name, placemark.subLocality ?? placemark.locality]
        let text = parts.compactMap { $0 }.joined(separator: ", ")
        return text.isEmpty ? nil : text
    }

    /// Adres geç gelirse yolculuk bitmiş olabilir; o zaman geçmişteki kaydı güncelle.
    private func setOrigin(_ name: String?, for id: UUID) {
        guard let name else { return }
        if current?.id == id {
            current?.origin = name
        } else if let index = trips.firstIndex(where: { $0.id == id }) {
            trips[index].origin = name
            save()
        }
    }

    func add(_ location: CLLocation) {
        guard current != nil, location.horizontalAccuracy >= 0, location.horizontalAccuracy < 50 else { return }
        if let lastLocation {
            let delta = location.distance(from: lastLocation)
            guard delta > 5 else { return }
            current?.distance += delta
        }
        lastLocation = location
        let speedKmh = Int((max(location.speed, 0) * 3.6).rounded())
        if speedKmh > (current?.maxSpeedKmh ?? 0) {
            current?.maxSpeedKmh = speedKmh
        }
    }

    func finish() {
        guard var trip = current else { return }
        current = nil
        trip.duration = Date().timeIntervalSince(trip.date)
        // Çok kısa denemeler geçmişi kirletmesin.
        guard trip.distance > 200 else { return }
        if !isWalking {
            trip.fuelCost = VehicleStore.shared.estimate(distance: trip.distance)?.cost
            VehicleStore.shared.addDistance(trip.distance)
        }
        trips.insert(trip, at: 0)
        save()
    }

    func delete(at offsets: IndexSet) {
        trips.remove(atOffsets: offsets)
        save()
    }

    /// Yedekten gelen geçmiş (değişiklik sayılmaz).
    func replaceAll(_ list: [Trip]) {
        trips = list.sorted { $0.date > $1.date }
        persist()
    }

    private func save() {
        persist()
        BackupService.shared.changed(.trips)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(trips) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
