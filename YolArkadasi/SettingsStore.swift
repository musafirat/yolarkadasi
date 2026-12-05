import Foundation
import Observation

/// Kullanıcının seçtiği akaryakıt markaları ve otopark işletmecileri.
@MainActor
@Observable
final class SettingsStore {
    static let shared = SettingsStore()

    static let defaultFuelBrands = [
        "Opet", "Shell", "Petrol Ofisi", "BP", "TotalEnergies", "Aytemiz", "Lukoil",
        "Türkiye Petrolleri", "Alpet", "Kadoil", "Moil", "Sunpet", "GO"
    ]
    static let defaultParkingOperators = ["İSPARK", "İzelman", "Belpa", "Kocaeli Park"]

    /// Listede görünen tüm markalar (varsayılanlar + kullanıcının eklediği).
    private(set) var fuelBrands: [String]
    private(set) var parkingOperators: [String]
    /// Seçili olanlar. Boşsa hepsi gösterilir.
    private(set) var selectedFuelBrands: Set<String>
    private(set) var selectedParkingOperators: Set<String>

    // Öneri özellikleri (ayarlardan açılıp kapanır, varsayılan açık).
    var suggestBreakfast: Bool { didSet { defaults.set(suggestBreakfast, forKey: "suggestBreakfast") } }
    var suggestLunch: Bool { didSet { defaults.set(suggestLunch, forKey: "suggestLunch") } }
    var suggestDinner: Bool { didSet { defaults.set(suggestDinner, forKey: "suggestDinner") } }
    var suggestFrequentRoute: Bool { didSet { defaults.set(suggestFrequentRoute, forKey: "suggestFrequentRoute") } }
    var suggestFavorites: Bool { didSet { defaults.set(suggestFavorites, forKey: "suggestFavorites") } }
    var showWeekendTourButton: Bool { didSet { defaults.set(showWeekendTourButton, forKey: "showWeekendTourButton") } }

    // Yönlendirme ekranında gösterilecekler (ekran kalabalık olmasın diye ayrı ayrı kapatılabilir).
    var navShowFuel: Bool { didSet { defaults.set(navShowFuel, forKey: "navShowFuel") } }
    var navShowSpeed: Bool { didSet { defaults.set(navShowSpeed, forKey: "navShowSpeed") } }
    var navShowRadarButton: Bool { didSet { defaults.set(navShowRadarButton, forKey: "navShowRadarButton") } }
    var navShowDetourButton: Bool { didSet { defaults.set(navShowDetourButton, forKey: "navShowDetourButton") } }
    var navShowReportButton: Bool { didSet { defaults.set(navShowReportButton, forKey: "navShowReportButton") } }
    /// Kavşak/çatal yön okunun yeri.
    var maneuverArrowPosition: ManeuverArrowPosition {
        didSet { defaults.set(maneuverArrowPosition.rawValue, forKey: "maneuverArrowPosition") }
    }

    // Rota tercihleri (varsayılan kapalı).
    var avoidTolls: Bool { didSet { defaults.set(avoidTolls, forKey: "avoidTolls") } }
    var avoidHighways: Bool { didSet { defaults.set(avoidHighways, forKey: "avoidHighways") } }
    /// Haritada trafik yoğunluğu renkleri (Apple Haritalar verisi).
    var showTraffic: Bool { didSet { defaults.set(showTraffic, forKey: "showTraffic") } }
    /// TomTom geliştirici anahtarı; boşsa TomTom kullanılmaz.
    var tomtomKey: String { didSet { defaults.set(tomtomKey, forKey: "tomtomKey") } }
    /// İstanbul'da rotayı İBB verisiyle olağan trafiğe göre renklendir (kendi sunucu gerekir).
    var ibbTraffic: Bool { didSet { defaults.set(ibbTraffic, forKey: "ibbTraffic") } }
    /// Sık gidilen yerlere hangi yoldan gidildiğini öğrenip "Tercih ettiğiniz rota" olarak öner (varsayılan açık).
    var learnRoutes: Bool { didSet { defaults.set(learnRoutes, forKey: "learnRoutes") } }

    /// 2 saatten uzun sürüşte mola önerisi.
    var breakReminder: Bool { didSet { defaults.set(breakReminder, forKey: "breakReminder") } }
    /// Tema: gün batımına göre otomatik, hep koyu, hep açık ya da telefonun ayarı.
    var nightMode: NightModeSetting {
        didSet {
            defaults.set(nightMode.rawValue, forKey: "nightMode")
            Appearance.apply()
        }
    }

    /// Sesli bildirimlerin hangileri okunsun (SpeechGuide her cümlede bakar).
    var voiceMode: VoiceMode { didSet { defaults.set(voiceMode.rawValue, forKey: "voiceMode") } }

    /// İlk açılış izin rehberi tamamlandı mı.
    var onboardingDone: Bool { didSet { defaults.set(onboardingDone, forKey: "onboardingDone") } }
    /// Otomatik park algılama (arka planda konum + hareket).
    var autoParking: Bool {
        didSet {
            defaults.set(autoParking, forKey: "autoParking")
            autoParking ? ParkingDetector.shared.enable() : ParkingDetector.shared.disable()
        }
    }

    private let defaults = UserDefaults.standard

    private init() {
        fuelBrands = defaults.stringArray(forKey: "fuelBrands") ?? Self.defaultFuelBrands
        parkingOperators = defaults.stringArray(forKey: "parkingOperators") ?? Self.defaultParkingOperators
        selectedFuelBrands = Set(defaults.stringArray(forKey: "selectedFuelBrands") ?? [])
        selectedParkingOperators = Set(defaults.stringArray(forKey: "selectedParkingOperators") ?? [])
        let flag = { (key: String) in UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        suggestBreakfast = flag("suggestBreakfast")
        suggestLunch = flag("suggestLunch")
        suggestDinner = flag("suggestDinner")
        suggestFrequentRoute = flag("suggestFrequentRoute")
        suggestFavorites = flag("suggestFavorites")
        showWeekendTourButton = flag("showWeekendTourButton")
        // Yakıt tahmini önizlemede hep görünür; yönlendirmede varsayılan kapalı.
        navShowFuel = UserDefaults.standard.object(forKey: "navShowFuel") as? Bool ?? false
        navShowSpeed = flag("navShowSpeed")
        navShowRadarButton = flag("navShowRadarButton")
        navShowDetourButton = flag("navShowDetourButton")
        navShowReportButton = flag("navShowReportButton")
        maneuverArrowPosition = UserDefaults.standard.string(forKey: "maneuverArrowPosition")
            .flatMap(ManeuverArrowPosition.init) ?? .left
        avoidTolls = UserDefaults.standard.bool(forKey: "avoidTolls")
        avoidHighways = UserDefaults.standard.bool(forKey: "avoidHighways")
        breakReminder = flag("breakReminder")
        showTraffic = flag("showTraffic")
        tomtomKey = UserDefaults.standard.string(forKey: "tomtomKey") ?? ""
        ibbTraffic = flag("ibbTraffic")
        learnRoutes = flag("learnRoutes")
        // Eski "Gün batımında gece modu" anahtarı kapalıysa telefonun ayarıyla başla.
        nightMode = UserDefaults.standard.string(forKey: "nightMode").flatMap(NightModeSetting.init)
            ?? (flag("autoNightMode") ? .auto : .system)
        onboardingDone = UserDefaults.standard.bool(forKey: "onboardingDone")
        // Eski "sesi kapat" düğmesi kapalıysa sessizle başla.
        voiceMode = UserDefaults.standard.string(forKey: "voiceMode").flatMap(VoiceMode.init)
            ?? (UserDefaults.standard.bool(forKey: "voiceMuted") ? .silent : .all)
        autoParking = flag("autoParking")
    }

    func toggleFuelBrand(_ brand: String) {
        selectedFuelBrands.formSymmetricDifference([brand])
        defaults.set(Array(selectedFuelBrands), forKey: "selectedFuelBrands")
    }

    func toggleParkingOperator(_ name: String) {
        selectedParkingOperators.formSymmetricDifference([name])
        defaults.set(Array(selectedParkingOperators), forKey: "selectedParkingOperators")
    }

    func addFuelBrand(_ brand: String) {
        let brand = brand.trimmingCharacters(in: .whitespaces)
        guard !brand.isEmpty, !fuelBrands.contains(brand) else { return }
        fuelBrands.append(brand)
        defaults.set(fuelBrands, forKey: "fuelBrands")
        toggleFuelBrand(brand)
    }

    func addParkingOperator(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !parkingOperators.contains(name) else { return }
        parkingOperators.append(name)
        defaults.set(parkingOperators, forKey: "parkingOperators")
        toggleParkingOperator(name)
    }

    /// Yer adı seçili markalardan biriyle eşleşiyor mu? Hiç seçim yoksa her yer geçer.
    static func matches(_ name: String, any brands: Set<String>) -> Bool {
        guard !brands.isEmpty else { return true }
        let normalizedName = normalize(name)
        let words = Set(normalizedName.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        return brands.contains { brand in
            let key = normalize(brand)
            // Kısa adlar ("GO", "BP") başka kelimelerin içinde yanlış eşleşmesin diye tam kelime aranır.
            return key.count <= 3 ? words.contains(key) : normalizedName.contains(key)
        }
    }

    private static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR"))
            .replacingOccurrences(of: "ı", with: "i")
    }
}
