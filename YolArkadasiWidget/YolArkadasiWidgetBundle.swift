import SwiftUI
import WidgetKit

@main
struct YolArkadasiWidgetBundle: WidgetBundle {
    var body: some Widget {
        QuickDestinationsWidget()
        TripLiveActivity()
    }
}

/// Logodaki koyu mavi.
let brandBlue = Color(red: 0x1F / 255, green: 0x6E / 255, blue: 0x95 / 255)
