import ActivityKit
import Foundation

/// Kilit ekranı ve Dynamic Island'daki canlı yolculuk bilgisi. Uygulama ve widget ortak kullanır.
struct TripActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var instruction: String
        var distanceToManeuver: Double
        var eta: Date
        var remainingDistance: Double
    }

    var destination: String
}

/// Widget tarafı uygulamanın yardımcılarını göremediği için ortak mesafe biçimi.
func shortDistance(_ meters: Double) -> String {
    Measurement(value: meters, unit: UnitLength.meters)
        .formatted(.measurement(width: .abbreviated, usage: .road))
}
