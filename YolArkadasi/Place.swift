import CoreLocation
import MapKit

/// Kaydedilebilen bir yer: favoriler, son gidilenler, ara noktalar ve hedefler.
struct Place: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var latitude: Double
    var longitude: Double
    /// Sık kullanılanlarda gösterilen simge (SF Symbols adı). Seçilmemişse yıldız.
    var icon: String?

    var symbol: String { icon ?? "star.fill" }

    /// Sık kullanılanlar için seçilebilen simgeler.
    static let iconChoices = [
        "star.fill", "heart.fill", "house.fill", "building.2.fill", "graduationcap.fill",
        "cart.fill", "fork.knife", "cup.and.saucer.fill", "dumbbell.fill", "cross.case.fill",
        "figure.and.child.holdinghands", "tree.fill", "beach.umbrella.fill", "car.fill",
        "fuelpump.fill", "airplane", "building.columns.fill", "pawprint.fill"
    ]

    init(name: String, coordinate: CLLocationCoordinate2D) {
        self.name = name
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }

    init(_ item: MKMapItem) {
        self.init(name: item.name ?? "Seçilen yer", coordinate: item.placemark.coordinate)
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }

    var mapItem: MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return item
    }
}
