import CoreLocation
import Observation

struct Trip: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var destination: String
    var distance: CLLocationDistance
    var duration: TimeInterval
    var maxSpeedKmh: Int
    /// Seçili araca göre tahmini yakıt maliyeti (TL). Yürüyüşte ve araç yokken nil.
    var fuelCost: Double?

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

    func begin(destination: String, walking: Bool) {
        isWalking = walking
        current = Trip(date: Date(), destination: destination, distance: 0, duration: 0, maxSpeedKmh: 0)
        lastLocation = nil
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

    private func save() {
        if let data = try? JSONEncoder().encode(trips) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
