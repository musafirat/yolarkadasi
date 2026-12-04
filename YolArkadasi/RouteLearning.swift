import CoreLocation

/// Sürülen yolları karşılaştırma hesapları (test edilebilsin diye depodan ayrı).
enum RouteLearning {
    /// İki yolculuk "aynı yol" sayılırken noktaların yola en fazla bu kadar uzak olabileceği (metre).
    static let tolerance: CLLocationDistance = 100

    /// Kısa mesafeler için yeterince doğru, hızlı düz-yüzey yaklaşımı (metre).
    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        let x = (b.longitude - a.longitude) * cos((a.latitude + b.latitude) / 2 * .pi / 180) * 111_320
        let y = (b.latitude - a.latitude) * 111_320
        return (x * x + y * y).squareRoot()
    }

    /// Noktanın çizgiye en kısa uzaklığı (metre).
    static func distance(from p: CLLocationCoordinate2D, to line: [CLLocationCoordinate2D]) -> CLLocationDistance {
        guard line.count > 1 else { return line.first.map { distance(p, $0) } ?? .greatestFiniteMagnitude }
        let k = cos(p.latitude * .pi / 180) * 111_320
        var best = CLLocationDistance.greatestFiniteMagnitude
        for i in 0..<(line.count - 1) {
            let ax = (line[i].longitude - p.longitude) * k, ay = (line[i].latitude - p.latitude) * 111_320
            let bx = (line[i + 1].longitude - p.longitude) * k, by = (line[i + 1].latitude - p.latitude) * 111_320
            let dx = bx - ax, dy = by - ay
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared > 0 ? min(max(-(ax * dx + ay * dy) / lengthSquared, 0), 1) : 0
            let px = ax + t * dx, py = ay + t * dy
            best = min(best, (px * px + py * py).squareRoot())
        }
        return best
    }

    /// `a`'nın noktalarının ne kadarı `b` çizgisine yakın (0…1).
    static func overlap(_ a: [CLLocationCoordinate2D], with b: [CLLocationCoordinate2D],
                        tolerance: CLLocationDistance = tolerance) -> Double {
        guard !a.isEmpty else { return 0 }
        let near = a.filter { distance(from: $0, to: b) <= tolerance }.count
        return Double(near) / Double(a.count)
    }

    /// İki yol neredeyse tamamen üst üste mi (iki yönden de bakılır, biri ötekinin bir parçası olmasın).
    static func isSame(_ a: [CLLocationCoordinate2D], _ b: [CLLocationCoordinate2D], minimum: Double = 0.85) -> Bool {
        overlap(a, with: b) >= minimum && overlap(b, with: a) >= minimum
    }

    /// Aynı yoldan en az `minCount` kez gidilmişse o gruptaki en yeni yolculuğun sırası.
    /// `tracks` yeniden eskiye sıralı olmalı.
    static func habitual(_ tracks: [[CLLocationCoordinate2D]], minCount: Int = 2) -> Int? {
        var best: (index: Int, count: Int)?
        for i in tracks.indices {
            let count = 1 + tracks.indices.filter { $0 != i && isSame(tracks[i], tracks[$0]) }.count
            // Eşitlikte daha yeni olan (küçük sıra) kalır.
            if count >= minCount, count > (best?.count ?? 0) { best = (i, count) }
        }
        return best?.index
    }

    /// `track`'in `route`'tan ayrıldığı her bölümde rotadan en uzak noktanın sırası (yol boyunca sıralı).
    /// Bu noktalardan geçmeye zorlanan rota, sürülen yolu izler. Tek noktalık sapmalar GPS hatası sayılır.
    static func detours(of track: [CLLocationCoordinate2D], from route: [CLLocationCoordinate2D],
                        threshold: CLLocationDistance = 150, limit: Int = 4) -> [Int] {
        var stretches: [(peak: Int, length: Int)] = []
        var peak: (index: Int, distance: CLLocationDistance)?
        var length = 0
        func close() {
            if let peak, length >= 2 { stretches.append((peak.index, length)) }
            peak = nil
            length = 0
        }
        for (i, point) in track.enumerated() {
            let d = distance(from: point, to: route)
            if d > threshold {
                length += 1
                if d > (peak?.distance ?? 0) { peak = (i, d) }
            } else {
                close()
            }
        }
        close()
        return stretches.sorted { $0.length > $1.length }.prefix(limit).map { $0.peak }.sorted()
    }

    /// Çizgiden örnek noktalar: aralarında en az `spacing` metre, en fazla `limit` tane.
    static func sample(_ points: [CLLocationCoordinate2D], spacing: CLLocationDistance,
                       limit: Int) -> [CLLocationCoordinate2D] {
        var result: [CLLocationCoordinate2D] = []
        for point in points where result.last.map({ distance($0, point) >= spacing }) ?? true {
            result.append(point)
        }
        if let last = points.last, let kept = result.last, distance(kept, last) > 0 {
            result.append(last)
        }
        guard result.count > limit else { return result }
        let stride = Double(result.count - 1) / Double(limit - 1)
        return (0..<limit).map { result[Int((Double($0) * stride).rounded())] }
    }
}
