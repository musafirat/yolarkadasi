import CoreLocation
import Foundation
import UIKit

/// Güneşin ufkun altında olup olmadığını konuma göre hesaplar (internet gerekmez, ±birkaç dakika hassas).
enum NightMode {
    static func isDark(at coordinate: CLLocationCoordinate2D, date: Date = Date()) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let dayOfYear = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 1)
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let utcMinutes = Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0))

        let b = 2 * Double.pi / 365 * (dayOfYear - 81)
        let declination = 23.44 * sin(b) * .pi / 180
        let equationOfTime = 9.87 * sin(2 * b) - 7.53 * cos(b) - 1.5 * sin(b)
        let solarMinutes = utcMinutes + 4 * coordinate.longitude + equationOfTime
        let hourAngle = (solarMinutes / 4 - 180) * .pi / 180
        let latitude = coordinate.latitude * .pi / 180

        let elevation = asin(sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hourAngle))
        return elevation * 180 / .pi < -0.833
    }
}

enum NightModeSetting: String, CaseIterable, Identifiable {
    case auto, dark, light, system
    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "Otomatik (gün batımı)"
        case .dark: "Hep koyu"
        case .light: "Hep açık"
        case .system: "Telefonun ayarı"
        }
    }
}

/// Seçilen temayı tüm pencerelere uygular. `overrideUserInterfaceStyle` sayfalar (sheet) dahil
/// her yerde tutarlı çalışır; SwiftUI'nin `preferredColorScheme(nil)` dönüşündeki takılmalar olmaz.
@MainActor
enum Appearance {
    static func apply() {
        let style: UIUserInterfaceStyle
        switch SettingsStore.shared.nightMode {
        case .dark: style = .dark
        case .light: style = .light
        case .system: style = .unspecified
        case .auto:
            if let coordinate = NavigationManager.shared.location?.coordinate {
                style = NightMode.isDark(at: coordinate) ? .dark : .light
            } else {
                style = .unspecified
            }
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}
