import Foundation
import MapKit
import Observation
import UserNotifications

/// "Şu saatte çıkacağım": o saatte bildirim gelir, dokununca (uygulama açıksa hemen) yönlendirme başlar.
@MainActor
@Observable
final class DepartureScheduler {
    static let shared = DepartureScheduler()
    static let category = "DEPART"
    private static let requestID = "planned-departure"
    private static let soonRequestID = "planned-departure-soon"

    struct Plan: Codable {
        var place: Place
        var date: Date
        var walking: Bool
    }

    private(set) var plan: Plan?
    private let key = "plannedDeparture"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(Plan.self, from: data),
           saved.date > Date().addingTimeInterval(-3600) {
            plan = saved
        }
    }

    /// Bildirim izni yoksa false döner.
    /// Verilen saatte yola çıkılırsa, trafik tahminiyle yolculuk süresi.
    static func travelTime(to place: Place, walking: Bool, departure: Date) async -> TimeInterval? {
        let request = MKDirections.Request()
        request.source = .forCurrentLocation()
        request.destination = place.mapItem
        request.transportType = walking ? .walking : .automobile
        request.departureDate = max(departure, Date())
        return try? await MKDirections(request: request).calculateETA().expectedTravelTime
    }

    /// `note`: bildirime eklenecek trafik bilgisi. 15 dakika önce de hatırlatılır.
    func schedule(_ place: Place, walking: Bool, at date: Date, note: String? = nil) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Yola çıkma vakti"
        content.body = "\(place.name) için yönlendirme hazır. Dokun, başlasın." + (note.map { " \($0)" } ?? "")
        content.sound = .default
        content.categoryIdentifier = Self.category

        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let request = UNNotificationRequest(
            identifier: Self.requestID,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        )
        do {
            try await center.add(request)
        } catch {
            return false
        }
        center.removePendingNotificationRequests(withIdentifiers: [Self.soonRequestID])
        let soon = date.addingTimeInterval(-15 * 60)
        if soon > Date() {
            let early = UNMutableNotificationContent()
            early.title = "15 dakika sonra yola çıkıyorsun"
            early.body = "\(place.name)" + (note.map { ". \($0)" } ?? "")
            early.sound = .default
            let soonParts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: soon)
            try? await center.add(UNNotificationRequest(identifier: Self.soonRequestID, content: early,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: soonParts, repeats: false)))
        }
        plan = Plan(place: place, date: date, walking: walking)
        persist()
        return true
    }

    func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.requestID, Self.soonRequestID])
        plan = nil
        persist()
    }

    /// Bildirim geldiğinde ya da dokunulduğunda: rotayı hesaplayıp yönlendirmeyi başlatır.
    func fire() async {
        guard let plan else { return }
        self.plan = nil
        persist()
        let nav = NavigationManager.shared
        do {
            try await nav.preview(to: plan.place, by: plan.walking ? .walking : .automobile)
            nav.start()
        } catch {
            nav.say("Rota hesaplanamadı.")
        }
    }

    private func persist() {
        if let plan, let data = try? JSONEncoder().encode(plan) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
