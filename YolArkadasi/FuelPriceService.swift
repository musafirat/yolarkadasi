import CoreLocation
import Foundation

/// Güncel pompa fiyatları: bulunduğun ilin Opet fiyat listesinden (resmî olmayan, herkese açık uç nokta).
/// Uç nokta değişir ya da cevap vermezse nil döner; o zaman kullanıcının girdiği / son dolumdaki fiyat kullanılır.
enum FuelPriceService {
    struct Result {
        var prices: [FuelType: Double]
        var province: String
    }

    /// Konumdan ili bulup fiyatları çeker.
    static func fetch(near location: CLLocation) async -> Result? {
        guard let placemark = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "tr_TR")).first,
              let province = placemark.administrativeArea,
              let code = plateCode(for: province) else { return nil }
        guard let prices = await fetch(provinceCode: code), !prices.isEmpty else { return nil }
        return Result(prices: prices, province: province)
    }

    static func fetch(provinceCode: Int) async -> [FuelType: Double]? {
        guard let url = URL(string: "https://api.opet.com.tr/api/fuelprices/prices?ProvinceCode=\(provinceCode)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("tr-TR", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let prices = parse(json)
        return prices.isEmpty ? nil : prices
    }

    /// Cevabın yapısına sıkı sıkıya bağlı kalmadan: içinde ürün adı ve fiyatı olan her nesneyi toplar,
    /// ürün adına göre yakıt cinsine eşler. Aynı cinste birden çok ürün varsa (ör. premium) en ucuz ürünün
    /// ilçeler arası ortanca fiyatı alınır.
    static func parse(_ json: Any) -> [FuelType: Double] {
        var byName: [String: [Double]] = [:]
        collect(json, into: &byName)

        var result: [FuelType: Double] = [:]
        for fuel in [FuelType.gasoline, .diesel, .lpg] {
            let medians = byName
                .filter { matches($0.key, fuel) }
                .compactMap { median($0.value) }
            if let best = medians.min() { result[fuel] = best }
        }
        return result
    }

    private static func collect(_ value: Any, into byName: inout [String: [Double]]) {
        if let array = value as? [Any] {
            array.forEach { collect($0, into: &byName) }
        } else if let dict = value as? [String: Any] {
            let name = dict.first { $0.key.lowercased().contains("name") && ($0.value as? String)?.isEmpty == false }?.value as? String
            let price = dict.first { key, value in
                let key = key.lowercased()
                return (key.contains("amount") || key.contains("price")) && number(value) != nil
            }.flatMap { number($0.value) }
            if let name, let price, (5...500).contains(price) {
                byName[name, default: []].append(price)
            }
            dict.values.forEach { collect($0, into: &byName) }
        }
    }

    private static func number(_ value: Any) -> Double? {
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.doubleValue }
        if let s = value as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    private static func matches(_ productName: String, _ fuel: FuelType) -> Bool {
        let name = normalize(productName)
        switch fuel {
        case .gasoline: return name.contains("benzin") && !name.contains("kalorifer")
        case .diesel: return name.contains("motorin") || name.contains("diesel") || name.contains("dizel")
        case .lpg: return name.contains("otogaz") || name.contains("lpg")
        case .electric: return false
        }
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR"))
            .replacingOccurrences(of: "ı", with: "i")
    }

    /// İl adından plaka kodu.
    static func plateCode(for province: String) -> Int? {
        let key = normalize(province)
        return provinces.firstIndex { normalize($0) == key }.map { $0 + 1 }
    }

    /// Plaka sırasıyla 81 il (indeks + 1 = plaka kodu).
    private static let provinces = [
        "Adana", "Adıyaman", "Afyonkarahisar", "Ağrı", "Amasya", "Ankara", "Antalya", "Artvin", "Aydın", "Balıkesir",
        "Bilecik", "Bingöl", "Bitlis", "Bolu", "Burdur", "Bursa", "Çanakkale", "Çankırı", "Çorum", "Denizli",
        "Diyarbakır", "Edirne", "Elazığ", "Erzincan", "Erzurum", "Eskişehir", "Gaziantep", "Giresun", "Gümüşhane", "Hakkari",
        "Hatay", "Isparta", "Mersin", "İstanbul", "İzmir", "Kars", "Kastamonu", "Kayseri", "Kırklareli", "Kırşehir",
        "Kocaeli", "Konya", "Kütahya", "Malatya", "Manisa", "Kahramanmaraş", "Mardin", "Muğla", "Muş", "Nevşehir",
        "Niğde", "Ordu", "Rize", "Sakarya", "Samsun", "Siirt", "Sinop", "Sivas", "Tekirdağ", "Tokat",
        "Trabzon", "Tunceli", "Şanlıurfa", "Uşak", "Van", "Yozgat", "Zonguldak", "Aksaray", "Bayburt", "Karaman",
        "Kırıkkale", "Batman", "Şırnak", "Bartın", "Ardahan", "Iğdır", "Yalova", "Karabük", "Kilis", "Osmaniye", "Düzce"
    ]
}
