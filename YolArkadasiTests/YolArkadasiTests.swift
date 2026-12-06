import CoreLocation
import Foundation
import Testing
@testable import YolArkadasi

@MainActor
struct FuelTests {
    @Test func estimateFor100Km() throws {
        let estimate = try #require(VehicleStore.estimate(distance: 100_000, consumption: 6, fuel: .gasoline, price: 45))
        #expect(abs(estimate.amount - 6) < 0.001)
        #expect(abs(try #require(estimate.cost) - 270) < 0.001)
        #expect(estimate.unit == "L")
    }

    @Test func noCostWithoutPrice() throws {
        let estimate = try #require(VehicleStore.estimate(distance: 50_000, consumption: 6, fuel: .gasoline, price: nil))
        #expect(estimate.cost == nil)
        #expect(estimate.text == "≈ 3,0 L" || estimate.text == "≈ 3.0 L")
    }

    @Test func noEstimateWithoutConsumption() {
        #expect(VehicleStore.estimate(distance: 10_000, consumption: 0, fuel: .diesel, price: 46) == nil)
    }

    @Test func measuredConsumptionBetweenFullTanks() throws {
        let car = UUID()
        let log = [
            FuelEntry(vehicleID: car, amount: 40, cost: 1800, odometer: 10_000, fullTank: true),
            FuelEntry(vehicleID: car, amount: 10, cost: 450, odometer: 10_300, fullTank: false),
            FuelEntry(vehicleID: car, amount: 20, cost: 900, odometer: 10_600, fullTank: true)
        ]
        // 10 + 20 litre / 600 km = 5 L/100 km
        let measured = try #require(VehicleStore.measuredConsumption(log))
        #expect(abs(measured - 5) < 0.001)
    }

    @Test func needsTwoFullTanks() {
        let car = UUID()
        let log = [
            FuelEntry(vehicleID: car, amount: 40, cost: 1800, odometer: 10_000, fullTank: true),
            FuelEntry(vehicleID: car, amount: 10, cost: 450, odometer: 10_300, fullTank: false)
        ]
        #expect(VehicleStore.measuredConsumption(log) == nil)
    }
}

struct FuelPriceParsingTests {
    @Test func parsesProductsFromNestedResponse() {
        let json: [Any] = [
            ["districtName": "KADIKOY", "prices": [
                ["productName": "Kurşunsuz Benzin 95", "amount": 44.10],
                ["productName": "Motorin UltraForce", "amount": 46.20],
                ["productName": "Motorin", "amount": 45.50],
                ["productName": "Otogaz", "amount": 23.90]
            ]],
            ["districtName": "BESIKTAS", "prices": [
                ["productName": "Kurşunsuz Benzin 95", "amount": 44.20],
                ["productName": "Motorin", "amount": 45.60],
                ["productName": "Kalorifer Yakıtı", "amount": 30.00]
            ]]
        ]
        let prices = FuelPriceService.parse(json)
        #expect(prices[.gasoline] == 44.20 || prices[.gasoline] == 44.10)
        #expect(prices[.diesel] == 45.60 || prices[.diesel] == 45.50)
        #expect(prices[.lpg] == 23.90)
        #expect(prices[.electric] == nil)
    }

    @Test func plateCodes() {
        #expect(FuelPriceService.plateCode(for: "İstanbul") == 34)
        #expect(FuelPriceService.plateCode(for: "Istanbul") == 34)
        #expect(FuelPriceService.plateCode(for: "Ankara") == 6)
        #expect(FuelPriceService.plateCode(for: "Iğdır") == 76)
        #expect(FuelPriceService.plateCode(for: "Düzce") == 81)
    }
}

@MainActor
struct SpeedLimitTests {
    @Test(arguments: [
        ("TR:urban", 50), ("TR:rural", 90), ("TR:trunk", 110), ("TR:motorway", 120), ("70", 70), ("50 mph", 50)
    ])
    func parsesLimit(value: String, expected: Int) {
        #expect(SpeedMonitor.parseLimit(value) == expected)
    }

    @Test func unknownLimit() {
        #expect(SpeedMonitor.parseLimit(nil) == nil)
        #expect(SpeedMonitor.parseLimit("none") == nil)
    }

    // Kuzey-güney giden bir yol ve onu dik kesen doğu-batı yolu.
    private let northSouth = SpeedMonitor.Road(
        tags: ["highway": "primary", "maxspeed:forward": "70", "maxspeed:backward": "50"],
        points: [.init(latitude: 41.000, longitude: 29.000), .init(latitude: 41.010, longitude: 29.000)])
    private let eastWest = SpeedMonitor.Road(
        tags: ["highway": "residential"],
        points: [.init(latitude: 41.005, longitude: 28.995), .init(latitude: 41.005, longitude: 29.005)])

    @Test func picksRoadMatchingHeadingAtCrossing() {
        let crossing = CLLocationCoordinate2D(latitude: 41.005, longitude: 29.0001)
        let north = SpeedMonitor.limit(on: [eastWest, northSouth], at: crossing, course: 0, urban: false)
        #expect(north == .init(kmh: 70, isEstimate: false))
        let south = SpeedMonitor.limit(on: [eastWest, northSouth], at: crossing, course: 180, urban: false)
        #expect(south == .init(kmh: 50, isEstimate: false))
        let east = SpeedMonitor.limit(on: [northSouth, eastWest], at: crossing, course: 90, urban: false)
        #expect(east == .init(kmh: 50, isEstimate: true))
    }

    @Test func noRoadNearby() {
        let far = CLLocationCoordinate2D(latitude: 41.02, longitude: 29.02)
        #expect(SpeedMonitor.limit(on: [northSouth], at: far, course: nil, urban: false) == nil)
    }

    @Test func legalCategoryTags() {
        #expect(SpeedMonitor.postedLimit(["maxspeed:type": "TR:rural"], forward: nil) == 90)
        #expect(SpeedMonitor.postedLimit(["zone:maxspeed": "TR:30"], forward: true) == 30)
        #expect(SpeedMonitor.postedLimit(["maxspeed": "82", "maxspeed:forward": "60"], forward: nil) == 82)
    }

    @Test func estimatesByRoadType() {
        #expect(SpeedMonitor.estimatedLimit(["highway": "motorway"], urban: true) == 120)
        #expect(SpeedMonitor.estimatedLimit(["highway": "trunk", "oneway": "yes"], urban: false) == 110)
        #expect(SpeedMonitor.estimatedLimit(["highway": "trunk", "oneway": "yes"], urban: true) == 50)
        #expect(SpeedMonitor.estimatedLimit(["highway": "secondary"], urban: false) == 90)
        #expect(SpeedMonitor.estimatedLimit(["highway": "residential"], urban: false) == 50)
        #expect(SpeedMonitor.estimatedLimit(["highway": "service"], urban: false) == nil)
    }
}

@MainActor
struct BrandMatchTests {
    @Test func matchesSelectedBrand() {
        #expect(SettingsStore.matches("Shell Kadıköy", any: ["Shell"]))
        #expect(SettingsStore.matches("OPET Göztepe", any: ["Opet"]))
        #expect(SettingsStore.matches("BP Bostancı", any: ["BP"]))
        #expect(SettingsStore.matches("ISPARK Otopark", any: ["İSPARK"]))
    }

    @Test func shortNamesNeedWholeWord() {
        #expect(!SettingsStore.matches("BPX Market", any: ["BP"]))
    }

    @Test func otherBrandsFiltered() {
        #expect(!SettingsStore.matches("Petrol Ofisi Moda", any: ["Opet", "Shell"]))
    }

    @Test func emptySelectionShowsAll() {
        #expect(SettingsStore.matches("Herhangi bir istasyon", any: []))
    }
}

@MainActor
struct SpokenDistanceTests {
    @Test func kilometres() {
        #expect(NavigationManager.spoken(1500) == "1,5 kilometre")
        #expect(NavigationManager.spoken(2000) == "2 kilometre")
    }

    @Test func metresRoundedToTen() {
        #expect(NavigationManager.spoken(123) == "120 metre")
        #expect(NavigationManager.spoken(3) == "10 metre")
    }
}

struct NightModeTests {
    private let istanbul = CLLocationCoordinate2D(latitude: 41.01, longitude: 28.98)

    private func utc(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    @Test func summerNoonIsLight() {
        #expect(!NightMode.isDark(at: istanbul, date: utc("2026-06-21T09:00:00Z")))
    }

    @Test func summerNightIsDark() {
        #expect(NightMode.isDark(at: istanbul, date: utc("2026-06-21T20:30:00Z")))
    }

    @Test func winterEveningIsDark() {
        // 18:30 yerel saat; Aralık'ta İstanbul'da güneş ~16:40'ta batar.
        #expect(NightMode.isDark(at: istanbul, date: utc("2026-12-21T15:30:00Z")))
    }

    @Test func winterMorningIsLight() {
        #expect(!NightMode.isDark(at: istanbul, date: utc("2026-12-21T07:00:00Z")))
    }
}

struct MealRotationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 3600

    @Test func skipsPlacesSuggestedThisWeek() {
        let history = ["A": now.addingTimeInterval(-2 * day)]
        #expect(OutingSuggester.choose(from: ["A", "B"], history: history, now: now) == "B")
    }

    @Test func repeatsAfterAWeek() {
        let history = ["A": now.addingTimeInterval(-8 * day)]
        #expect(OutingSuggester.choose(from: ["A", "B"], history: history, now: now) == "A")
    }

    @Test func fallsBackToOldestWhenAllRecent() {
        let history = ["A": now.addingTimeInterval(-1 * day), "B": now.addingTimeInterval(-3 * day)]
        #expect(OutingSuggester.choose(from: ["A", "B"], history: history, now: now) == "B")
    }

    @Test func emptyListHasNoPick() {
        #expect(OutingSuggester.choose(from: [], history: [:], now: now) == nil)
    }
}

struct JokeDestinationTests {
    @Test func jokeWordsGetAQuip() {
        #expect(JokeDestinations.quip(for: "Uzaya") != nil)
        #expect(JokeDestinations.quip(for: "Fizan'a") != nil)
        #expect(JokeDestinations.quip(for: "  DÜNYANIN SONUNA ") != nil)
        #expect(JokeDestinations.quip(for: "Uzaklara") != nil)
    }

    @Test func realPlacesAreSearched() {
        #expect(JokeDestinations.quip(for: "Fizan Kafe") == nil)
        #expect(JokeDestinations.quip(for: "Ayazağa") == nil)
        #expect(JokeDestinations.quip(for: "Kadıköy") == nil)
    }
}

struct FavoriteMatchTests {
    @Test func matchesStartOfNameOrWord() {
        #expect(FavoritesStore.matches("Annemler", query: "annem"))
        #expect(FavoritesStore.matches("Spor salonu", query: "salon"))
        #expect(FavoritesStore.matches("İş", query: "is"))
        #expect(FavoritesStore.matches("Ev", query: "EV"))
    }

    @Test func doesNotMatchMiddleOrEmpty() {
        #expect(!FavoritesStore.matches("Annemler", query: "mler"))
        #expect(!FavoritesStore.matches("Ev", query: "  "))
    }
}

@MainActor
struct LiveShareTests {
    @Test func codeIsSixUnambiguousCharacters() {
        let code = LiveShare.makeCode()
        #expect(code.count == 6)
        #expect(!code.contains { "01OI".contains($0) })
    }

    @Test func joinCodeIsNormalized() {
        #expect(LiveShare.normalize(" ab-c 12i ") == "ABC12I")
    }

    @Test func peerDecodesFromServer() throws {
        let json = #"{"members":[{"id":"x1","name":"Ali","lat":41.0,"lon":29.0,"eta":1800000000,"at":1799999000000}]}"#
        struct Reply: Decodable { var members: [LiveShare.Peer] }
        let peer = try #require(try JSONDecoder().decode(Reply.self, from: Data(json.utf8)).members.first)
        #expect(peer.displayName == "Ali")
        #expect(peer.etaDate == Date(timeIntervalSince1970: 1_800_000_000))
    }
}

struct BackupFormatTests {
    @Test func androidNumericIDRoundTrips() {
        let uuid = BackupFormat.uuid("1733184000123")
        #expect(BackupFormat.idString(uuid) == "1733184000123")
        #expect(BackupFormat.uuid("1733184000123") == uuid)
    }

    @Test func uuidStaysUUID() {
        let uuid = UUID()
        #expect(BackupFormat.idString(uuid) == uuid.uuidString)
        #expect(BackupFormat.uuid(uuid.uuidString) == uuid)
    }

    @Test func androidDocumentDecodes() throws {
        let json = """
        {"sections":{"trips":{"updatedAt":5,"data":[{"date":1733184000123,"destination":"İş","distance":1200.5,
        "duration":300,"maxSpeedKmh":80,"walking":false,"origin":null,"fuelCost":null}]},
        "favorites":{"updatedAt":1,"data":{"home":null,"work":{"name":"İş","subtitle":"","lat":41,"lon":29},"favorites":[]}},
        "vehicles":"bozuk"}}
        """
        let doc = try JSONDecoder().decode(BackupDocument.self, from: Data(json.utf8))
        #expect(doc.sections.trips?.data.first?.maxSpeedKmh == 80)
        #expect(doc.sections.favorites?.data.work?.lat == 41)
        #expect(doc.sections.vehicles == nil)
    }
}

struct RouteLearningTests {
    /// (0,0)'dan kuzeye düz giden yol; `bulge` > 0 ise ortası doğuya kayar (başka sokak).
    private func line(bulge: Double = 0, points: Int = 40) -> [CLLocationCoordinate2D] {
        (0..<points).map { i in
            let middle = i > points / 4 && i < points * 3 / 4
            return CLLocationCoordinate2D(latitude: 41 + Double(i) * 0.0005, longitude: 29 + (middle ? bulge : 0))
        }
    }

    @Test func sameRoadIsSame() {
        #expect(RouteLearning.isSame(line(), line()))
        // 30 m'lik GPS kayması aynı yol sayılır.
        #expect(RouteLearning.isSame(line(), line(bulge: 0.0003)))
    }

    @Test func otherStreetIsDifferent() {
        #expect(!RouteLearning.isSame(line(), line(bulge: 0.01)))
    }

    @Test func habitualNeedsTwoMatchingTrips() {
        #expect(RouteLearning.habitual([line(bulge: 0.01)]) == nil)
        #expect(RouteLearning.habitual([line(), line(bulge: 0.01)]) == nil)
        // En yeni iki yolculuk aynı yoldan: en yenisi döner.
        #expect(RouteLearning.habitual([line(bulge: 0.01), line(bulge: 0.01), line()]) == 0)
        #expect(RouteLearning.habitual([line(), line(bulge: 0.01), line(bulge: 0.01)]) == 1)
    }

    @Test func detourPeakIsOnTheOtherStreet() {
        let track = line(bulge: 0.01)
        let vias = RouteLearning.detours(of: track, from: line())
        #expect(vias.count == 1)
        #expect(abs(track[vias[0]].longitude - 29.01) < 0.000001)
        #expect(RouteLearning.detours(of: line(), from: line()).isEmpty)
    }

    @Test func sampleKeepsEndsAndLimit() {
        let points = line(points: 200)
        let sampled = RouteLearning.sample(points, spacing: 10, limit: 50)
        #expect(sampled.count == 50)
        #expect(sampled.first?.latitude == points.first?.latitude)
        #expect(sampled.last?.latitude == points.last?.latitude)
    }
}

struct VoicePolicyTests {
    @Test func modesFilterKinds() {
        #expect(VoiceMode.all.allows(.warning))
        #expect(VoiceMode.all.allows(.earlyCall))
        #expect(!VoiceMode.directions.allows(.warning))
        #expect(VoiceMode.directions.allows(.finalCall(critical: false)))
        #expect(VoiceMode.warnings.allows(.warning))
        #expect(!VoiceMode.warnings.allows(.earlyCall))
        #expect(!VoiceMode.warnings.allows(.route))
        #expect(!VoiceMode.critical.allows(.earlyCall))
        #expect(!VoiceMode.critical.allows(.finalCall(critical: false)))
        #expect(VoiceMode.critical.allows(.finalCall(critical: true)))
        #expect(!VoiceMode.critical.allows(.warning))
        #expect(!VoiceMode.silent.allows(.feedback))
        #expect(VoiceMode.warnings.allows(.feedback))
    }

    @Test func sameSentenceNotRepeatedTooSoon() {
        var filter = RepeatFilter()
        let start = Date()
        let first = filter.shouldSpeak("Hız sınırı 50. Yavaşlayın.", kind: .warning, now: start)
        let repeated = filter.shouldSpeak("Hız sınırı 50. Yavaşlayın.", kind: .warning, now: start.addingTimeInterval(60))
        let other = filter.shouldSpeak("Hız sınırı 70. Yavaşlayın.", kind: .warning, now: start.addingTimeInterval(60))
        let later = filter.shouldSpeak("Hız sınırı 50. Yavaşlayın.", kind: .warning, now: start.addingTimeInterval(130))
        let feedback1 = filter.shouldSpeak("Rota kaydedildi.", kind: .feedback, now: start)
        let feedback2 = filter.shouldSpeak("Rota kaydedildi.", kind: .feedback, now: start)
        #expect(first)
        #expect(!repeated)
        #expect(other)
        #expect(later)
        #expect(feedback1 && feedback2)
    }
}

struct ManeuverTests {
    private func kind(_ text: String, _ angle: Double? = nil) -> ManeuverKind {
        Maneuver.classify(text, angle: angle, isLast: false).kind
    }

    @Test func turnsFromText() {
        #expect(kind("Sağa dönün, Atatürk Caddesi", 88) == .right)
        #expect(kind("Sola dönün", -92) == .left)
        #expect(kind("Turn left onto Main St", -95) == .left)
        #expect(kind("Hafif sağa dönün", 30) == .slightRight)
        #expect(kind("Sağa dönün", 140) == .sharpRight)
    }

    @Test func streetNamesDoNotPickSide() {
        // "Sağlık" sokak adı "sağ" sayılmamalı; açıdan sola dönüş bulunmalı.
        #expect(kind("Sağlık Sokağı'na dönün", -85) == .left)
    }

    @Test func forksAndExits() {
        #expect(kind("Solda kalın", -12) == .keepLeft)
        #expect(kind("Keep right at the fork", 10) == .keepRight)
        #expect(kind("Sağdan devam edin", 15) == .keepRight)
        #expect(kind("Ankara çıkışını kullanın", 25) == .exitRight)
        #expect(kind("Take exit 12 on the left", -20) == .exitLeft)
    }

    @Test func roundaboutExitNumber() {
        let m = Maneuver.classify("Döner kavşakta 2. çıkıştan çıkın", angle: 40, isLast: false)
        #expect(m.kind == .roundabout)
        #expect(m.exit == 2)
        #expect(Maneuver.classify("At the roundabout, take the third exit", angle: nil, isLast: false).exit == 3)
    }

    @Test func geometryFallbackAndArrival() {
        #expect(kind("Devam edin", 3) == .straight)
        #expect(kind("", -100) == .left)
        #expect(kind("", 175) == .uTurn)
        #expect(Maneuver.classify("Hedef sağda", angle: 10, isLast: true).kind == .arrive)
    }

    @Test func turnAngleSign() throws {
        // Kuzeye gidip doğuya (sağa) dönen yol.
        let points = [
            CLLocationCoordinate2D(latitude: 41.0000, longitude: 29.0000),
            CLLocationCoordinate2D(latitude: 41.0005, longitude: 29.0000),
            CLLocationCoordinate2D(latitude: 41.0005, longitude: 29.0007),
        ]
        let angle = try #require(Maneuver.turnAngle(points, at: 1))
        #expect(abs(angle - 90) < 5)
    }
}

struct RouteProgressTests {
    /// Kuzeye düz giden, 11 noktalı (~111 m arayla) bir rota; manevralar 0., 5. ve 10. noktada.
    private func straightRoute() throws -> NavRoute {
        let latitudes = (0...10).map { 41.0 + Double($0) * 0.001 }
        let step = { (i: Int, text: String) in
            "{\"instructions\":\"\(text)\",\"distance\":555,\"startLatitude\":\(latitudes[i]),\"startLongitude\":29.0}"
        }
        let json = """
        {"name":"Test","distance":1110,"expectedTravelTime":120,"isWalking":false,
         "steps":[\(step(0, "")),\(step(5, "Sola dönün")),\(step(10, "Hedef"))],
         "latitudes":\(latitudes),"longitudes":\(Array(repeating: 29.0, count: 11))}
        """
        return try JSONDecoder().decode(NavRoute.self, from: Data(json.utf8))
    }

    @Test func stepStartsOnPolyline() throws {
        #expect(try straightRoute().stepPointIndices == [0, 5, 10])
    }

    @Test func findsSegmentAhead() throws {
        let route = try straightRoute()
        // 6. ile 7. nokta arasında, yoldan ~10 m yanda.
        let here = CLLocation(latitude: 41.0065, longitude: 29.00012)
        #expect(route.segment(near: here, from: 0, tolerance: 25) == 6)
    }

    @Test func noSegmentWhenOffRoute() throws {
        let route = try straightRoute()
        let far = CLLocation(latitude: 41.0065, longitude: 29.01)
        #expect(route.segment(near: far, from: 0, tolerance: 25) == nil)
    }
}

struct RouteShareTests {
    @Test func linkRoundTrips() throws {
        var components = URLComponents(string: "yolarkadasi://rota")!
        components.queryItems = RouteShare.query(
            destination: Place(name: "Kadıköy İskele", coordinate: .init(latitude: 40.99123, longitude: 29.02345)),
            via: [Place(name: "x", coordinate: .init(latitude: 41.0, longitude: 28.9))],
            walking: true)
        let url = try #require(components.url)
        let route = try #require(RouteShare.parse(url))
        #expect(route.destination.name == "Kadıköy İskele")
        #expect(abs(route.destination.latitude - 40.99123) < 0.00001)
        #expect(route.via.count == 1)
        #expect(route.walking)
    }

    @Test func badLinkIsRejected() {
        #expect(RouteShare.parse(URL(string: "yolarkadasi://rota?hedef=abc")!) == nil)
    }
}

struct TrafficTests {
    @Test func tomtomFactorWithinRange() {
        #expect(TomTomService.factor(tomtom: 1500, apple: 1000) == 1.5)
    }

    @Test func tomtomFactorRejectsOutliers() {
        #expect(TomTomService.factor(tomtom: 5000, apple: 1000) == nil)
        #expect(TomTomService.factor(tomtom: 100, apple: 1000) == nil)
        #expect(TomTomService.factor(tomtom: 100, apple: 0) == nil)
    }
}

struct IbbTrafficTests {
    @Test func geohashMatchesKnownValue() {
        // Bilinen örnek: 57.64911, 10.40744 → u4pruy
        #expect(IbbTraffic.geohash(latitude: 57.64911, longitude: 10.40744) == "u4pruy")
    }

    @Test func slowSectionsAreGrouped() {
        let a = CLLocationCoordinate2D(latitude: 41.0, longitude: 29.0)
        let b = CLLocationCoordinate2D(latitude: 41.0001, longitude: 29.0)
        let c = CLLocationCoordinate2D(latitude: 41.0002, longitude: 29.0)
        let hash = IbbTraffic.geohash(latitude: 41.00005, longitude: 29.0)
        var slots = Array(repeating: 100, count: 72)
        slots[8] = 30
        let sections = IbbTraffic.sections(points: [a, b, c], cells: [hash: slots], slot: 8)
        #expect(sections.count == 1)
        #expect(sections.first?.level == 2)
        #expect(sections.first?.coordinates.count == 3)
        #expect(IbbTraffic.sections(points: [a, b, c], cells: [hash: slots], slot: 9).isEmpty)
    }
}
