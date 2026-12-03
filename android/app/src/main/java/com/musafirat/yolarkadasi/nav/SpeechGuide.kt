package com.musafirat.yolarkadasi.nav

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File
import java.util.Locale

/**
 * Yönlendirme cümlelerini Türkçe sesle okur; konuşurken müziğin sesini kısar.
 * "Doğal ses" açıksa cümleyi kendi sunucundaki Piper sesiyle okur (server/README.md).
 * Sunucu 1,5 saniyede cevap vermezse ya da ulaşılamazsa telefonun sesiyle okur; yönlendirme gecikmez.
 */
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
    private val natural = NaturalVoice(context.applicationContext)
    private val main = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    /** İndirmeler bu kapsamda sürer; süre sınırı dolsa da biter ve sonraki sefere hazır olur. */
    private val downloads = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var player: MediaPlayer? = null
    private var pending: Job? = null
    private var prefetch: Job? = null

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

    fun speak(raw: String) {
        val text = NaturalVoice.normalize(raw)
        if (text.isEmpty()) return
        silence()
        if (!natural.enabled) return speakWithSystem(text)
        natural.cached(text)?.let { return play(it, text) }
        val download = downloads.async { natural.download(text) }
        pending = main.launch {
            val file = withTimeoutOrNull(1500) { download.await() }
            if (file != null) play(file, text) else speakWithSystem(text)
        }
    }

    /** Rota başında sıradaki cümleleri arka planda indirir; yolda internet gitse de doğal sesle okunur. */
    fun prepare(texts: List<String>) {
        prefetch?.cancel()
        if (!natural.enabled) return
        val list = texts.map(NaturalVoice::normalize).filter { it.isNotEmpty() }
        prefetch = downloads.launch {
            for (text in list) {
                if (!isActive) break
                if (natural.cached(text) == null) natural.download(text)
            }
        }
    }

    fun stop() {
        silence()
        audioManager.abandonAudioFocusRequest(focusRequest)
    }

    private fun silence() {
        pending?.cancel()
        pending = null
        tts.stop()
        player?.release()
        player = null
    }

    private fun speakWithSystem(text: String) {
        if (!ready) return
        audioManager.requestAudioFocus(focusRequest)
        tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, "yol")
    }

    private fun play(file: File, text: String) {
        audioManager.requestAudioFocus(focusRequest)
        val mp = MediaPlayer()
        try {
            mp.setAudioAttributes(attributes)
            mp.setDataSource(file.path)
            mp.setOnCompletionListener {
                it.release()
                if (player === it) player = null
                audioManager.abandonAudioFocusRequest(focusRequest)
            }
            mp.prepare()
            mp.start()
            player = mp
        } catch (e: Exception) {
            mp.release()
            file.delete() // bozuk kopya bir daha çalınmasın
            speakWithSystem(text)
        }
    }
}
