import MapKit

/// Rota boyunca ya da bir noktanın çevresinde benzinlik, şarj istasyonu ve otopark arar.
enum POISearch {
    /// Rota üzerinde her ~5 km'de bir çevreye bakar.
    static func alongRoute(_ route: NavRoute, category: MKPointOfInterestCategory) async -> [MKMapItem] {
        var found: [MKMapItem] = []
        for point in route.samplePoints(every: 5000, limit: 15) {
            found += await search(near: point, radius: 1500, category: category)
        }
        return unique(found)
    }

    static func near(_ coordinate: CLLocationCoordinate2D, radius: CLLocationDistance,
                     category: MKPointOfInterestCategory) async -> [MKMapItem] {
        unique(await search(near: coordinate, radius: radius, category: category))
    }

    private static func search(near coordinate: CLLocationCoordinate2D, radius: CLLocationDistance,
                               category: MKPointOfInterestCategory) async -> [MKMapItem] {
        let request = MKLocalPointsOfInterestRequest(center: coordinate, radius: radius)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [category])
        return (try? await MKLocalSearch(request: request).start().mapItems) ?? []
    }

    /// Aynı yer birden çok aramada çıkabilir; 50 m'den yakın olanları tekilleştir.
    private static func unique(_ items: [MKMapItem]) -> [MKMapItem] {
        var result: [MKMapItem] = []
        for item in items {
            let location = item.placemark.location ?? CLLocation(latitude: 0, longitude: 0)
            let isDuplicate = result.contains {
                ($0.placemark.location?.distance(from: location) ?? .greatestFiniteMagnitude) < 50
            }
            if !isDuplicate { result.append(item) }
        }
        return result
    }
}
