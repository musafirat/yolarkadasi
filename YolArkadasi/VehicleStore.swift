import CoreLocation
import Foundation
import Observation
import UserNotifications

enum FuelType: String, Codable, CaseIterable, Identifiable {
    case gasoline, diesel, lpg, electric

    var id: Self { self }

    var title: String {
        switch self {
        case .gasoline: "Benzin"
        case .diesel: "Dizel"
        case .lpg: "LPG"
        case .electric: "Elektrik"
        }
    }

    /// Tüketim ve fiyat birimi.
    var unit: String { self == .electric ? "kWh" : "L" }
}

struct Vehicle: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var fuel: FuelType
    /// 100 km'de L ya da kWh. Dolum kayıtlarından ölçülünce kendiliğinden güncellenir.
    var consumption: Double

    // Bakım (hepsi isteğe bağlı; eski kayıtlar da okunabilsin diye opsiyonel).
    /// Kilometre sayacı; yönlendirmeli yolculuklar ve dolumlarla güncellenir.
    var odometer: Double?
    var inspection: Date?
    var insurance: Date?
    var kasko: Date?
    var nextOilKm: Double?
    var nextTireKm: Double?
    var warnedOilKm: Double?
    var warnedTireKm: Double?
}

/// Bir yakıt / şarj dolumu.
struct FuelEntry: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var vehicleID: UUID
    /// L ya da kWh.
    var amount: Double
    /// Ödenen toplam (TL).
    var cost: Double
    var odometer: Double?
    var fullTank: Bool
}

struct FuelEstimate {
    let amount: Double
    let unit: String
    /// Fiyat bilinmiyorsa nil (uydurma fiyat gösterilmez).
    let cost: Double?

    var text: String {
        let amountText = amount.formatted(.number.precision(.fractionLength(1)))
        guard let cost else { return "≈ \(amountText) \(unit)" }
        return "≈ \(amountText) \(unit) · \(cost.formatted(.number.precision(.fractionLength(0)))) ₺"
    }
}

/// Kullanıcının araçları, seçili araç ve yakıt fiyatları; rota için tahmini yakıt ve maliyet.
@MainActor
@Observable
final class VehicleStore {
    static let shared = VehicleStore()

    private(set) var vehicles: [Vehicle] = []
    var selectedID: UUID? { didSet { defaults.set(selectedID?.uuidString, forKey: "selectedVehicle") } }
    /// Kullanıcının girdiği ya da dolumda ödediği birim fiyat (TL / L ya da TL / kWh) ve tarihi.
    private(set) var prices: [FuelType: Double] = [:]
    private(set) var priceDates: [FuelType: Date] = [:]
    /// İnternetten çekilen güncel pompa fiyatları (Opet, bulunduğun il).
    private(set) var livePrices: [FuelType: Double] = [:]
    private(set) var liveDate: Date?
    private(set) var liveProvince: String?
    private(set) var fuelLog: [FuelEntry] = []

    private let defaults = UserDefaults.standard

    private init() {
        if let data = defaults.data(forKey: "vehicles") {
            vehicles = (try? JSONDecoder().decode([Vehicle].self, from: data)) ?? []
        }
        if let data = defaults.data(forKey: "fuelPrices") {
            prices = (try? JSONDecoder().decode([FuelType: Double].self, from: data)) ?? [:]
        }
        if let data = defaults.data(forKey: "fuelPriceDates") {
            priceDates = (try? JSONDecoder().decode([FuelType: Date].self, from: data)) ?? [:]
        }
        if let data = defaults.data(forKey: "livePrices") {
            livePrices = (try? JSONDecoder().decode([FuelType: Double].self, from: data)) ?? [:]
        }
        liveDate = defaults.object(forKey: "livePriceDate") as? Date
        liveProvince = defaults.string(forKey: "livePriceProvince")
        if let data = defaults.data(forKey: "fuelLog") {
            fuelLog = (try? JSONDecoder().decode([FuelEntry].self, from: data)) ?? []
        }
        selectedID = defaults.string(forKey: "selectedVehicle").flatMap(UUID.init)
    }

    var selected: Vehicle? { vehicles.first { $0.id == selectedID } ?? vehicles.first }

    /// Hangisi daha yeniyse: senin girdiğin / ödediğin fiyat ya da internetten gelen güncel fiyat.
    func price(for fuel: FuelType) -> Double? {
        switch priceSource(for: fuel) {
        case .live: livePrices[fuel]
        case .manual: prices[fuel]
        case nil: nil
        }
    }

    enum PriceSource { case live, manual }

    func priceSource(for fuel: FuelType) -> PriceSource? {
        let manualDate = prices[fuel] == nil ? nil : (priceDates[fuel] ?? .distantPast)
        let live = livePrices[fuel] == nil ? nil : liveDate
        switch (manualDate, live) {
        case (nil, nil): return nil
        case (_, nil): return .manual
        case (nil, _): return .live
        case let (m?, l?): return m > l ? .manual : .live
        }
    }

    func setPrice(_ price: Double?, for fuel: FuelType) {
        prices[fuel] = price
        priceDates[fuel] = price == nil ? nil : Date()
        if let data = try? JSONEncoder().encode(prices) { defaults.set(data, forKey: "fuelPrices") }
        if let data = try? JSONEncoder().encode(priceDates) { defaults.set(data, forKey: "fuelPriceDates") }
    }

    /// Güncel pompa fiyatlarını bulunduğun il için çeker. `force` değilse 6 saatte bir.
    /// Başarısız olursa false; eldeki fiyatlar korunur.
    @discardableResult
    func refreshLivePrices(near location: CLLocation, force: Bool = false) async -> Bool {
        if !force, let liveDate, Date().timeIntervalSince(liveDate) < 6 * 3600 { return true }
        guard let result = await FuelPriceService.fetch(near: location) else { return false }
        livePrices = result.prices
        liveDate = Date()
        liveProvince = result.province
        if let data = try? JSONEncoder().encode(livePrices) { defaults.set(data, forKey: "livePrices") }
        defaults.set(liveDate, forKey: "livePriceDate")
        defaults.set(liveProvince, forKey: "livePriceProvince")
        return true
    }

    func save(_ vehicle: Vehicle) {
        if let index = vehicles.firstIndex(where: { $0.id == vehicle.id }) {
            vehicles[index] = vehicle
        } else {
            vehicles.append(vehicle)
            if vehicles.count == 1 { selectedID = vehicle.id }
        }
        persist()
        scheduleDateReminders(for: vehicle)
    }

    func delete(at offsets: IndexSet) {
        for vehicle in offsets.map({ vehicles[$0] }) {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: Self.dateReminderIDs(vehicle))
        }
        vehicles.remove(atOffsets: offsets)
        persist()
    }

    // MARK: - Kilometre ve bakım

    /// Yönlendirmeli bir araç yolculuğu bitti: seçili aracın sayacına ekle, km bakımlarını kontrol et.
    func addDistance(_ meters: Double) {
        guard var vehicle = selected, let odometer = vehicle.odometer else { return }
        vehicle.odometer = odometer + meters / 1000
        checkKmReminders(&vehicle)
        update(vehicle)
    }

    private func checkKmReminders(_ vehicle: inout Vehicle) {
        guard let odometer = vehicle.odometer else { return }
        if let next = vehicle.nextOilKm, odometer >= next - 500, vehicle.warnedOilKm != next {
            vehicle.warnedOilKm = next
            notify("Yağ değişimi yaklaştı", "\(vehicle.name): yağ değişimine \(Self.kmText(next - odometer)) kaldı.")
        }
        if let next = vehicle.nextTireKm, odometer >= next - 500, vehicle.warnedTireKm != next {
            vehicle.warnedTireKm = next
            notify("Lastik değişimi yaklaştı", "\(vehicle.name): lastik değişimine \(Self.kmText(next - odometer)) kaldı.")
        }
    }

    private static func kmText(_ km: Double) -> String {
        km <= 0 ? "zamanı geldi, 0 km" : "\(Int(km.rounded())) km"
    }

    /// Muayene, sigorta ve kasko için 7 gün önce ve o gün sabah 10'da bildirim.
    private func scheduleDateReminders(for vehicle: Vehicle) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Self.dateReminderIDs(vehicle))
        let items: [(String, String, Date?)] = [
            ("inspection", "Araç muayenesi", vehicle.inspection),
            ("insurance", "Trafik sigortası", vehicle.insurance),
            ("kasko", "Kasko", vehicle.kasko)
        ]
        for (key, title, date) in items {
            guard let date else { continue }
            for daysBefore in [7, 0] {
                guard let day = Calendar.current.date(byAdding: .day, value: -daysBefore, to: date),
                      let fireDate = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: day),
                      fireDate > Date() else { continue }
                let content = UNMutableNotificationContent()
                content.title = "\(title): \(vehicle.name)"
                content.body = daysBefore == 0 ? "Bugün son gün." : "Bitişine 7 gün kaldı (\(date.formatted(date: .abbreviated, time: .omitted)))."
                content.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
                center.add(UNNotificationRequest(identifier: "maint-\(vehicle.id)-\(key)-\(daysBefore)",
                                                 content: content,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }
    }

    private static func dateReminderIDs(_ vehicle: Vehicle) -> [String] {
        ["inspection", "insurance", "kasko"].flatMap { key in [7, 0].map { "maint-\(vehicle.id)-\(key)-\($0)" } }
    }

    private func notify(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    // MARK: - Dolum kaydı

    /// Dolum kaydeder; birim fiyatı ve (iki "depo full" arasında) gerçek tüketimi günceller.
    func logFuel(amount: Double, cost: Double, odometer: Double?, fullTank: Bool) {
        guard var vehicle = selected, amount > 0 else { return }
        fuelLog.insert(FuelEntry(vehicleID: vehicle.id, amount: amount, cost: cost, odometer: odometer, fullTank: fullTank), at: 0)
        if cost > 0 { setPrice(cost / amount, for: vehicle.fuel) }
        if let odometer {
            vehicle.odometer = odometer
            checkKmReminders(&vehicle)
        }
        if let measured = measuredConsumption(for: vehicle.id) {
            vehicle.consumption = (measured * 10).rounded() / 10
        }
        update(vehicle)
        if let data = try? JSONEncoder().encode(fuelLog) { defaults.set(data, forKey: "fuelLog") }
    }

    /// Son iki "depo full" dolum arasında: harcanan yakıt / gidilen km × 100.
    func measuredConsumption(for vehicleID: UUID) -> Double? {
        Self.measuredConsumption(fuelLog.filter { $0.vehicleID == vehicleID })
    }

    nonisolated static func measuredConsumption(_ log: [FuelEntry]) -> Double? {
        let entries = log.filter { $0.odometer != nil }
            .sorted { $0.odometer! < $1.odometer! }
        let fullIndices = entries.indices.filter { entries[$0].fullTank }
        guard fullIndices.count >= 2 else { return nil }
        let start = fullIndices[fullIndices.count - 2], end = fullIndices[fullIndices.count - 1]
        let km = entries[end].odometer! - entries[start].odometer!
        guard km > 50 else { return nil }
        let used = entries[(start + 1)...end].reduce(0) { $0 + $1.amount }
        return used / km * 100
    }

    func entries(for vehicleID: UUID) -> [FuelEntry] { fuelLog.filter { $0.vehicleID == vehicleID } }

    private func update(_ vehicle: Vehicle) {
        guard let index = vehicles.firstIndex(where: { $0.id == vehicle.id }) else { return }
        vehicles[index] = vehicle
        persist()
    }

    /// Seçili araçla bu mesafenin tahmini yakıtı ve maliyeti. Araç yoksa nil.
    func estimate(distance meters: Double) -> FuelEstimate? {
        guard let vehicle = selected else { return nil }
        return Self.estimate(distance: meters, consumption: vehicle.consumption, fuel: vehicle.fuel, price: price(for: vehicle.fuel))
    }

    nonisolated static func estimate(distance meters: Double, consumption: Double, fuel: FuelType, price: Double?) -> FuelEstimate? {
        guard consumption > 0 else { return nil }
        let amount = meters / 100_000 * consumption
        return FuelEstimate(amount: amount, unit: fuel.unit, cost: price.map { amount * $0 })
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(vehicles) { defaults.set(data, forKey: "vehicles") }
        BackupService.shared.changed(.vehicles)
    }

    /// Yedekten gelen araçlar ve dolum kaydı (değişiklik sayılmaz). Tarih hatırlatmaları yeniden kurulur.
    func replaceAll(vehicles newVehicles: [Vehicle], fuelLog newLog: [FuelEntry]) {
        let center = UNUserNotificationCenter.current()
        for vehicle in vehicles {
            center.removePendingNotificationRequests(withIdentifiers: Self.dateReminderIDs(vehicle))
        }
        vehicles = newVehicles
        fuelLog = newLog.sorted { $0.date > $1.date }
        if let data = try? JSONEncoder().encode(vehicles) { defaults.set(data, forKey: "vehicles") }
        if let data = try? JSONEncoder().encode(fuelLog) { defaults.set(data, forKey: "fuelLog") }
        vehicles.forEach(scheduleDateReminders)
    }
}
