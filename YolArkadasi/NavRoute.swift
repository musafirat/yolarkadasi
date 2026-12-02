import CoreLocation
import MapKit

/// Uygulamanın kendi rota modeli. `MKRoute`'tan oluşturulur, diske kaydedilebilir;
/// böylece kayıtlı rotalar internet olmadan da sesli yönlendirmeyle sürülebilir.
final class NavRoute: Codable {
    struct Step: Codable {
        var instructions: String
        var distance: CLLocationDistance
        var startLatitude: Double
        var startLongitude: Double

        var startLocation: CLLocation {
            CLLocation(latitude: startLatitude, longitude: startLongitude)
        }
    }

    let name: String
    let distance: CLLocationDistance
    let expectedTravelTime: TimeInterval
    let isWalking: Bool
    let steps: [Step]
    private let latitudes: [Double]
    private let longitudes: [Double]

    /// Çizim ve rotadan sapma kontrolü için; diske yazılmaz.
    private(set) lazy var polyline: MKPolyline = {
        var coordinates = zip(latitudes, longitudes).map { CLLocationCoordinate2D(latitude: $0, longitude: $1) }
        return MKPolyline(coordinates: &coordinates, count: coordinates.count)
    }()

    init(_ route: MKRoute) {
        name = route.name
        distance = route.distance
        expectedTravelTime = route.expectedTravelTime
        isWalking = route.transportType == .walking
        steps = route.steps.map { step in
            let start = step.polyline.points()[0].coordinate
            return Step(instructions: step.instructions,
                        distance: step.distance,
                        startLatitude: start.latitude,
                        startLongitude: start.longitude)
        }
        let points = UnsafeBufferPointer(start: route.polyline.points(), count: route.polyline.pointCount)
        latitudes = points.map { $0.coordinate.latitude }
        longitudes = points.map { $0.coordinate.longitude }
    }

    private enum CodingKeys: String, CodingKey {
        case name, distance, expectedTravelTime, isWalking, steps, latitudes, longitudes
    }

    /// Rota çizgisinden örnek noktalar: aralarında yaklaşık `spacing` metre olacak şekilde.
    func samplePoints(every spacing: CLLocationDistance, limit: Int) -> [CLLocationCoordinate2D] {
        var result: [CLLocationCoordinate2D] = []
        var last: CLLocation?
        for (lat, lon) in zip(latitudes, longitudes) {
            let here = CLLocation(latitude: lat, longitude: lon)
            if last == nil || here.distance(from: last!) >= spacing {
                result.append(here.coordinate)
                last = here
            }
        }
        if result.count > limit {
            let stride = Double(result.count) / Double(limit)
            result = (0..<limit).map { result[Int(Double($0) * stride)] }
        }
        return result
    }
}

extension NavRoute: Equatable {
    static func == (lhs: NavRoute, rhs: NavRoute) -> Bool { lhs === rhs }
}
