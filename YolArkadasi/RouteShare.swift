import CoreLocation
import Foundation

/// Rotayı bağlantıyla paylaşma. Bağlantı kendi sunucundaki sayfayı açar (server/rota.js);
/// oradaki "Yol Arkadaşı'nda aç" düğmesi `yolarkadasi://rota?...` ile uygulamaya döner.
/// Rota bağlantının içindedir: hedef, ara noktalar ve yürüyüş mü olduğu.
@MainActor
enum RouteShare {
    /// Sunucu adresi yoksa nil (paylaş düğmesi gizlenir).
    static func link(stops: [Place], walking: Bool) -> URL? {
        let base = LiveShare.shared.serverURL.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard base.lowercased().hasPrefix("http"), let destination = stops.last,
              var components = URLComponents(string: "\(base)/rota") else { return nil }
        components.queryItems = query(destination: destination, via: Array(stops.dropLast()), walking: walking)
        return components.url
    }

    nonisolated static func query(destination: Place, via: [Place], walking: Bool) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "ad", value: destination.name),
                     URLQueryItem(name: "hedef", value: coordinate(destination))]
        if !via.isEmpty { items.append(URLQueryItem(name: "ara", value: via.map(coordinate).joined(separator: ";"))) }
        if walking { items.append(URLQueryItem(name: "yuru", value: "1")) }
        return items
    }

    /// `yolarkadasi://rota?...` bağlantısından hedef, ara noktalar ve yürüyüş.
    nonisolated static func parse(_ url: URL) -> (destination: Place, via: [Place], walking: Bool)? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let destination = place(items.first { $0.name == "hedef" }?.value,
                                      name: items.first { $0.name == "ad" }?.value ?? "Hedef") else { return nil }
        let via = (items.first { $0.name == "ara" }?.value ?? "")
            .split(separator: ";").compactMap { place(String($0), name: "Ara nokta") }
        return (destination, via, items.first { $0.name == "yuru" }?.value == "1")
    }

    /// Gelen bağlantıdaki rotayı önizlemede gösterir; "Başlat" kullanıcıda.
    static func open(_ url: URL) {
        guard let route = parse(url) else {
            AppRouter.shared.notice = "Rota bağlantısı okunamadı."
            return
        }
        Task {
            let nav = NavigationManager.shared
            do {
                try await nav.preview(to: route.destination, by: route.walking ? .walking : .automobile)
                // Ara nokta hep en başa eklenir; sondan başlayınca sıra korunur.
                for stop in route.via.reversed() { try await nav.addWaypoint(stop) }
            } catch {
                AppRouter.shared.notice = "Paylaşılan rota hesaplanamadı. Konum izni ve internet açık mı?"
            }
        }
    }

    nonisolated private static func coordinate(_ place: Place) -> String {
        String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), place.latitude, place.longitude)
    }

    nonisolated private static func place(_ text: String?, name: String) -> Place? {
        guard let parts = text?.split(separator: ","), parts.count == 2,
              let lat = Double(parts[0]), let lon = Double(parts[1]),
              abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        return Place(name: name, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
    }
}
