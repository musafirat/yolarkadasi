import Foundation
import Observation

/// Ev, iş ve son gidilen yerler. Cihazda saklanır.
@MainActor
@Observable
final class FavoritesStore {
    static let shared = FavoritesStore()

    private(set) var home: Place?
    private(set) var work: Place?
    private(set) var recents: [Place] = []

    private let defaults = UserDefaults.standard

    private init() {
        home = load("home")
        work = load("work")
        recents = load("recents") ?? []
    }

    func setHome(_ place: Place?) {
        home = place.map { Place(name: "Ev", coordinate: $0.coordinate) }
        save(home, "home")
    }

    func setWork(_ place: Place?) {
        work = place.map { Place(name: "İş", coordinate: $0.coordinate) }
        save(work, "work")
    }

    func addRecent(_ place: Place) {
        // Aynı yer (100 m içinde) tekrar eklenmesin; en yeni en başta.
        recents.removeAll { $0.location.distance(from: place.location) < 100 }
        recents.insert(place, at: 0)
        recents = Array(recents.prefix(10))
        save(recents, "recents")
    }

    func clearRecents() {
        recents = []
        save(recents, "recents")
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save<T: Encodable>(_ value: T?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
