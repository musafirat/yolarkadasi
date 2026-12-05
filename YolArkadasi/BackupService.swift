import CoreLocation
import Foundation
import Observation

/// Sık kullanılanlar, yolculuk geçmişi, araçlar ve dolum kaydının kendi sunucuda yedeği (server/yedek.js).
/// Aynı yedek kodunu giren iPhone ve Android cihazlar eşitlenir. Her bölümde en son değiştiren kazanır;
/// bir cihaz bir koda ilk bağlandığında iki taraftaki kayıtlar birleştirilir, hiçbir şey silinmez.
@MainActor
@Observable
final class BackupService {
    static let shared = BackupService()

    enum Section: String, CaseIterable { case favorites, trips, vehicles }

    private(set) var enabled: Bool
    private(set) var code: String
    private(set) var lastSync: Date?
    private(set) var lastError: String?
    private(set) var syncing = false

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var pending: Task<Void, Never>?
    /// Sunucudan gelen veri yazılırken mağazaların "değişti" haberi yok sayılır.
    @ObservationIgnored private var applying = false

    private init() {
        enabled = defaults.bool(forKey: "backupEnabled")
        code = defaults.string(forKey: "backupCode") ?? ""
        lastSync = defaults.object(forKey: "backupLastSync") as? Date
    }

    /// Yeni yedek kodu üretir ya da başka cihazın kodunu kullanır, sonra eşitler.
    func setUp(joining: String?) {
        let cleaned = joining.map(LiveShare.normalize) ?? ""
        code = cleaned.isEmpty ? Self.makeCode() : cleaned
        enabled = true
        lastError = nil
        defaults.set(true, forKey: "backupEnabled")
        defaults.set(code, forKey: "backupCode")
        syncSoon()
    }

    func turnOff() {
        enabled = false
        pending?.cancel()
        defaults.set(false, forKey: "backupEnabled")
    }

    /// Mağazalar kendi verisi değişince çağırır.
    func changed(_ section: Section) {
        guard !applying else { return }
        defaults.set(Date().timeIntervalSince1970 * 1000, forKey: "backupAt_\(section.rawValue)")
        if enabled { syncSoon(after: 5) }
    }

    /// Uygulama açılınca ve değişiklikten birkaç saniye sonra.
    func syncSoon(after seconds: Double = 0) {
        guard enabled, !code.isEmpty else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    private func stamp(_ section: Section) -> Double {
        defaults.double(forKey: "backupAt_\(section.rawValue)")
    }

    private func sync() async {
        let share = LiveShare.shared
        let base = share.serverURL.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let joinedKey = "backupJoined_\(code)"
        let joined = defaults.bool(forKey: joinedKey)
        guard base.hasPrefix("http"), let url = URL(string: "\(base)/yedek/\(code)\(joined ? "" : "?birlestir=1")") else {
            lastError = "Önce sunucu adresini yaz."
            return
        }
        syncing = true
        defer { syncing = false }
        do {
            let body = BackupDocument(sections: .init(
                favorites: .init(updatedAt: stamp(.favorites), data: BackupFormat.favorites()),
                trips: .init(updatedAt: stamp(.trips), data: BackupFormat.trips()),
                vehicles: .init(updatedAt: stamp(.vehicles), data: BackupFormat.vehicles())))
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.httpMethod = "PUT"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let token = share.token.trimmingCharacters(in: .whitespaces)
            if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            request.httpBody = try JSONEncoder().encode(body)
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else {
                lastError = status == 401 ? "Sunucu şifresi (token) yanlış." : "Sunucu hata verdi (\(status))."
                return
            }
            let remote = try JSONDecoder().decode(BackupDocument.self, from: data).sections
            applying = true
            defer { applying = false }
            if let entry = remote.favorites, !joined || entry.updatedAt > stamp(.favorites) {
                BackupFormat.apply(entry.data)
                defaults.set(entry.updatedAt, forKey: "backupAt_favorites")
            }
            if let entry = remote.trips, !joined || entry.updatedAt > stamp(.trips) {
                BackupFormat.apply(entry.data)
                defaults.set(entry.updatedAt, forKey: "backupAt_trips")
            }
            if let entry = remote.vehicles, !joined || entry.updatedAt > stamp(.vehicles) {
                BackupFormat.apply(entry.data)
                defaults.set(entry.updatedAt, forKey: "backupAt_vehicles")
            }
            defaults.set(true, forKey: joinedKey)
            lastSync = Date()
            defaults.set(lastSync, forKey: "backupLastSync")
            lastError = nil
        } catch {
            lastError = "Sunucuya ulaşılamadı."
        }
    }

    /// Karışmayan harflerle 12 karakter.
    static func makeCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<12).map { _ in alphabet.randomElement()! })
    }
}

// MARK: - Ortak biçim (Android ile aynı): tarihler epoch ms, mesafe metre, süre saniye.

struct BackupDocument: Codable {
    struct Entry<T: Codable>: Codable {
        var updatedAt: Double
        var data: T
    }

    struct Sections: Codable {
        var favorites: Entry<BackupFormat.FavoritesItem>?
        var trips: Entry<[BackupFormat.TripItem]>?
        var vehicles: Entry<BackupFormat.VehiclesItem>?

        init(favorites: Entry<BackupFormat.FavoritesItem>?, trips: Entry<[BackupFormat.TripItem]>?, vehicles: Entry<BackupFormat.VehiclesItem>?) {
            self.favorites = favorites
            self.trips = trips
            self.vehicles = vehicles
        }

        /// Bozuk bir bölüm diğerlerini engellemesin.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            favorites = try? c.decodeIfPresent(Entry<BackupFormat.FavoritesItem>.self, forKey: .favorites)
            trips = try? c.decodeIfPresent(Entry<[BackupFormat.TripItem]>.self, forKey: .trips)
            vehicles = try? c.decodeIfPresent(Entry<BackupFormat.VehiclesItem>.self, forKey: .vehicles)
        }
    }

    var sections: Sections
}

@MainActor
enum BackupFormat {
    struct PlaceItem: Codable {
        var name: String
        var subtitle: String?
        var lat: Double
        var lon: Double
        var icon: String?
    }

    struct FavoritesItem: Codable {
        var home: PlaceItem?
        var work: PlaceItem?
        var favorites: [PlaceItem]?
    }

    struct TripItem: Codable {
        var date: Double
        var origin: String?
        var destination: String
        var distance: Double
        var duration: Double
        var maxSpeedKmh: Int?
        var fuelCost: Double?
        var walking: Bool?
    }

    struct VehicleItem: Codable {
        var id: String
        var name: String
        var fuel: String
        var consumption: Double
        var odometer: Double?
        var inspection: Double?
        var insurance: Double?
        var kasko: Double?
        var nextOilKm: Double?
        var nextTireKm: Double?
        var warnedOilKm: Double?
        var warnedTireKm: Double?
    }

    struct FuelItem: Codable {
        var date: Double
        var vehicleId: String
        var amount: Double
        var cost: Double
        var odometer: Double?
        var fullTank: Bool
    }

    struct VehiclesItem: Codable {
        var vehicles: [VehicleItem]?
        var fuelLog: [FuelItem]?
    }

    // Dışa aktar

    static func favorites() -> FavoritesItem {
        let store = FavoritesStore.shared
        return FavoritesItem(home: store.home.map(item), work: store.work.map(item), favorites: store.favorites.map(item))
    }

    static func trips() -> [TripItem] {
        TripRecorder.shared.trips.map {
            TripItem(date: ms($0.date), origin: $0.origin, destination: $0.destination, distance: $0.distance,
                 duration: $0.duration, maxSpeedKmh: $0.maxSpeedKmh, fuelCost: $0.fuelCost, walking: $0.walking)
        }
    }

    static func vehicles() -> VehiclesItem {
        let store = VehicleStore.shared
        return VehiclesItem(
            vehicles: store.vehicles.map {
                VehicleItem(id: idString($0.id), name: $0.name, fuel: $0.fuel.rawValue, consumption: $0.consumption,
                            odometer: $0.odometer, inspection: $0.inspection.map(ms), insurance: $0.insurance.map(ms),
                            kasko: $0.kasko.map(ms), nextOilKm: $0.nextOilKm, nextTireKm: $0.nextTireKm,
                            warnedOilKm: $0.warnedOilKm, warnedTireKm: $0.warnedTireKm)
            },
            fuelLog: store.fuelLog.map {
                FuelItem(date: ms($0.date), vehicleId: idString($0.vehicleID), amount: $0.amount, cost: $0.cost,
                         odometer: $0.odometer, fullTank: $0.fullTank)
            })
    }

    // İçe aktar

    static func apply(_ data: FavoritesItem) {
        FavoritesStore.shared.replaceAll(
            home: data.home.map { place($0, name: "Ev") },
            work: data.work.map { place($0, name: "İş") },
            favorites: (data.favorites ?? []).map { place($0, name: nil) })
    }

    static func apply(_ data: [TripItem]) {
        TripRecorder.shared.replaceAll(data.map {
            Trip(date: date($0.date), origin: $0.origin, destination: $0.destination, distance: $0.distance,
                             duration: $0.duration, maxSpeedKmh: $0.maxSpeedKmh ?? 0, fuelCost: $0.fuelCost, walking: $0.walking)
        })
    }

    static func apply(_ data: VehiclesItem) {
        VehicleStore.shared.replaceAll(
            vehicles: (data.vehicles ?? []).map {
                Vehicle(id: uuid($0.id), name: $0.name, fuel: FuelType(rawValue: $0.fuel.lowercased()) ?? .gasoline,
                        consumption: $0.consumption, odometer: $0.odometer, inspection: $0.inspection.map(date),
                        insurance: $0.insurance.map(date), kasko: $0.kasko.map(date), nextOilKm: $0.nextOilKm,
                        nextTireKm: $0.nextTireKm, warnedOilKm: $0.warnedOilKm, warnedTireKm: $0.warnedTireKm)
            },
            fuelLog: (data.fuelLog ?? []).map {
                FuelEntry(date: date($0.date), vehicleID: uuid($0.vehicleId), amount: $0.amount, cost: $0.cost,
                          odometer: $0.odometer, fullTank: $0.fullTank)
            })
    }

    // Yardımcılar

    private static func item(_ place: Place) -> PlaceItem {
        PlaceItem(name: place.name, subtitle: nil, lat: place.latitude, lon: place.longitude, icon: place.icon)
    }

    private static func place(_ item: PlaceItem, name: String?) -> Place {
        var place = Place(name: name ?? item.name, coordinate: .init(latitude: item.lat, longitude: item.lon))
        place.icon = item.icon
        return place
    }

    nonisolated static func ms(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }
    nonisolated static func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

    /// Android'in eski sayısal araç kimlikleri UUID'ye sıfırla doldurularak çevrilir; geri giderken yine sayı olur.
    nonisolated private static let numericPrefix = "00000000-0000-0000-0000-"

    nonisolated static func uuid(_ id: String) -> UUID {
        if let uuid = UUID(uuidString: id) { return uuid }
        if let number = UInt64(id), number < (1 << 48),
           let uuid = UUID(uuidString: numericPrefix + String(format: "%012llX", number)) { return uuid }
        return UUID()
    }

    nonisolated static func idString(_ uuid: UUID) -> String {
        let text = uuid.uuidString
        if text.hasPrefix(numericPrefix), let number = UInt64(text.dropFirst(numericPrefix.count), radix: 16) {
            return String(number)
        }
        return text
    }
}
