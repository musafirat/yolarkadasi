import CoreLocation
import SwiftUI

/// Sıradaki manevranın türü: ok simgesi buna göre çizilir.
enum ManeuverKind: String, Codable {
    case straight, slightLeft, slightRight, left, right, sharpLeft, sharpRight, uTurn
    /// Çatalda sola / sağa kal.
    case keepLeft, keepRight
    /// Yoldan (otoyol bağlantısı vb.) sola / sağa çıkış.
    case exitLeft, exitRight
    case roundabout, arrive
}

struct Maneuver: Equatable {
    var kind: ManeuverKind
    /// Döner kavşakta kaçıncı çıkış (biliniyorsa).
    var exit: Int?

    /// MapKit adımları tür bilgisi vermez: talimat metni (Türkçe ya da İngilizce) ve
    /// yolun o noktadaki kırılma açısından (derece, sağa pozitif) çıkarılır.
    static func classify(_ instruction: String, angle: Double?, isLast: Bool) -> Maneuver {
        if isLast { return Maneuver(kind: .arrive) }
        let text = instruction.lowercased(with: Locale(identifier: "tr_TR"))
        let words = text.components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
            .filter { !$0.isEmpty }
        let has = { (list: [String]) in list.contains { text.contains($0) } }

        if has(["döner kavşak", "dönel kavşak", "göbek", "roundabout", "rotary"]) {
            return Maneuver(kind: .roundabout, exit: exitNumber(text, words: words))
        }

        let textSide = words.lazy.compactMap { word -> Bool? in
            if leftWords.contains(word) { return false }
            if rightWords.contains(word) { return true }
            return nil
        }.first
        let angleSide = angle.map { $0 > 0 }
        let right = textSide ?? angleSide ?? true
        let magnitude = abs(angle ?? 0)

        if has(["u dönüş", "u-dönüş", "u-turn", "u turn", "geri dön"]) || magnitude >= 160 {
            return Maneuver(kind: .uTurn)
        }
        if has(["çıkış", "rampa", "bağlantı yolu", "exit", "ramp"]) {
            return Maneuver(kind: right ? .exitRight : .exitLeft)
        }
        let turnVerb = words.contains { $0.hasPrefix("dön") || $0 == "turn" }
        if has(["tutun", "kalın", "keep", "bear", "çatal", "fork"])
            || (textSide != nil && !turnVerb && magnitude < 45) {
            return Maneuver(kind: right ? .keepRight : .keepLeft)
        }
        if turnVerb && textSide != nil {
            if has(["hafif", "slight"]) || (angle != nil && magnitude < 30) {
                return Maneuver(kind: right ? .slightRight : .slightLeft)
            }
            if has(["keskin", "sharp"]) || magnitude >= 120 {
                return Maneuver(kind: right ? .sharpRight : .sharpLeft)
            }
            return Maneuver(kind: right ? .right : .left)
        }
        switch magnitude {
        case ..<20: return Maneuver(kind: .straight)
        case ..<50: return Maneuver(kind: right ? .slightRight : .slightLeft)
        case ..<120: return Maneuver(kind: right ? .right : .left)
        default: return Maneuver(kind: right ? .sharpRight : .sharpLeft)
        }
    }

    private static let leftWords: Set = ["sol", "sola", "soldan", "solda", "soldaki", "solu", "solundan", "left"]
    private static let rightWords: Set = ["sağ", "sağa", "sağdan", "sağda", "sağdaki", "sağı", "sağından", "right"]
    private static let ordinals = [
        "birinci": 1, "ikinci": 2, "üçüncü": 3, "dördüncü": 4, "beşinci": 5, "altıncı": 6,
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6,
    ]

    private static func exitNumber(_ text: String, words: [String]) -> Int? {
        if let match = text.firstMatch(of: #/(\d+)\s*(\.|st|nd|rd|th)/#), let n = Int(match.1), n > 0, n < 10 {
            return n
        }
        return words.lazy.compactMap { ordinals[$0] }.first
    }

    /// `index` noktasında yolun kırılma açısı: ~25 m öncesinden gelen ve ~25 m sonrasına giden
    /// yönler arasındaki fark (derece, -180...180, sağa dönüş pozitif). Yeterli nokta yoksa nil.
    static func turnAngle(_ points: [CLLocationCoordinate2D], at index: Int, reach: CLLocationDistance = 25) -> Double? {
        guard points.indices.contains(index) else { return nil }
        let here = CLLocation(latitude: points[index].latitude, longitude: points[index].longitude)
        func walk(_ step: Int) -> CLLocationCoordinate2D? {
            var i = index + step
            while points.indices.contains(i) {
                let p = CLLocation(latitude: points[i].latitude, longitude: points[i].longitude)
                if p.distance(from: here) >= reach || !points.indices.contains(i + step) {
                    return p.distance(from: here) > 3 ? points[i] : nil
                }
                i += step
            }
            return nil
        }
        guard let before = walk(-1), let after = walk(1) else { return nil }
        var delta = bearing(points[index], after) - bearing(before, points[index])
        while delta > 180 { delta -= 360 }
        while delta <= -180 { delta += 360 }
        return delta
    }

    static func bearing(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return atan2(y, x) * 180 / .pi
    }
}

/// Yön okunun ekrandaki yeri (Menü > Yönlendirme ekranı).
enum ManeuverArrowPosition: String, CaseIterable, Identifiable {
    case left, center, right, banner
    var id: Self { self }

    var title: String {
        switch self {
        case .left: "Sol üst"
        case .center: "Orta üst"
        case .right: "Sağ üst"
        case .banner: "Yalnızca başlıkta (küçük)"
        }
    }

    var alignment: Alignment {
        switch self {
        case .left, .banner: .topLeading
        case .center: .top
        case .right: .topTrailing
        }
    }
}

/// Manevra oku: dönüşler, çatal (doğru kol vurgulu), yoldan çıkış, döner kavşak (çıkış numarasıyla).
struct ManeuverGlyph: View {
    let maneuver: Maneuver

    var body: some View {
        Canvas { context, size in
            let u = min(size.width, size.height) / 100
            let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: x * u, y: y * u) }
            let bold = StrokeStyle(lineWidth: 11 * u, lineCap: .round, lineJoin: .round)
            let faint = StrokeStyle(lineWidth: 7 * u, lineCap: .round, lineJoin: .round)
            let ink = GraphicsContext.Shading.color(.white)
            let dim = GraphicsContext.Shading.color(.white.opacity(0.35))

            /// Ucunda üçgen olan çizgi: `from` → (`control` üzerinden) `to`.
            func arrow(_ points: [CGPoint], control: CGPoint? = nil) {
                guard let to = points.last, points.count >= 2 else { return }
                let from = control ?? points[points.count - 2]
                let dx = to.x - from.x, dy = to.y - from.y
                let len = max(hypot(dx, dy), 0.001)
                let d = CGPoint(x: dx / len, y: dy / len)
                let base = CGPoint(x: to.x - d.x * 20 * u, y: to.y - d.y * 20 * u)
                var line = Path()
                line.move(to: points[0])
                for point in points.dropFirst().dropLast() { line.addLine(to: point) }
                let stop = CGPoint(x: to.x - d.x * 12 * u, y: to.y - d.y * 12 * u)
                if let control { line.addQuadCurve(to: stop, control: control) } else { line.addLine(to: stop) }
                context.stroke(line, with: ink, style: bold)
                var head = Path()
                head.move(to: to)
                head.addLine(to: CGPoint(x: base.x - d.y * 15 * u, y: base.y + d.x * 15 * u))
                head.addLine(to: CGPoint(x: base.x + d.y * 15 * u, y: base.y - d.x * 15 * u))
                head.closeSubpath()
                context.fill(head, with: ink)
            }

            func turn(_ degrees: Double) {
                // Dirsek, dönüş yönünün tersine kaydırılır; keskin dönüşte yukarı alınır ki ok sığsın.
                let r = degrees * Double.pi / 180
                let sinR: Double = sin(r), cosR: Double = cos(r)
                let liftAmount: Double = max(0, abs(degrees) - 90) * 0.35
                let dx = CGFloat(sinR), dy = CGFloat(cosR), lift = CGFloat(liftAmount)
                let knee = p(50 - dx * 14, 52 - lift)
                arrow([CGPoint(x: knee.x, y: 94 * u), knee,
                       CGPoint(x: knee.x + dx * 38 * u, y: knee.y - dy * 38 * u)])
            }

            switch maneuver.kind {
            case .straight: arrow([p(50, 94), p(50, 8)])
            case .slightLeft: turn(-45)
            case .slightRight: turn(45)
            case .left: turn(-90)
            case .right: turn(90)
            case .sharpLeft: turn(-135)
            case .sharpRight: turn(135)
            case .uTurn:
                var line = Path()
                line.move(to: p(66, 94))
                line.addLine(to: p(66, 42))
                line.addCurve(to: p(34, 42), control1: p(66, 14), control2: p(34, 14))
                line.addLine(to: p(34, 58))
                context.stroke(line, with: ink, style: bold)
                arrow([p(34, 50), p(34, 76)])
            case .keepLeft, .keepRight:
                let s: CGFloat = maneuver.kind == .keepRight ? 1 : -1
                var other = Path()
                other.move(to: p(50, 60))
                other.addQuadCurve(to: p(50 - s * 28, 10), control: p(50 - s * 4, 36))
                context.stroke(other, with: dim, style: faint)
                arrow([p(50, 94), p(50, 60), p(50 + s * 28, 8)], control: p(50 + s * 4, 36))
            case .exitLeft, .exitRight:
                let s: CGFloat = maneuver.kind == .exitRight ? 1 : -1
                var road = Path()
                road.move(to: p(50 - s * 6, 94))
                road.addLine(to: p(50 - s * 6, 6))
                context.stroke(road, with: dim, style: faint)
                arrow([p(50 - s * 6, 94), p(50 - s * 6, 66), p(50 + s * 34, 18)], control: p(50 - s * 4, 36))
            case .roundabout:
                let ring = Path(ellipseIn: CGRect(x: 26 * u, y: 10 * u, width: 48 * u, height: 48 * u))
                context.stroke(ring, with: dim, style: faint)
                var stem = Path()
                stem.move(to: p(50, 96))
                stem.addLine(to: p(50, 64))
                context.stroke(stem, with: ink, style: bold)
                if let exit = maneuver.exit {
                    context.draw(Text("\(exit)").font(.system(size: 38 * u, weight: .heavy)).foregroundStyle(.white),
                                 at: p(50, 34))
                } else {
                    arrow([p(62, 56), p(70, 34)], control: p(72, 50))
                }
            case .arrive:
                var pin = Path(ellipseIn: CGRect(x: 26 * u, y: 12 * u, width: 48 * u, height: 48 * u))
                pin.move(to: p(30, 46))
                pin.addLine(to: p(50, 94))
                pin.addLine(to: p(70, 46))
                pin.closeSubpath()
                context.fill(pin, with: ink)
                context.fill(Path(ellipseIn: CGRect(x: 40 * u, y: 26 * u, width: 20 * u, height: 20 * u)),
                             with: .color(Color.accentColor))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Yönlendirmede haritanın üst köşesinde (ya da ortasında) duran büyük yön oku ve mesafe.
struct ManeuverCard: View {
    let step: NavRoute.Step
    let distance: CLLocationDistance

    var body: some View {
        VStack(spacing: 4) {
            ManeuverGlyph(maneuver: step.maneuver)
                .frame(width: 72, height: 72)
            Text(formattedDistance(distance))
                .font(.title3.bold())
                .monospacedDigit()
        }
        .padding(10)
        .frame(minWidth: 100)
        .foregroundStyle(.white)
        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18))
        .shadow(radius: 6, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(formattedDistance(distance)) sonra \(step.instructions)")
    }
}
