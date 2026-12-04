import CoreLocation
import Foundation
import Observation
import UIKit

/// Eşleşen cihazlarla canlı konum paylaşımı. Konum kullanıcının kendi sunucusu üzerinden gider
/// (bkz. server/README.md). Ayarlardan açılmadıkça hiçbir şey gönderilmez.
@MainActor
@Observable
final class LiveShare: NSObject, CLLocationManagerDelegate {
    static let shared = LiveShare()

    struct Peer: Codable, Identifiable, Equatable {
        var id: String
        var name: String?
        var lat: Double
        var lon: Double
        var course: Double?
        /// Navigasyondaysa hedef adı ve tahmini varış (Unix saniye).
        var dest: String?
        var eta: Double?
        /// Sunucunun son güncelleme zamanı (Unix milisaniye).
        var at: Double

        var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
        var displayName: String { name?.isEmpty == false ? name! : "Eşleşen cihaz" }
        var updated: Date { Date(timeIntervalSince1970: at / 1000) }
        var etaDate: Date? { eta.map { Date(timeIntervalSince1970: $0) } }
        /// Haritada: "Ali · 22:40" (navigasyondaysa varış saati).
        var mapLabel: String {
            guard let etaDate else { return displayName }
            return "\(displayName) · \(etaDate.formatted(date: .omitted, time: .shortened))"
        }
    }

    /// Konvoy: odadaki birinin herkese önerdiği mola noktası.
    struct Mola: Codable, Equatable {
        var lat: Double
        var lon: Double
        var name: String
        var by: String?
        var uye: String?
        /// Sunucunun kayıt zamanı (Unix milisaniye).
        var at: Double

        var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
        var place: Place { Place(name: name, coordinate: coordinate) }
        var byText: String { by?.isEmpty == false ? "\(by!) önerdi" : "Konvoydan biri önerdi" }
    }

    /// Paylaşım süreleri; nil = ben durdurana kadar.
    static let durations: [(title: String, seconds: TimeInterval?)] = [
        ("Sürekli (ben durdurana kadar)", nil), ("1 saat", 3600), ("3 saat", 3 * 3600), ("8 saat", 8 * 3600)
    ]

    // Ayarlar
    var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "liveShareEnabled")
            if !enabled { stop() }
        }
    }
    var serverURL: String { didSet { defaults.set(serverURL, forKey: "liveShareServer") } }
    var token: String { didSet { defaults.set(token, forKey: "liveShareToken") } }
    var name: String { didSet { defaults.set(name, forKey: "liveShareName") } }

    // Oturum
    private(set) var code: String?
    private(set) var until: Date?
    private(set) var peers: [Peer] = []
    private(set) var lastError: String?
    /// Odanın ortak mola noktası (konvoy).
    private(set) var mola: Mola?
    /// Başkasının yeni önerdiği, henüz sorulmamış mola: ana ekran "rotaya ekleyeyim mi?" diye sorar.
    var molaToAsk: Mola?

    var isActive: Bool { code != nil }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let memberID: String
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// Uygulama kapalıyken de konum gitsin diye "önemli konum değişikliği" izlenir (~500 m'de bir, pil dostu).
    @ObservationIgnored private let backgroundLocation = CLLocationManager()

    private override init() {
        // super.init'ten önce self kullanılamaz; ayarlar doğrudan okunur.
        let stored = UserDefaults.standard
        enabled = stored.bool(forKey: "liveShareEnabled")
        serverURL = stored.string(forKey: "liveShareServer") ?? ""
        token = stored.string(forKey: "liveShareToken") ?? ""
        name = stored.string(forKey: "liveShareName") ?? ""
        let id = stored.string(forKey: "liveShareMember") ?? UUID().uuidString
        stored.set(id, forKey: "liveShareMember")
        memberID = id
        super.init()
        backgroundLocation.delegate = self
        // Uygulama kapanıp açılınca süresi dolmamış paylaşım devam etsin.
        if enabled, let saved = defaults.string(forKey: "liveShareCode") {
            let end = defaults.object(forKey: "liveShareUntil") as? Date
            if end.map({ $0 > Date() }) ?? true {
                code = saved
                until = end
                startLoop()
            } else {
                clearSession()
            }
        }
    }

    /// Yeni kod üretir (ya da verilen koda katılır) ve paylaşımı başlatır.
    func start(joining joinCode: String? = nil, duration: TimeInterval?) {
        let cleaned = joinCode.map(Self.normalize)
        guard enabled, cleaned.map({ !$0.isEmpty }) ?? true else { return }
        code = cleaned ?? Self.makeCode()
        until = duration.map { Date().addingTimeInterval($0) }
        lastError = nil
        peers = []
        defaults.set(code, forKey: "liveShareCode")
        defaults.set(until, forKey: "liveShareUntil")
        startLoop()
    }

    /// Paylaşım açıkken arka plan izlemesi açık, kapalıyken kapalı.
    private func watchInBackground(_ on: Bool) {
        if on {
            backgroundLocation.requestAlwaysAuthorization()
            backgroundLocation.startMonitoringSignificantLocationChanges()
        } else {
            backgroundLocation.stopMonitoringSignificantLocationChanges()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        MainActor.assumeIsolated {
            guard isActive, UIApplication.shared.applicationState != .active else { return }
            if let until, until <= Date() {
                stop()
                return
            }
            // Uygulama arka planda ya da kapalıyken: sistemin verdiği kısa sürede yalnızca konumu gönder.
            let task = UIApplication.shared.beginBackgroundTask()
            Task {
                await sync(location: last, fetchPeers: false)
                UIApplication.shared.endBackgroundTask(task)
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        watchInBackground(false)
        if let request = request(method: "DELETE", member: true) {
            Task { _ = try? await URLSession.shared.data(for: request) }
        }
        clearSession()
    }

    private func updateMola(_ new: Mola?) {
        mola = new
        let seenKey = "liveShareMolaSeen"
        guard let new, new.uye != memberID, defaults.double(forKey: seenKey) != new.at else { return }
        defaults.set(new.at, forKey: seenKey)
        molaToAsk = new
    }

    /// Konvoydaki herkese mola noktası önerir (öncekinin yerine geçer).
    func shareMola(_ place: Place) async {
        guard var put = request(path: "_mola", method: "PUT") else { return }
        let body: [String: Any] = ["lat": place.latitude, "lon": place.longitude, "name": place.name,
                                   "by": name, "uye": memberID]
        put.httpBody = try? JSONSerialization.data(withJSONObject: body)
        put.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            try Self.check(try await URLSession.shared.data(for: put))
            await sync()
        } catch {
            lastError = (error as? ShareError)?.message ?? "Sunucuya bağlanılamadı."
        }
    }

    func clearMola() async {
        guard let delete = request(path: "_mola", method: "DELETE") else { return }
        _ = try? await URLSession.shared.data(for: delete)
        mola = nil
    }

    private func clearSession() {
        code = nil
        until = nil
        peers = []
        mola = nil
        defaults.removeObject(forKey: "liveShareCode")
        defaults.removeObject(forKey: "liveShareUntil")
    }

    private func startLoop() {
        watchInBackground(true)
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let until = self.until, until <= Date() {
                    self.stop()
                    return
                }
                await self.sync()
                // Yönlendirmede daha sık, beklerken daha seyrek (pil).
                try? await Task.sleep(for: .seconds(NavigationManager.shared.isNavigating ? 4 : 10))
            }
        }
    }

    private func sync(location override: CLLocation? = nil, fetchPeers: Bool = true) async {
        do {
            let nav = NavigationManager.shared
            if let location = override ?? nav.location ?? backgroundLocation.location, var put = request(method: "PUT", member: true) {
                var body: [String: Any] = [
                    "lat": location.coordinate.latitude,
                    "lon": location.coordinate.longitude,
                    "name": name
                ]
                if location.course >= 0 { body["course"] = location.course }
                if let until { body["until"] = until.timeIntervalSince1970 }
                if nav.isNavigating, let eta = nav.eta {
                    body["eta"] = eta.timeIntervalSince1970
                    body["dest"] = nav.destination?.name
                }
                put.httpBody = try JSONSerialization.data(withJSONObject: body)
                put.setValue("application/json", forHTTPHeaderField: "Content-Type")
                try Self.check(try await URLSession.shared.data(for: put))
            }
            guard fetchPeers else { return }
            guard let get = request(method: "GET", member: false) else {
                lastError = "Sunucu adresi geçersiz. Menü > Canlı konum'dan düzelt."
                return
            }
            let data = try Self.check(try await URLSession.shared.data(for: get))
            struct Reply: Decodable { var members: [Peer]; var mola: Mola? }
            let reply = try JSONDecoder().decode(Reply.self, from: data)
            peers = reply.members
            updateMola(reply.mola)
            lastError = nil
        } catch {
            lastError = (error as? ShareError)?.message ?? "Sunucuya bağlanılamadı."
        }
    }

    private struct ShareError: Error { var message: String }

    @discardableResult
    private static func check(_ result: (Data, URLResponse)) throws -> Data {
        let status = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return result.0
        case 401: throw ShareError(message: "Sunucu şifresi (token) yanlış.")
        case 403: throw ShareError(message: "Bu eşleşmede yer kalmadı.")
        default: throw ShareError(message: "Sunucu hata verdi (\(status)).")
        }
    }

    private func request(method: String, member: Bool) -> URLRequest? {
        request(path: member ? memberID : nil, method: method)
    }

    private func request(path suffix: String?, method: String) -> URLRequest? {
        guard let code else { return nil }
        let base = serverURL.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var path = "\(base)/r/\(code)"
        if let suffix { path += "/\(suffix)" } else { path += "?me=\(memberID)" }
        guard base.hasPrefix("http"), let url = URL(string: path) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = method
        if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    /// Karışması kolay harfler (0/O, 1/I) olmadan 6 karakter.
    static func makeCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in alphabet.randomElement()! })
    }

    static func normalize(_ code: String) -> String {
        code.uppercased(with: Locale(identifier: "en_US")).filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}
