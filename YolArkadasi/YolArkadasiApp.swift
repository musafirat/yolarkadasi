import SwiftUI

@main
struct YolArkadasiApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var isDark = false

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(SettingsStore.shared.autoNightMode && isDark ? .dark : nil)
                .task {
                    // Gece modu: 5 dakikada bir güneşin konumuna bak (pil için seyrek).
                    while !Task.isCancelled {
                        if let coordinate = NavigationManager.shared.location?.coordinate {
                            isDark = NightMode.isDark(at: coordinate)
                        }
                        try? await Task.sleep(for: .seconds(NavigationManager.shared.location == nil ? 10 : 300))
                    }
                }
        }
    }
}
