import AVFoundation

/// Yönlendirme cümlelerini Türkçe sesle okur; konuşurken müziğin sesini kısar.
/// Sadece ana iş parçacığından kullanılır; delegate geri çağrıları da oraya gelir.
final class SpeechGuide: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let synthesizer = AVSpeechSynthesizer()
    private let voice = AVSpeechSynthesisVoice(language: "tr-TR")

    override init() {
        super.init()
        synthesizer.delegate = self
        try? AVAudioSession.sharedInstance().setCategory(
            .playback,
            mode: .voicePrompt,
            options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
        )
    }

    private var repeats = RepeatFilter()

    /// Seçili sesli bildirim moduna göre okur; aynı cümle kısa sürede tekrar gelirse atlar.
    /// Uyarılar o an okunan yön tarifini kesmez, arkasına eklenir.
    @MainActor func speak(_ text: String, kind: VoiceKind) {
        guard SettingsStore.shared.voiceMode.allows(kind), repeats.shouldSpeak(text, kind: kind) else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        if kind != .warning { synthesizer.stopSpeaking(at: .immediate) }
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
