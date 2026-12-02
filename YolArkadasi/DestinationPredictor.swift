import CoreLocation
import Foundation

/// Apple Haritalar'daki gibi: uygulama açıldığında, bu saatlerde sık gidilen yeri tahmin eder.
///
/// Her varış (yönlendirmeyle hedefe ulaşma ya da aracın park edilmesi) saatiyle kaydedilir.
/// Şu anki saatin ±1 saat çevresinde (hafta içi/hafta sonu ayrı) aynı yere (200 m içinde)
/// en az 3 kez gidilmişse o yer tahmin edilir.
@MainActor
final class DestinationPredictor {
    static let shared = DestinationPredictor()

    struct Arrival: Codable {
        var place: Place
        var date: Date
    }

    static let unnamed = "Sık gittiğin yer"

    private(set) var arrivals: [Arrival] = []
    private let key = "arrivals"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key) {
            arrivals = (try? JSONDecoder().decode([Arrival].self, from: data)) ?? []
        }
    }

    func record(_ place: Place, at date: Date = Date()) {
        // Aynı yer için art arda gelen kayıtları (ör. varış + hemen ardından park) tek say.
        if let last = arrivals.last,
           date.timeIntervalSince(last.date) < 30 * 60,
           last.place.location.distance(from: place.location) < 200 {
            if last.place.name == Self.unnamed { arrivals[arrivals.count - 1].place.name = place.name }
            save()
            return
        }
        arrivals.append(Arrival(place: place, date: date))
        arrivals = Array(arrivals.suffix(300))
        save()
    }

    /// Bu saatte sık gidilen yer; zaten oradaysan (500 m) nil.
    func predict(from location: CLLocation, now: Date = Date()) -> Place? {
        let calendar = Calendar.current
        let nowMinute = Self.minuteOfDay(now, calendar)
        let nowWeekend = calendar.isDateInWeekend(now)

        let candidates = arrivals.filter { arrival in
            let diff = abs(Self.minuteOfDay(arrival.date, calendar) - nowMinute)
            return min(diff, 1440 - diff) <= 60 && calendar.isDateInWeekend(arrival.date) == nowWeekend
        }

        var best: (place: Place, count: Int)?
        for candidate in candidates {
            let cluster = candidates.filter { $0.place.location.distance(from: candidate.place.location) < 200 }
            guard cluster.count >= 3, cluster.count > (best?.count ?? 0) else { continue }
            // İsmi bilinen en son kaydı tercih et.
            let named = cluster.last { $0.place.name != Self.unnamed } ?? cluster.last!
            best = (named.place, cluster.count)
        }
        guard let place = best?.place, place.location.distance(from: location) > 500 else { return nil }
        return place
    }

    private static func minuteOfDay(_ date: Date, _ calendar: Calendar) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(arrivals) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
