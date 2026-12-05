import SwiftUI

@main
struct YolArkadasiApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .task {
                    // Gece modu: dakikada bir güneşin konumuna bak (hesap ucuz, internet gerekmez).
                    // Konum henüz yoksa birkaç saniyede bir tekrar dene.
                    while !Task.isCancelled {
                        Appearance.apply()
                        try? await Task.sleep(for: .seconds(NavigationManager.shared.location == nil ? 3 : 60))
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Appearance.apply()
                BackupService.shared.syncSoon()
            }
        }
    }
}
