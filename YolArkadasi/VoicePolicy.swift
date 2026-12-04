import Foundation

/// Sesli bildirimlerin ne kadarının okunacağı. Ayarlardan ve yönlendirme ekranındaki hoparlör düğmesinden seçilir.
enum VoiceMode: String, CaseIterable, Identifiable {
    /// Yön tarifi ve bütün uyarılar.
    case all
    /// Sadece yön tarifi (radar, hız, mola gibi uyarılar okunmaz).
    case directions
    /// Sadece uyarılar (radar, hız sınırı, mola ve ileride eklenecek uyarılar); yön tarifi okunmaz.
    case warnings
    /// Her dönüş için tek, son anons; düz devam gibi önemsiz adımlar okunmaz. Uyarılar okunmaz.
    case critical
    case silent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Tümü"
        case .directions: "Sadece yön"
        case .warnings: "Sadece uyarılar"
        case .critical: "Sadece kritik dönüşler"
        case .silent: "Sessiz"
        }
    }

    var detail: String {
        switch self {
        case .all: "Yön tarifi ve bütün uyarılar"
        case .directions: "Dönüşler okunur, uyarılar okunmaz"
        case .warnings: "Radar, hız ve mola uyarıları; yön okunmaz"
        case .critical: "Her dönüşte tek anons, düz yollar sessiz"
        case .silent: "Hiçbir şey okunmaz"
        }
    }

    var symbol: String {
        switch self {
        case .all: "speaker.wave.3.fill"
        case .directions: "arrow.triangle.turn.up.right.diamond.fill"
        case .warnings: "exclamationmark.triangle.fill"
        case .critical: "speaker.wave.1.fill"
        case .silent: "speaker.slash.fill"
        }
    }

    func allows(_ kind: VoiceKind) -> Bool {
        switch (self, kind) {
        case (.silent, _): false
        case (_, .feedback): true
        case (.all, _): true
        case (.directions, .warning): false
        case (.directions, _): true
        case (.warnings, .warning): true
        case (.warnings, _): false
        case (.critical, .finalCall(let critical)): critical
        case (.critical, .route): true
        case (.critical, _): false
        }
    }
}

/// Okunacak cümlenin türü; hangi modda okunacağını ve ne sıklıkla tekrarlanabileceğini belirler.
enum VoiceKind: Equatable {
    /// Manevradan çok önce yapılan ilk yön anonsu ("2 kilometre sonra sağa dönün").
    case earlyCall
    /// Manevraya yaklaşınca yapılan son anons. `critical`: düz devam değil, gerçek bir dönüş/çatal/çıkış.
    case finalCall(critical: Bool)
    /// Varış, ara nokta, yeniden rota gibi rota olayları.
    case route
    /// Radar, hız sınırı, mola ve ileride eklenecek diğer uyarılar.
    case warning
    /// Kullanıcının bir dokunuşuna yanıt ("Rota kaydedildi"); sessiz değilse hep okunur.
    case feedback

    /// Aynı cümle bu süre içinde tekrar gelirse okunmaz.
    var repeatWindow: TimeInterval {
        switch self {
        case .earlyCall, .finalCall: 20
        case .route: 30
        case .warning: 120
        case .feedback: 0
        }
    }
}

/// Aynı cümlenin kısa sürede tekrar okunmasını engeller.
struct RepeatFilter {
    private var lastSpoken: [String: Date] = [:]

    mutating func shouldSpeak(_ text: String, kind: VoiceKind, now: Date = Date()) -> Bool {
        lastSpoken = lastSpoken.filter { now.timeIntervalSince($0.value) < 300 }
        if let last = lastSpoken[text], now.timeIntervalSince(last) < kind.repeatWindow { return false }
        lastSpoken[text] = now
        return true
    }
}

enum ManeuverText {
    /// Talimat düz devam etmekten ibaretse kritik sayılmaz ("Devam edin", "Atatürk Cd. olarak devam edin").
    /// MapKit manevra türü vermediği için metinden çıkarılır.
    static func isCritical(_ instruction: String) -> Bool {
        let text = instruction.lowercased(with: Locale(identifier: "tr_TR"))
        let turnWords = ["sağ", "sol", "dön", "çıkış", "kavşak", "rampa", "ayrıl", "sap", "geri", "feribot", "hedef", "varış"]
        if turnWords.contains(where: text.contains) { return true }
        let straightWords = ["devam", "düz", "ilerle", "olur", "katıl"]
        return !straightWords.contains(where: text.contains)
    }
}
