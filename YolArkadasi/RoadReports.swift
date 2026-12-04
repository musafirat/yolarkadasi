import CoreLocation
import Foundation
import Observation

/// Trafik, polis ve kaza ihbarları. Kullanıcının kendi sunucusuna gider (Canlı konum ayarındaki adres ve şifre).
/// Sunucu bir ihbarı ancak en az 3 farklı cihaz bildirince gösterir (bkz. server/ihbar.js).
@MainActor
@Observable
final class RoadReports {
    static let shared = RoadReports()

    enum Kind: String, CaseIterable, Identifiable {
        case trafik, polis, kaza
        var id: String { rawValue }
        var title: String {
            switch self {
            case .trafik: "Trafik"
            case .polis: "Polis"
            case .kaza: "Kaza"
            }
        }
        var symbol: String {
            switch self {
            case .trafik: "car.2.fill"
            case .polis: "light.beacon.max.fill"
            case .kaza: "car.side.rear.and.collision.and.car.side.front"
            }
        }
        var spoken: String {
            switch self {
            case .trafik: "trafik sıkışıklığı"
            case .polis: "polis kontrolü"
            case .kaza: "kaza"
            }
        }
    }

    struct Report: Identifiable, Equatable {
        let kind: Kind
        let coordinate: CLLocationCoordinate2D
        let count: Int
        var id: String { "\(kind.rawValue)-\(coordinate.latitude)-\(coordinate.longitude)" }
        static func == (a: Report, b: Report) -> Bool { a.id == b.id && a.count == b.count }
    }

    /// En az 3 cihazın onayladığı, çevredeki ihbarlar.
    private(set) var reports: [Report] = []

    @ObservationIgnored private let deviceID: String
    @ObservationIgnored private var lastFetch = Date.distantPast
    @ObservationIgnored private var fetching = false
    @ObservationIgnored private var announced: Set<String> = []

    private init() {
        let stored = UserDefaults.standard
        deviceID = stored.string(forKey: "reportDevice") ?? UUID().uuidString
        stored.set(deviceID, forKey: "reportDevice")
    }

    var isConfigured: Bool { request(path: "/ihbar") != nil }

    /// Bulunduğun yer için ihbar gönderir. Hata varsa kullanıcıya gösterilecek metni döndürür.
    func send(_ kind: Kind, at coordinate: CLLocationCoordinate2D) async -> String? {
        guard var request = request(path: "/ihbar") else {
            return "İhbar için Menü > Ayarlar > Canlı konum bölümüne kendi sunucunun adresini yaz."
        }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "tur": kind.rawValue, "lat": coordinate.latitude, "lon": coordinate.longitude, "cihaz": deviceID
        ])
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 { return "Sunucu şifresi (token) yanlış." }
            guard status == 200 else { return "İhbar gönderilemedi (\(status))." }
            lastFetch = .distantPast
            return nil
        } catch {
            return "Sunucuya ulaşılamadı."
        }
    }

    /// Yönlendirme sırasında her konumda çağrılır: dakikada bir sunucudan çeker,
    /// 500 m'den yakın ihbarı bir kez sesli söyler.
    func update(_ location: CLLocation, say: (String) -> Void) {
        if Date().timeIntervalSince(lastFetch) > 60, !fetching {
            lastFetch = Date()
            Task { await fetch(around: location.coordinate) }
        }
        for report in reports where !announced.contains(report.id) {
            let distance = location.distance(from: CLLocation(latitude: report.coordinate.latitude,
                                                              longitude: report.coordinate.longitude))
            if distance < 500 {
                announced.insert(report.id)
                say("Dikkat, ileride \(report.kind.spoken) bildirildi.")
            }
        }
    }

    /// Yönlendirme bitince haritadan kaldır.
    func clear() {
        reports = []
        announced = []
        lastFetch = .distantPast
    }

    private func fetch(around coordinate: CLLocationCoordinate2D) async {
        fetching = true
        defer { fetching = false }
        guard let request = request(path: "/ihbar?lat=\(coordinate.latitude)&lon=\(coordinate.longitude)"),
              let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = body["ihbarlar"] as? [[String: Any]] else { return }
        reports = list.compactMap { item in
            guard let kind = (item["tur"] as? String).flatMap(Kind.init(rawValue:)),
                  let lat = item["lat"] as? Double, let lon = item["lon"] as? Double else { return nil }
            return Report(kind: kind, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                          count: item["sayi"] as? Int ?? 3)
        }
    }

    private func request(path: String) -> URLRequest? {
        let share = LiveShare.shared
        let base = share.serverURL.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard base.hasPrefix("http"), let url = URL(string: base + path) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        if !share.token.isEmpty { request.setValue("Bearer \(share.token)", forHTTPHeaderField: "Authorization") }
        return request
    }
}
