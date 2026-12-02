import CoreLocation
import Observation
import UIKit

struct ParkedCar: Codable {
    var latitude: Double
    var longitude: Double
    var date: Date

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// Park edilen aracın yerini ve kolon/park yeri fotoğrafını cihazda saklar.
@MainActor
@Observable
final class ParkingStore {
    static let shared = ParkingStore()

    private(set) var parkedCar: ParkedCar?
    private(set) var photo: UIImage?
    /// Bildirimden "Fotoğraf çek" seçilince kamera açılsın diye.
    var showCamera = false

    private let carKey = "parkedCar"
    private var photoURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("park.jpg")
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: carKey) {
            parkedCar = try? JSONDecoder().decode(ParkedCar.self, from: data)
        }
        photo = UIImage(contentsOfFile: photoURL.path)
    }

    func park(at coordinate: CLLocationCoordinate2D) {
        clear()
        let car = ParkedCar(latitude: coordinate.latitude, longitude: coordinate.longitude, date: Date())
        parkedCar = car
        UserDefaults.standard.set(try? JSONEncoder().encode(car), forKey: carKey)
    }

    func savePhoto(_ image: UIImage) {
        photo = image
        try? image.jpegData(compressionQuality: 0.7)?.write(to: photoURL)
    }

    func clear() {
        parkedCar = nil
        photo = nil
        UserDefaults.standard.removeObject(forKey: carKey)
        try? FileManager.default.removeItem(at: photoURL)
    }
}
