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

    /// Sesli yönlendirme kapalıysa (yönlendirme ekranındaki hoparlör düğmesi) hiçbir şey okunmaz.
    static var isMuted: Bool { UserDefaults.standard.bool(forKey: "voiceMuted") }

    func speak(_ text: String) {
        guard !Self.isMuted else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synthesizer.stopSpeaking(at: .immediate)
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
