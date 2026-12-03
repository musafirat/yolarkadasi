import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Arka planda konum değişikliğiyle uyandırıldığımızda da park algılama çalışsın.
        ParkingDetector.shared.start()
        // Canlı konum paylaşımı açıksa kaldığı yerden devam etsin.
        _ = LiveShare.shared
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // Uygulama açıkken çıkış saati gelirse doğrudan yönlendirmeye geç.
        if notification.request.content.categoryIdentifier == DepartureScheduler.category {
            Task { @MainActor in await DepartureScheduler.shared.fire() }
        }
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let category = response.notification.request.content.categoryIdentifier
        let action = response.actionIdentifier
        Task { @MainActor in
            if category == ParkingDetector.parkedCategory {
                if action == ParkingDetector.notParkedAction {
                    ParkingDetector.shared.forgetCar()
                } else if action == ParkingDetector.photoAction || action == UNNotificationDefaultActionIdentifier {
                    ParkingStore.shared.showCamera = true
                }
            } else if category == DepartureScheduler.category {
                await DepartureScheduler.shared.fire()
            }
            completionHandler()
        }
    }
}
