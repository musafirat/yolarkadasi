import CoreLocation
import Foundation

/// TomTom canlı trafik (ücretsiz geliştirici anahtarıyla, developer.tomtom.com).
/// Anahtar girilmemişse hiçbir istek yapılmaz.
enum TomTomService {
    @MainActor static var key: String? {
        let key = SettingsStore.shared.tomtomKey.trimmingCharacters(in: .whitespaces)
        return key.isEmpty ? nil : key
    }

    /// Araçla güncel trafikli yolculuk süresi (saniye). Anahtar yoksa ya da istek başarısızsa nil.
    @MainActor static func travelTime(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) async -> TimeInterval? {
        guard let key,
              let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "https://api.tomtom.com/routing/1/calculateRoute/"
                            + "\(from.latitude),\(from.longitude):\(to.latitude),\(to.longitude)/json"
                            + "?key=\(encodedKey)&traffic=true&travelMode=car&routeType=fastest"),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let routes = json["routes"] as? [[String: Any]],
              let summary = routes.first?["summary"] as? [String: Any],
              let seconds = summary["travelTimeInSeconds"] as? Double else { return nil }
        return seconds
    }

    /// TomTom'un süresi Apple'ınkine oranla makul aralıktaysa oran, değilse (ör. bambaşka bir yol) nil.
    static func factor(tomtom: TimeInterval, apple: TimeInterval) -> Double? {
        guard apple > 0 else { return nil }
        let factor = tomtom / apple
        return (0.5...4).contains(factor) ? factor : nil
    }
}
