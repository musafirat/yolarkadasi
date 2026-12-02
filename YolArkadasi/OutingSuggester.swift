import CoreLocation
import MapKit

/// "Gezi modu": havaya göre açık ya da kapalı alan önerileri, sadece yakın çevreden.
enum OutingSuggester {
    struct Weather {
        var temperature: Double
        var isGoodForOutdoors: Bool
        var description: String
    }

    enum Kind: String, CaseIterable, Identifiable {
        case tour = "Gezi"
        case breakfast = "Kahvaltı"
        case lunch = "Öğle"
        case dinner = "Akşam"
        var id: String { rawValue }

        /// Ayarlarda açık olanlar.
        @MainActor
        static var available: [Kind] {
            let settings = SettingsStore.shared
            return [.tour]
                + (settings.suggestBreakfast ? [.breakfast] : [])
                + (settings.suggestLunch ? [.lunch] : [])
                + (settings.suggestDinner ? [.dinner] : [])
        }

        /// Yemek önerileri her gün farklı bir "günün önerisi" seçer.
        var isMeal: Bool { self != .tour }

        /// Sabah kahvaltı, öğlen ve akşam yemek; diğer saatlerde gezi.
        @MainActor
        static var forNow: Kind {
            let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
            let minutes = (now.hour ?? 0) * 60 + (now.minute ?? 0)
            let hour = now.hour ?? 0
            if (6..<11).contains(hour), available.contains(.breakfast) { return .breakfast }
            if (11 * 60 + 30..<14 * 60 + 30).contains(minutes), available.contains(.lunch) { return .lunch }
            if (17..<23).contains(hour), available.contains(.dinner) { return .dinner }
            return .tour
        }
    }

    enum Range: String, CaseIterable, Identifiable {
        case near = "Yakın"
        case far = "Uzak"
        var id: String { rawValue }

        /// Önerilen yerin sana uzaklık aralığı (metre).
        var bounds: ClosedRange<CLLocationDistance> {
            switch self {
            case .near: 0...15_000
            case .far: 15_000...100_000
            }
        }
    }

    // MARK: - Hava durumu (Open-Meteo, ücretsiz, anahtar gerekmez)

    static func weather(at coordinate: CLLocationCoordinate2D) async -> Weather? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(coordinate.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code")
        ]
        struct Response: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let weather_code: Int
            }
            let current: Current
        }
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let code = response.current.weather_code
        let temperature = response.current.temperature_2m
        // WMO kodları: 0-2 açık/az bulutlu, 3 kapalı, 45+ sis, yağmur, kar, fırtına.
        let description: String
        switch code {
        case 0: description = "Güneşli"
        case 1, 2: description = "Parçalı bulutlu"
        case 3: description = "Kapalı"
        case 45, 48: description = "Sisli"
        case 71...77, 85, 86: description = "Karlı"
        case 95...99: description = "Fırtınalı"
        default: description = "Yağmurlu"
        }
        return Weather(temperature: temperature,
                       isGoodForOutdoors: code <= 2 && temperature >= 10,
                       description: description)
    }

    // MARK: - Yer önerileri

    static func suggestions(near location: CLLocation, range: Range, kind: Kind, outdoors: Bool) async -> [MKMapItem] {
        let radius = range.bounds.upperBound
        let categories: [MKPointOfInterestCategory]
        let queries: [String]
        switch kind {
        case .breakfast:
            categories = [.cafe, .bakery]
            queries = ["kahvaltı", "serpme kahvaltı"]
        case .lunch:
            categories = [.restaurant, .cafe]
            queries = ["lokanta", "esnaf lokantası", "öğle yemeği"]
        case .dinner:
            categories = [.restaurant]
            queries = ["restoran", "akşam yemeği"]
        case .tour where outdoors:
            categories = [.beach, .park, .nationalPark, .campground, .marina, .zoo]
            queries = ["sahil", "mesire alanı", "botanik bahçesi", "piknik alanı", "tabiat parkı"]
        case .tour:
            categories = [.museum, .aquarium, .movieTheater]
            queries = ["AVM", "alışveriş merkezi"]
        }

        var found: [MKMapItem] = []

        let poiRequest = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: min(radius, 50_000))
        poiRequest.pointOfInterestFilter = MKPointOfInterestFilter(including: categories)
        found += (try? await MKLocalSearch(request: poiRequest).start().mapItems) ?? []

        let region = MKCoordinateRegion(center: location.coordinate, latitudinalMeters: radius * 2, longitudinalMeters: radius * 2)
        for query in queries {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = region
            if #available(iOS 18.0, *) { request.regionPriority = .required }
            found += (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        }

        // Sadece seçilen uzaklık aralığındakiler; aynı yer iki kez çıkmasın.
        var unique: [MKMapItem] = []
        for item in found {
            guard let itemLocation = item.placemark.location,
                  range.bounds.contains(itemLocation.distance(from: location)),
                  !unique.contains(where: { ($0.placemark.location?.distance(from: itemLocation) ?? .infinity) < 200 })
            else { continue }
            unique.append(item)
        }
        // Her seferinde biraz farklı öneriler: karıştır, 10 tane al, yakından uzağa sırala.
        return unique.shuffled().prefix(10).sorted {
            ($0.placemark.location?.distance(from: location) ?? 0) < ($1.placemark.location?.distance(from: location) ?? 0)
        }
    }

    // MARK: - Günün önerisi (yemek)

    /// Yemek türü için bugünün önerisi: gün içinde aynı kalır, son 7 günde önerilen ya da gidilen yeri tekrar etmez.
    @MainActor
    static func todaysPick(from items: [MKMapItem], kind: Kind, range: Range) -> MKMapItem? {
        struct Stored: Codable { var date: Date; var place: Place }
        let todayKey = "mealToday.\(kind).\(range)"
        let now = Date()
        if let data = UserDefaults.standard.data(forKey: todayKey),
           let stored = try? JSONDecoder().decode(Stored.self, from: data),
           Calendar.current.isDate(stored.date, inSameDayAs: now) {
            return items.first { $0.name == stored.place.name } ?? stored.place.mapItem
        }
        var history = loadHistory(kind)
        guard let name = choose(from: items.compactMap(\.name), history: history, now: now),
              let item = items.first(where: { $0.name == name }) else { return nil }
        history[name] = now
        saveHistory(history, kind: kind)
        if let data = try? JSONEncoder().encode(Stored(date: now, place: Place(item))) {
            UserDefaults.standard.set(data, forKey: todayKey)
        }
        return item
    }

    /// Kullanıcı bir yemek yerine gidince: o yer de bir hafta önerilmesin.
    @MainActor
    static func remember(_ name: String, kind: Kind) {
        guard kind.isMeal else { return }
        var history = loadHistory(kind)
        history[name] = Date()
        saveHistory(history, kind: kind)
    }

    /// Son 7 günde önerilmemiş ilk yer; hepsi yakın zamanda önerildiyse en eskisi.
    nonisolated static func choose(from names: [String], history: [String: Date], now: Date) -> String? {
        let weekAgo = now.addingTimeInterval(-7 * 24 * 3600)
        if let fresh = names.first(where: { (history[$0] ?? .distantPast) < weekAgo }) {
            return fresh
        }
        return names.min { (history[$0] ?? .distantPast) < (history[$1] ?? .distantPast) }
    }

    private static func historyKey(_ kind: Kind) -> String { "mealHistory.\(kind)" }

    @MainActor
    private static func loadHistory(_ kind: Kind) -> [String: Date] {
        let raw = UserDefaults.standard.dictionary(forKey: historyKey(kind)) as? [String: Double] ?? [:]
        // 30 günden eski kayıtları at, liste şişmesin.
        let cutoff = Date().addingTimeInterval(-30 * 24 * 3600)
        return raw.mapValues { Date(timeIntervalSince1970: $0) }.filter { $0.value > cutoff }
    }

    @MainActor
    private static func saveHistory(_ history: [String: Date], kind: Kind) {
        UserDefaults.standard.set(history.mapValues(\.timeIntervalSince1970), forKey: historyKey(kind))
    }
}
