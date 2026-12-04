package com.musafirat.yolarkadasi.nav

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import com.musafirat.yolarkadasi.store.Settings
import java.util.Locale

/** Yönlendirme cümlelerini Türkçe sesle okur; konuşurken müziğin sesini kısar. */
class SpeechGuide(context: Context) {
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()
    private val focusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
        .setAudioAttributes(attributes)
        .build()
    private var ready = false

    /** Telefonda Türkçe ses paketi yoksa false olur; ekranda uyarı gösterilir. */
    var hasTurkishVoice = true
        private set

    private val tts: TextToSpeech = TextToSpeech(context.applicationContext) { status ->
        if (status == TextToSpeech.SUCCESS) {
            val result = tts.setLanguage(Locale("tr", "TR"))
            hasTurkishVoice = result != TextToSpeech.LANG_MISSING_DATA && result != TextToSpeech.LANG_NOT_SUPPORTED
            tts.setAudioAttributes(attributes)
            ready = true
        }
    }

    init {
        tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {}
            override fun onDone(utteranceId: String?) {
                if (!tts.isSpeaking) audioManager.abandonAudioFocusRequest(focusRequest)
            }
            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                audioManager.abandonAudioFocusRequest(focusRequest)
            }
        })
    }

    private val repeats = RepeatFilter()

    /**
     * Seçili sesli bildirim moduna göre okur; aynı cümle kısa sürede tekrar gelirse atlar.
     * Uyarılar o an okunan yön tarifini kesmez, arkasına eklenir.
     */
    fun speak(text: String, kind: VoiceKind) {
        if (!ready || text.isBlank()) return
        if (!Settings.voiceMode.allows(kind) || !repeats.shouldSpeak(text, kind)) return
        audioManager.requestAudioFocus(focusRequest)
        val queue = if (kind == VoiceKind.Warning) TextToSpeech.QUEUE_ADD else TextToSpeech.QUEUE_FLUSH
        tts.speak(text, queue, null, "yol")
    }

    fun stop() {
        tts.stop()
        audioManager.abandonAudioFocusRequest(focusRequest)
    }
}
