import CoreLocation
import CoreMotion
import UserNotifications

/// Aracın park edildiğini kendiliğinden anlar ve araca 200 m yaklaşınca haber verir.
///
/// Nasıl çalışır:
/// - "Önemli konum değişikliği" izlemesi uygulamayı arka planda da uyandırır (Her Zaman konum izni gerekir).
/// - Hareket sensörü araçta olduğunu söyleyince hassas konum takibi açılır.
/// - Araçtan sonra yürümeye başlanınca (ya da CarPlay bağlantısı kesilince) son konum park yeri sayılır,
///   "Aracını mı park ettin?" bildirimi gelir.
/// - Park yerinin 200 m çevresine girilince "Aracın burada" bildirimi gelir.
@MainActor
final class ParkingDetector: NSObject, CLLocationManagerDelegate {
    static let shared = ParkingDetector()

    static let parkedCategory = "PARKED"
    static let photoAction = "PHOTO"
    static let notParkedAction = "NOT_PARKED"

    private let locationManager = CLLocationManager()
    private let motionManager = CMMotionActivityManager()
    private let regionID = "parkedCar"
    private var isDriving = false
    private var lastLocation: CLLocation?

    private override init() {
        super.init()
        locationManager.delegate = self
        // Park yeri için 10 m yeterli; her 25 m'de bir güncelleme pili korur.
        locationManager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        locationManager.distanceFilter = 25
        locationManager.activityType = .automotiveNavigation
        locationManager.pausesLocationUpdatesAutomatically = false
    }

    /// Park algılama açık mı (ilk açılış rehberinden ya da ayarlardan).
    private var isEnabled = false

    /// Uygulama açılışında: bildirim düğmelerini tanımla; rehber bittiyse ve ayar açıksa algılamayı başlat.
    func start() {
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.parkedCategory,
                actions: [
                    UNNotificationAction(identifier: Self.photoAction, title: "Fotoğraf çek", options: [.foreground]),
                    UNNotificationAction(identifier: Self.notParkedAction, title: "Hayır", options: [.destructive])
                ],
                intentIdentifiers: []
            )
        ])
        let settings = SettingsStore.shared
        if settings.onboardingDone && settings.autoParking { enable() }
    }

    /// İzinleri ister ("Her zaman" konum, hareket, bildirim) ve algılamayı başlatır.
    func enable() {
        guard !isEnabled else { return }
        isEnabled = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        locationManager.requestAlwaysAuthorization()
        locationManager.startMonitoringSignificantLocationChanges()

        guard CMMotionActivityManager.isActivityAvailable() else { return }
        motionManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity else { return }
            MainActor.assumeIsolated { self?.handle(activity) }
        }
    }

    /// Ayarlardan kapatılınca: arka plan izlemesini durdur (pil).
    func disable() {
        guard isEnabled else { return }
        isEnabled = false
        isDriving = false
        locationManager.stopMonitoringSignificantLocationChanges()
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        motionManager.stopActivityUpdates()
    }

    // MARK: - Park algılama

    private func handle(_ activity: CMMotionActivity) {
        guard activity.confidence != .low else { return }
        if activity.automotive {
            guard !isDriving else { return }
            isDriving = true
            // Sürüş boyunca hassas konum: park yeri net olsun, uygulama arka planda canlı kalsın.
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.startUpdatingLocation()
        } else if activity.walking && isDriving {
            carDidStop()
        }
    }

    /// Sürüş bitti: son bilinen konumu park yeri olarak kaydet ve sor.
    func carDidStop() {
        let location = lastLocation ?? locationManager.location
        isDriving = false
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        guard let location else { return }
        park(at: location.coordinate)
        DestinationPredictor.shared.record(Place(name: DestinationPredictor.unnamed, coordinate: location.coordinate))
        notify(id: "parked",
               title: "Aracını mı park ettin?",
               body: "Yerini kaydettim. Kolonun ya da park yerinin fotoğrafını çekmek ister misin?",
               category: Self.parkedCategory)
    }

    /// Park yerini kaydeder ve 200 m uyarısı için izlemeye alır.
    func park(at coordinate: CLLocationCoordinate2D) {
        ParkingStore.shared.park(at: coordinate)
        watchParkedCar(at: coordinate)
    }

    func forgetCar() {
        ParkingStore.shared.clear()
        for region in locationManager.monitoredRegions where region.identifier == regionID {
            locationManager.stopMonitoring(for: region)
        }
    }

    // MARK: - 200 m uyarısı

    private func watchParkedCar(at coordinate: CLLocationCoordinate2D) {
        let region = CLCircularRegion(center: coordinate, radius: 200, identifier: regionID)
        region.notifyOnEntry = true
        region.notifyOnExit = false
        locationManager.startMonitoring(for: region)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        MainActor.assumeIsolated {
            guard region.identifier == regionID, ParkingStore.shared.parkedCar != nil else { return }
            notify(id: "nearCar", title: "Aracın burada", body: "Park ettiğin yere 200 metreden az kaldı.", category: nil)
        }
    }

    // MARK: - Konum

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        MainActor.assumeIsolated {
            if last.horizontalAccuracy >= 0 && last.horizontalAccuracy < 50 {
                lastLocation = last
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            // "Uygulamayı kullanırken" izni verildiyse bir kez "Her Zaman" için sor.
            if isEnabled && manager.authorizationStatus == .authorizedWhenInUse {
                manager.requestAlwaysAuthorization()
            }
        }
    }

    // MARK: - Bildirim

    private func notify(id: String, title: String, body: String, category: String?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let category { content.categoryIdentifier = category }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
