import CoreLocation
import Foundation

/// İstanbul'un olağan trafiği: kendi sunucunun İBB açık verisinden ürettiği profil (server/trafik.js).
/// Her ~600×900 m'lik hücre için hafta içi / cumartesi / pazar × 24 saat, olağan hızın serbest akışa oranı (%).
/// Rota bu verilere göre renklenir. Sunucu adresi yoksa ya da rota İstanbul dışındaysa hiçbir şey değişmez.
@MainActor
enum IbbTraffic {
    struct Section: Identifiable {
        let id: Int
        var coordinates: [CLLocationCoordinate2D]
        /// 1 = yoğun (%60 altı), 2 = çok yoğun (%40 altı).
        let level: Int
    }

    private static var cells: [String: [Int]] = [:]
    private static var loadedAt = Date.distantPast
    private static var loadedFrom = ""

    private static func profile() async -> [String: [Int]] {
        let base = LiveShare.shared.serverURL.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard SettingsStore.shared.ibbTraffic, base.hasPrefix("http") else { return [:] }
        if base == loadedFrom, Date().timeIntervalSince(loadedAt) < 24 * 3600 { return cells }
        if let url = URL(string: "\(base)/trafik/profil"),
           let (data, response) = try? await URLSession.shared.data(from: url),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let parsed = json["hucreler"] as? [String: [Int]] {
            cells = parsed
        }
        loadedAt = Date()
        loadedFrom = base
        return cells
    }

    /// 0 hafta içi, 1 cumartesi, 2 pazar; × 24 + saat.
    nonisolated static func slot(_ date: Date = Date(), calendar: Calendar = .current) -> Int {
        let weekday = calendar.component(.weekday, from: date) // 1 pazar … 7 cumartesi
        let type = weekday == 7 ? 1 : weekday == 1 ? 2 : 0
        return type * 24 + calendar.component(.hour, from: date)
    }

    /// Rotanın olağan trafikte yavaş kesimleri.
    static func slowSections(of route: NavRoute) async -> [Section] {
        guard !route.isWalking else { return [] }
        let cells = await profile()
        guard !cells.isEmpty else { return [] }
        return sections(points: route.coordinates, cells: cells, slot: slot())
    }

    nonisolated static func sections(points: [CLLocationCoordinate2D], cells: [String: [Int]], slot: Int) -> [Section] {
        var result: [Section] = []
        for (a, b) in zip(points, points.dropFirst()) {
            let hash = geohash(latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2)
            let ratio = cells[hash].flatMap { slot < $0.count && $0[slot] > 0 ? $0[slot] : nil } ?? 100
            let level = ratio < 40 ? 2 : ratio < 60 ? 1 : 0
            guard level > 0 else { continue }
            if let last = result.last, last.level == level,
               let end = last.coordinates.last, end.latitude == a.latitude, end.longitude == a.longitude {
                result[result.count - 1].coordinates.append(b)
            } else {
                result.append(Section(id: result.count, coordinates: [a, b], level: level))
            }
        }
        return result
    }

    private nonisolated static let base32 = Array("0123456789bcdefghjkmnpqrstuvwxyz")

    /// 6 karakterlik geohash.
    nonisolated static func geohash(latitude: Double, longitude: Double, length: Int = 6) -> String {
        var lat = (-90.0, 90.0)
        var lon = (-180.0, 180.0)
        var out = ""
        var bits = 0
        var value = 0
        var even = true
        while out.count < length {
            if even {
                let mid = (lon.0 + lon.1) / 2
                value <<= 1
                if longitude >= mid { value |= 1; lon.0 = mid } else { lon.1 = mid }
            } else {
                let mid = (lat.0 + lat.1) / 2
                value <<= 1
                if latitude >= mid { value |= 1; lat.0 = mid } else { lat.1 = mid }
            }
            even.toggle()
            bits += 1
            if bits == 5 {
                out.append(base32[value])
                bits = 0
                value = 0
            }
        }
        return out
    }
}
