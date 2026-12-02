import AppIntents
import Foundation

/// Siri, widget ve kısayollardan "eve/işe götür".
@MainActor
enum QuickNavigation {
    /// Rota bulunursa yönlendirmeyi başlatır.
    @discardableResult
    static func start(_ place: Place?) async -> Bool {
        guard let place else { return false }
        do {
            try await NavigationManager.shared.preview(to: place, by: .automobile)
            NavigationManager.shared.start()
            return true
        } catch {
            return false
        }
    }

    static func handle(_ url: URL) {
        guard url.scheme == "yolarkadasi" else { return }
        switch url.host {
        case "home": Task { await start(FavoritesStore.shared.home) }
        case "work": Task { await start(FavoritesStore.shared.work) }
        default: break
        }
    }

    static func dialog(started: Bool, name: String) -> IntentDialog {
        started ? "\(name) için rota başladı." : "\(name) adresi kayıtlı değil ya da rota hesaplanamadı."
    }
}

struct GoHomeIntent: AppIntent {
    static var title: LocalizedStringResource = "Eve götür"
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let started = await QuickNavigation.start(FavoritesStore.shared.home)
        return .result(dialog: QuickNavigation.dialog(started: started, name: "Ev"))
    }
}

struct GoWorkIntent: AppIntent {
    static var title: LocalizedStringResource = "İşe götür"
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let started = await QuickNavigation.start(FavoritesStore.shared.work)
        return .result(dialog: QuickNavigation.dialog(started: started, name: "İş"))
    }
}

struct YolArkadasiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GoHomeIntent(),
            phrases: ["\(.applicationName) eve götür", "\(.applicationName) ile eve git"],
            shortTitle: "Eve götür",
            systemImageName: "house.fill"
        )
        AppShortcut(
            intent: GoWorkIntent(),
            phrases: ["\(.applicationName) işe götür", "\(.applicationName) ile işe git"],
            shortTitle: "İşe götür",
            systemImageName: "briefcase.fill"
        )
    }
}
