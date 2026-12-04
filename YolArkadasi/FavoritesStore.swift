import Foundation
import Observation

/// Ev, iş, sık kullanılanlar ve son gidilen yerler. Cihazda saklanır.
@MainActor
@Observable
final class FavoritesStore {
    static let shared = FavoritesStore()

    private(set) var home: Place?
    private(set) var work: Place?
    private(set) var recents: [Place] = []
    private(set) var favorites: [Place] = []
    /// Varınca "sık kullanılanlara ekleyeyim mi?" diye sorulacak yer.
    var suggestion: Place?

    /// Yer başına varış sayısı ve önerisi reddedilen yerler (yaklaşık 100 m'lik kare anahtarıyla).
    private var visitCounts: [String: Int] = [:]
    private var declined: Set<String> = []

    private let defaults = UserDefaults.standard

    private init() {
        home = load("home")
        work = load("work")
        recents = load("recents") ?? []
        favorites = load("favorites") ?? []
        visitCounts = load("visitCounts") ?? [:]
        declined = load("declinedSuggestions") ?? []
    }

    // MARK: - Sık kullanılanlar

    func isSaved(_ place: Place) -> Bool {
        ([home, work].compactMap { $0 } + favorites).contains { $0.location.distance(from: place.location) < 100 }
    }

    func addFavorite(_ place: Place, name: String? = nil) {
        guard !isSaved(place) else { return }
        var place = place
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            place.name = name.trimmingCharacters(in: .whitespaces)
        }
        favorites.append(place)
        save(favorites, "favorites")
        BackupService.shared.changed(.favorites)
    }

    /// Aramada yazılanla eşleşen kayıtlı yerler: "ev", "iş" ya da sık kullanılanın adının başı ("ann" → Annemler).
    func matches(_ query: String) -> [FavoriteMatch] {
        let all = [home.map { FavoriteMatch(title: "Ev", icon: "house.fill", place: $0) },
                   work.map { FavoriteMatch(title: "İş", icon: "briefcase.fill", place: $0) }].compactMap { $0 }
            + favorites.map { FavoriteMatch(title: $0.name, icon: $0.symbol, place: $0) }
        return all.filter { Self.matches($0.title, query: query) }
    }

    /// Adın kendisi ya da herhangi bir kelimesi yazılanla başlıyorsa eşleşir; Türkçe karakter ve büyük harf fark etmez.
    nonisolated static func matches(_ name: String, query: String) -> Bool {
        let key = JokeDestinations.normalized(query)
        guard !key.isEmpty else { return false }
        let normalizedName = JokeDestinations.normalized(name)
        return normalizedName.hasPrefix(key) || normalizedName.split(separator: " ").contains { $0.hasPrefix(key) }
    }

    func setIcon(_ icon: String, for place: Place) {
        guard let index = favorites.firstIndex(where: { $0.id == place.id }) else { return }
        favorites[index].icon = icon
        save(favorites, "favorites")
        BackupService.shared.changed(.favorites)
    }

    func removeFavorite(_ place: Place) {
        favorites.removeAll { $0.id == place.id }
        save(favorites, "favorites")
        BackupService.shared.changed(.favorites)
    }

    /// Asıl hedefe varıldı. Aynı yere ikinci kez gidiliyorsa ve kayıtlı değilse eklemeyi öner.
    func recordArrival(at place: Place) {
        let key = Self.key(for: place)
        visitCounts[key, default: 0] += 1
        save(visitCounts, "visitCounts")
        if SettingsStore.shared.suggestFavorites,
           visitCounts[key, default: 0] >= 2, !declined.contains(key), !isSaved(place) {
            suggestion = place
        }
    }

    func declineSuggestion(_ place: Place) {
        declined.insert(Self.key(for: place))
        save(declined, "declinedSuggestions")
        suggestion = nil
    }

    private static func key(for place: Place) -> String {
        String(format: "%.3f,%.3f", place.latitude, place.longitude)
    }

    func setHome(_ place: Place?) {
        home = place.map { Place(name: "Ev", coordinate: $0.coordinate) }
        save(home, "home")
        BackupService.shared.changed(.favorites)
    }

    func setWork(_ place: Place?) {
        work = place.map { Place(name: "İş", coordinate: $0.coordinate) }
        save(work, "work")
        BackupService.shared.changed(.favorites)
    }

    /// Yedekten gelen ev, iş ve sık kullanılanlar (değişiklik sayılmaz).
    func replaceAll(home: Place?, work: Place?, favorites: [Place]) {
        self.home = home
        self.work = work
        self.favorites = favorites
        save(home, "home")
        save(work, "work")
        save(favorites, "favorites")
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

/// Aramada eşleşen kayıtlı yer (Ev, İş ya da sık kullanılan).
struct FavoriteMatch: Identifiable {
    let title: String
    let icon: String
    let place: Place
    var id: UUID { place.id }
}
