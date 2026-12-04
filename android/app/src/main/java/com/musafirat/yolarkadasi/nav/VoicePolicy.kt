package com.musafirat.yolarkadasi.nav

/** Sesli bildirimlerin ne kadarının okunacağı. Ayarlardan ve yönlendirme ekranındaki hoparlör düğmesinden seçilir. */
enum class VoiceMode(val title: String, val detail: String) {
    All("Tümü", "Yön tarifi ve bütün uyarılar"),
    Directions("Sadece yön", "Dönüşler okunur, uyarılar okunmaz"),
    Warnings("Sadece uyarılar", "Radar, hız ve mola uyarıları; yön okunmaz"),
    Critical("Sadece kritik dönüşler", "Her dönüşte tek anons, düz yollar sessiz"),
    Silent("Sessiz", "Hiçbir şey okunmaz");

    fun allows(kind: VoiceKind): Boolean = when {
        this == Silent -> false
        kind == VoiceKind.Feedback -> true
        this == All -> true
        this == Directions -> kind != VoiceKind.Warning
        this == Warnings -> kind == VoiceKind.Warning
        else -> kind == VoiceKind.Route || kind == VoiceKind.CriticalFinalCall
    }
}

/** Okunacak cümlenin türü; hangi modda okunacağını ve ne sıklıkla tekrarlanabileceğini belirler. */
enum class VoiceKind(val repeatWindowMs: Long) {
    /** Manevradan çok önce yapılan ilk yön anonsu. */
    EarlyCall(20_000),
    /** Manevraya yaklaşınca yapılan son anons; düz devam gibi önemsiz adımlar. */
    FinalCall(20_000),
    /** Gerçek bir dönüş, çatal, çıkış ya da döner kavşak için son anons. */
    CriticalFinalCall(20_000),
    /** Varış, ara nokta, yeniden rota gibi rota olayları. */
    Route(30_000),
    /** Radar, hız sınırı, mola ve ileride eklenecek diğer uyarılar. */
    Warning(120_000),
    /** Kullanıcının bir dokunuşuna yanıt; sessiz değilse hep okunur. */
    Feedback(0),
}

/** Aynı cümlenin kısa sürede tekrar okunmasını engeller. */
class RepeatFilter {
    private val lastSpoken = HashMap<String, Long>()

    fun shouldSpeak(text: String, kind: VoiceKind, now: Long = System.currentTimeMillis()): Boolean {
        lastSpoken.entries.removeAll { now - it.value > 300_000 }
        val last = lastSpoken[text]
        if (last != null && now - last < kind.repeatWindowMs) return false
        lastSpoken[text] = now
        return true
    }
}

/** Valhalla manevra türüne göre: düz devam, isim değişimi, birleşme ve başlangıç kritik sayılmaz. */
fun isCriticalManeuver(type: Int): Boolean = type !in setOf(0, 1, 2, 3, 7, 8, 17, 22, 25)
