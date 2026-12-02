import Foundation
import Observation

struct SavedRoute: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var place: Place
    var route: NavRoute
}

/// Kaydedilen rotalar. Adımlar ve rota çizgisi cihazda tutulur; internet olmadan da sesli yönlendirme çalışır.
@MainActor
@Observable
final class SavedRoutesStore {
    static let shared = SavedRoutesStore()

    private(set) var routes: [SavedRoute] = []

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("kayitli-rotalar.json")
    }

    private init() {
        if let data = try? Data(contentsOf: fileURL) {
            routes = (try? JSONDecoder().decode([SavedRoute].self, from: data)) ?? []
        }
    }

    func save(_ route: NavRoute, to place: Place) {
        routes.insert(SavedRoute(date: Date(), place: place, route: route), at: 0)
        persist()
    }

    func delete(at offsets: IndexSet) {
        routes.remove(atOffsets: offsets)
        persist()
    }

    private func persist() {
        try? JSONEncoder().encode(routes).write(to: fileURL, options: .atomic)
    }
}
