import AVFoundation
import CryptoKit

/// Yönlendirme cümlelerini Türkçe sesle okur; konuşurken müziğin sesini kısar.
/// "Doğal ses" açıksa cümleyi kendi sunucundaki Piper sesiyle okur (server/README.md).
/// Sunucu 1,5 saniyede cevap vermezse ya da ulaşılamazsa telefonun sesiyle okur; yönlendirme gecikmez.
@MainActor
final class SpeechGuide: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private let voice = AVSpeechSynthesisVoice(language: "tr-TR")
    private var player: AVAudioPlayer?
    /// Her yeni cümlede artar; geç gelen sunucu cevabı yeni cümlenin üstüne okunmasın.
    private var generation = 0
    private var prefetch: Task<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
        try? AVAudioSession.sharedInstance().setCategory(
            .playback,
            mode: .voicePrompt,
            options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
        )
    }

    /// Sesli yönlendirme kapalıysa (yönlendirme ekranındaki hoparlör düğmesi) hiçbir şey okunmaz.
    static var isMuted: Bool { UserDefaults.standard.bool(forKey: "voiceMuted") }

    func speak(_ raw: String) {
        guard !Self.isMuted else { return }
        let text = NaturalVoice.normalize(raw)
        guard !text.isEmpty else { return }
        generation += 1
        let current = generation
        silence()
        guard NaturalVoice.isEnabled else { return speakWithSystem(text) }
        if let cached = NaturalVoice.cached(text) { return play(cached, orSay: text) }
        Task {
            let data = await NaturalVoice.fetch(text, deadline: 1.5)
            guard current == generation, !Self.isMuted else { return }
            if let data { play(data, orSay: text) } else { speakWithSystem(text) }
        }
    }

    /// Rota başında sıradaki cümleleri arka planda indirir; yolda internet gitse de doğal sesle okunur.
    func prepare(_ texts: [String]) {
        prefetch?.cancel()
        guard NaturalVoice.isEnabled else { return }
        let list = texts.map(NaturalVoice.normalize).filter { !$0.isEmpty }
        prefetch = Task.detached(priority: .utility) {
            for text in list where !Task.isCancelled && NaturalVoice.cached(text) == nil {
                _ = await NaturalVoice.fetch(text, deadline: 15)
            }
        }
    }

    func stop() {
        generation += 1
        silence()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func silence() {
        synthesizer.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
    }

    private func speakWithSystem(_ text: String) {
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synthesizer.speak(utterance)
    }

    private func play(_ data: Data, orSay text: String) {
        guard let player = try? AVAudioPlayer(data: data) else { return speakWithSystem(text) }
        try? AVAudioSession.sharedInstance().setActive(true)
        player.delegate = self
        self.player = player
        if !player.play() { speakWithSystem(text) }
    }

    private func finished() {
        guard !synthesizer.isSpeaking, player?.isPlaying != true else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finished() }
    }
}

/// Kendi sunucundaki doğal ses (GET /ses?metin=…) ve telefondaki kopyaları.
/// Adres ve şifre Canlı konum ayarlarıyla ortaktır.
enum NaturalVoice {
    static let enabledKey = "naturalVoice"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) && base != nil }

    private static var base: String? {
        let url = (UserDefaults.standard.string(forKey: "liveShareServer") ?? "")
            .trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return url.lowercased().hasPrefix("http") ? url : nil
    }

    private static let folder: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DogalSes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func normalize(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func file(for text: String) -> URL {
        let hash = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(hash + ".wav")
    }

    static func cached(_ text: String) -> Data? {
        try? Data(contentsOf: file(for: text))
    }

    /// Sesi indirip saklar. `deadline` saniyede gelmezse nil döner ama indirme sürer, sonraki sefere hazır olur.
    static func fetch(_ text: String, deadline: TimeInterval) async -> Data? {
        guard let base, var components = URLComponents(string: base + "/ses") else { return nil }
        components.queryItems = [URLQueryItem(name: "metin", value: text)]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        let token = UserDefaults.standard.string(forKey: "liveShareToken") ?? ""
        if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let download = Task.detached(priority: .userInitiated) { () -> Data? in
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return nil }
            try? data.write(to: file(for: text), options: .atomic)
            return data
        }
        return await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            Task { once.resume(await download.value) }
            Task {
                try? await Task.sleep(for: .seconds(deadline))
                once.resume(nil)
            }
        }
    }
}

/// İndirme ile süre sınırından hangisi önce biterse cevap odur; ikincisi yok sayılır.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data?, Never>?

    init(_ continuation: CheckedContinuation<Data?, Never>) { self.continuation = continuation }

    func resume(_ value: Data?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
