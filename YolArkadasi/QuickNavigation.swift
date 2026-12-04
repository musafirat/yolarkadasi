import AppIntents
import Foundation
import Observation

/// Siri ya da bağlantıdan açılınca hangi ekranın gösterileceği.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    var showOuting = false
    /// Park edilen aracın sayfası (menüden ya da ana ekrandan).
    var showParkedCar = false
    /// Widget ya da bağlantıdan gelen ama yapılamayan istek için kullanıcıya gösterilecek not.
    var notice: String?
}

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
        case "home": Task { await startOrExplain(FavoritesStore.shared.home, name: "Ev") }
        case "work": Task { await startOrExplain(FavoritesStore.shared.work, name: "İş") }
        case "gezi": AppRouter.shared.showOuting = true
        case "rota": RouteShare.open(url)
        default: break
        }
    }

    /// Widget'tan gelince: adres yoksa ya da rota bulunamazsa sessiz kalma, nedenini söyle.
    private static func startOrExplain(_ place: Place?, name: String) async {
        guard place != nil else {
            AppRouter.shared.notice = "\(name) adresi henüz kayıtlı değil. Ana ekrandaki \"\(name) ekle\" düğmesiyle ekleyebilirsin."
            return
        }
        if !(await start(place)) {
            AppRouter.shared.notice = "Rota hesaplanamadı. Konum izni ve internet bağlantısı açık mı?"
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

struct TourModeIntent: AppIntent {
    static var title: LocalizedStringResource = "Gezi modu"
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppRouter.shared.showOuting = true
        return .result(dialog: "Gezi modu açıldı, sana birkaç yer önereyim.")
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
        AppShortcut(
            intent: TourModeIntent(),
            phrases: ["\(.applicationName) bugün beni gezdir", "\(.applicationName) beni gezdir", "\(.applicationName) gezi modu"],
            shortTitle: "Gezi modu",
            systemImageName: "sparkles"
        )
    }
}
