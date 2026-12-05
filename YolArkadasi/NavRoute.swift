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
        /// Ok simgesi için manevra türü. Eski kayıtlı rotalarda yok; o zaman metinden çıkarılır.
        var kind: ManeuverKind?
        var roundaboutExit: Int?

        var maneuver: Maneuver {
            if let kind { return Maneuver(kind: kind, exit: roundaboutExit) }
            return Maneuver.classify(instructions, angle: nil, isLast: false)
        }

        var startLocation: CLLocation {
            CLLocation(latitude: startLatitude, longitude: startLongitude)
        }
    }

    let name: String
    let distance: CLLocationDistance
    private(set) var expectedTravelTime: TimeInterval
    let isWalking: Bool
    let steps: [Step]
    private let latitudes: [Double]
    private let longitudes: [Double]

    /// Çizim ve rotadan sapma kontrolü için; diske yazılmaz.
    private(set) lazy var polyline: MKPolyline = {
        var coordinates = zip(latitudes, longitudes).map { CLLocationCoordinate2D(latitude: $0, longitude: $1) }
        return MKPolyline(coordinates: &coordinates, count: coordinates.count)
    }()

    var coordinates: [CLLocationCoordinate2D] {
        zip(latitudes, longitudes).map { CLLocationCoordinate2D(latitude: $0, longitude: $1) }
    }

    /// Süreyi güncel trafiğe göre (TomTom) ayarlar.
    func scaleTravelTime(by factor: Double) {
        expectedTravelTime *= factor
    }

    init(_ route: MKRoute) {
        name = route.name
        distance = route.distance
        expectedTravelTime = route.expectedTravelTime
        isWalking = route.transportType == .walking
        let points = UnsafeBufferPointer(start: route.polyline.points(), count: route.polyline.pointCount)
        let coordinates = points.map(\.coordinate)
        latitudes = coordinates.map(\.latitude)
        longitudes = coordinates.map(\.longitude)
        var searchFrom = 0
        steps = route.steps.enumerated().map { i, step in
            let start = step.polyline.points()[0].coordinate
            let index = Self.nearestIndex(to: start, in: coordinates, from: searchFrom)
            searchFrom = index
            let maneuver = Maneuver.classify(step.instructions,
                                             angle: Maneuver.turnAngle(coordinates, at: index),
                                             isLast: i == route.steps.count - 1)
            return Step(instructions: step.instructions,
                        distance: step.distance,
                        startLatitude: start.latitude,
                        startLongitude: start.longitude,
                        kind: maneuver.kind,
                        roundaboutExit: maneuver.exit)
        }
    }

    /// Her adımın başladığı noktanın rota çizgisindeki sırası.
    private(set) lazy var stepPointIndices: [Int] = {
        let coordinates = zip(latitudes, longitudes).map { CLLocationCoordinate2D(latitude: $0, longitude: $1) }
        var searchFrom = 0
        return steps.map { step in
            let index = Self.nearestIndex(to: step.startLocation.coordinate, in: coordinates, from: searchFrom)
            searchFrom = index
            return index
        }
    }()

    /// Konumun rota çizgisinde hangi parçanın (i → i+1) üstünde olduğu. `from` parçasından ileriye bakılır,
    /// `tolerance` metreden yakın ilk parça grubunun en yakını seçilir; böylece rota kendine yaklaşsa da geri atlamaz.
    func segment(near location: CLLocation, from: Int, tolerance: CLLocationDistance) -> Int? {
        guard latitudes.count > 1 else { return nil }
        let p = MKMapPoint(location.coordinate)
        var best: Int?, bestDistance = CLLocationDistance.infinity
        for i in max(0, from)..<(latitudes.count - 1) {
            let a = MKMapPoint(CLLocationCoordinate2D(latitude: latitudes[i], longitude: longitudes[i]))
            let b = MKMapPoint(CLLocationCoordinate2D(latitude: latitudes[i + 1], longitude: longitudes[i + 1]))
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared, 0), 1) : 0
            let d = p.distance(to: MKMapPoint(x: a.x + t * dx, y: a.y + t * dy))
            if d <= tolerance {
                if d < bestDistance { best = i; bestDistance = d }
            } else if best != nil {
                break
            }
        }
        return best
    }

    /// Adımın başladığı nokta rota çizgisinde hangi sırada (adımlar sırayla ilerlediği için `from`dan aranır).
    private static func nearestIndex(to target: CLLocationCoordinate2D, in coordinates: [CLLocationCoordinate2D], from: Int) -> Int {
        let here = CLLocation(latitude: target.latitude, longitude: target.longitude)
        var best = from, bestDistance = CLLocationDistance.infinity
        for i in from..<coordinates.count {
            let d = CLLocation(latitude: coordinates[i].latitude, longitude: coordinates[i].longitude).distance(from: here)
            if d < bestDistance { best = i; bestDistance = d }
            if d < 1 { break }
        }
        return best
    }

    private init(name: String, distance: CLLocationDistance, expectedTravelTime: TimeInterval, isWalking: Bool,
                 steps: [Step], latitudes: [Double], longitudes: [Double]) {
        self.name = name
        self.distance = distance
        self.expectedTravelTime = expectedTravelTime
        self.isWalking = isWalking
        self.steps = steps
        self.latitudes = latitudes
        self.longitudes = longitudes
    }

    /// Ara noktalardan geçen bacakları tek rotada birleştirir. Ara noktalardaki "varış" ve sonraki bacağın
    /// boş başlangıç adımı atlanır; mesafeleri önceki adıma eklenir ki kalan mesafe doğru kalsın.
    static func joining(_ legs: [NavRoute], name: String) -> NavRoute {
        var steps: [Step] = []
        for (index, leg) in legs.enumerated() {
            for (i, step) in leg.steps.enumerated() {
                let isLegStart = index > 0 && i == 0
                let isViaArrival = index < legs.count - 1 && i == leg.steps.count - 1
                if (isLegStart || isViaArrival) && !steps.isEmpty {
                    steps[steps.count - 1].distance += step.distance
                } else {
                    steps.append(step)
                }
            }
        }
        return NavRoute(name: name,
                        distance: legs.reduce(0) { $0 + $1.distance },
                        expectedTravelTime: legs.reduce(0) { $0 + $1.expectedTravelTime },
                        isWalking: legs.first?.isWalking ?? false,
                        steps: steps,
                        latitudes: legs.flatMap(\.latitudes),
                        longitudes: legs.flatMap(\.longitudes))
    }

    /// Rota çizgisinin noktaları.
    var coordinates: [CLLocationCoordinate2D] {
        zip(latitudes, longitudes).map { CLLocationCoordinate2D(latitude: $0, longitude: $1) }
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
