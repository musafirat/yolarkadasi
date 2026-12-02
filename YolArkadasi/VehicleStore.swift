import Foundation
import Observation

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

    /// Fiyat girilmemişse kullanılacak yaklaşık değer (TL).
    var defaultPrice: Double {
        switch self {
        case .gasoline: 45
        case .diesel: 46
        case .lpg: 24
        case .electric: 9
        }
    }
}

struct Vehicle: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var fuel: FuelType
    /// 100 km'de L ya da kWh.
    var consumption: Double
}

struct FuelEstimate {
    let amount: Double
    let unit: String
    let cost: Double

    var text: String {
        let amountText = amount.formatted(.number.precision(.fractionLength(1)))
        let costText = cost.formatted(.number.precision(.fractionLength(0)))
        return "≈ \(amountText) \(unit) · \(costText) ₺"
    }
}

/// Kullanıcının araçları, seçili araç ve yakıt fiyatları; rota için tahmini yakıt ve maliyet.
@MainActor
@Observable
final class VehicleStore {
    static let shared = VehicleStore()

    private(set) var vehicles: [Vehicle] = []
    var selectedID: UUID? { didSet { defaults.set(selectedID?.uuidString, forKey: "selectedVehicle") } }
    /// Yakıt cinsine göre birim fiyat (TL / L ya da TL / kWh).
    private(set) var prices: [FuelType: Double] = [:]

    private let defaults = UserDefaults.standard

    private init() {
        if let data = defaults.data(forKey: "vehicles") {
            vehicles = (try? JSONDecoder().decode([Vehicle].self, from: data)) ?? []
        }
        if let data = defaults.data(forKey: "fuelPrices") {
            prices = (try? JSONDecoder().decode([FuelType: Double].self, from: data)) ?? [:]
        }
        selectedID = defaults.string(forKey: "selectedVehicle").flatMap(UUID.init)
    }

    var selected: Vehicle? { vehicles.first { $0.id == selectedID } ?? vehicles.first }

    func price(for fuel: FuelType) -> Double { prices[fuel] ?? fuel.defaultPrice }

    func setPrice(_ price: Double, for fuel: FuelType) {
        prices[fuel] = price
        if let data = try? JSONEncoder().encode(prices) { defaults.set(data, forKey: "fuelPrices") }
    }

    func save(_ vehicle: Vehicle) {
        if let index = vehicles.firstIndex(where: { $0.id == vehicle.id }) {
            vehicles[index] = vehicle
        } else {
            vehicles.append(vehicle)
            if vehicles.count == 1 { selectedID = vehicle.id }
        }
        persist()
    }

    func delete(at offsets: IndexSet) {
        vehicles.remove(atOffsets: offsets)
        persist()
    }

    /// Seçili araçla bu mesafenin tahmini yakıtı ve maliyeti. Araç yoksa nil.
    func estimate(distance meters: Double) -> FuelEstimate? {
        guard let vehicle = selected, vehicle.consumption > 0 else { return nil }
        let amount = meters / 100_000 * vehicle.consumption
        return FuelEstimate(amount: amount, unit: vehicle.fuel.unit, cost: amount * price(for: vehicle.fuel))
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(vehicles) { defaults.set(data, forKey: "vehicles") }
    }
}
