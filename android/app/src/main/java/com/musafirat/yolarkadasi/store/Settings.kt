package com.musafirat.yolarkadasi.store

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import com.musafirat.yolarkadasi.nav.VoiceMode

/** Kullanıcı ayarları. Her biri Compose durumu olarak okunur, değişince telefona yazılır. */
object Settings {
    private lateinit var prefs: SharedPreferences

    class Flag(private val key: String, private val default: Boolean) {
        private var state: MutableState<Boolean>? = null
        var value: Boolean
            get() = (state ?: mutableStateOf(prefs.getBoolean(key, default)).also { state = it }).value
            set(v) {
                (state ?: mutableStateOf(v).also { state = it }).value = v
                prefs.edit().putBoolean(key, v).apply()
            }
    }

    // Rota tercihleri (varsayılan kapalı).
    val avoidTolls = Flag("avoidTolls", false)
    val avoidHighways = Flag("avoidHighways", false)
    /** Sık gidilen yerlere hangi yoldan gidildiğini öğrenip "Tercih ettiğiniz rota" olarak öner. */
    val learnRoutes = Flag("learnRoutes", true)
    /** Haritada trafik renkleri (TomTom anahtarı girildiyse). */
    val showTraffic = Flag("showTraffic", true)
    /** İstanbul'da İBB verisiyle olağan trafik (kendi sunucu gerekir; TomTom anahtarı varsa o kullanılır). */
    val ibbTraffic = Flag("ibbTraffic", true)

    /** Aynı yere ikinci kez gidince "sık kullanılanlara ekleyeyim mi?" sorusu. */
    val suggestFavorites = Flag("suggestFavorites", true)

    /** Araçtan inince park yerini kaydet, 200 m kala haber ver. İzin gerektirdiği için ilk açılışta sorulur. */
    val autoParking = Flag("autoParking", false)
    /** Uygulama açılınca, bu saatte sık gidilen yere rotayı önceden göster. */
    val suggestFrequentRoute = Flag("suggestFrequentRoute", true)
    /** 2 saatten uzun sürüşte mola önerisi. */
    val breakReminder = Flag("breakReminder", true)
    // Gezi modu önerileri.
    val suggestBreakfast = Flag("suggestBreakfast", true)
    val suggestDinner = Flag("suggestDinner", true)
    val showWeekendTourButton = Flag("showWeekendTourButton", true)
    /** Gün batımından sonra koyu harita ve tema; kapalıysa telefonun ayarı geçerli. */
    val autoNightMode = Flag("autoNightMode", true)
    /** Harita, arama ve rota için kendi sunucum (Canlı konumdaki adres). Kapalıysa ücretsiz genel servisler. */
    val ownMapServer = Flag("ownMapServer", false)
    val parkingAsked = Flag("parkingAsked", false)

    // Yönlendirme ekranında gösterilecekler (ekran kalabalık olmasın diye ayrı ayrı kapatılabilir).
    val navShowSpeed = Flag("navShowSpeed", true)
    val navShowRadarButton = Flag("navShowRadarButton", true)
    val navShowDetourButton = Flag("navShowDetourButton", true)
    val navShowReportButton = Flag("navShowReportButton", true)
    /** Yakıt tahmini önizlemede hep görünür; yönlendirmede varsayılan kapalı. */
    val navShowFuel = Flag("navShowFuel", false)

    private var voiceModeState: MutableState<VoiceMode>? = null
    /** Sesli bildirimlerin hangileri okunsun (SpeechGuide her cümlede bakar). */
    var voiceMode: VoiceMode
        get() = (voiceModeState ?: mutableStateOf(
            prefs.getString("voiceMode", null)?.let { name -> VoiceMode.entries.firstOrNull { it.name == name } }
                ?: VoiceMode.All
        ).also { voiceModeState = it }).value
        set(v) {
            (voiceModeState ?: mutableStateOf(v).also { voiceModeState = it }).value = v
            prefs.edit().putString("voiceMode", v.name).apply()
        }

    /** Kavşak/çatal yön okunun yeri: "left", "center", "right" ya da "banner" (yalnızca başlıkta küçük). */
    val maneuverArrowPosition = Option("maneuverArrowPosition", "left")

    /** TomTom geliştirici anahtarı; boşsa TomTom kullanılmaz. */
    val tomtomKey = Option("tomtomKey", "")

    class Option(private val key: String, private val default: String) {
        private var state: MutableState<String>? = null
        var value: String
            get() = (state ?: mutableStateOf(prefs.getString(key, default) ?: default).also { state = it }).value
            set(v) {
                (state ?: mutableStateOf(v).also { state = it }).value = v
                prefs.edit().putString(key, v).apply()
            }
    }

    val defaultFuelBrands = listOf(
        "Opet", "Shell", "Petrol Ofisi", "BP", "TotalEnergies", "Aytemiz", "Lukoil",
        "Türkiye Petrolleri", "Alpet", "Kadoil", "Moil", "Sunpet", "GO",
    )
    val defaultParkingOperators = listOf("İSPARK", "İzelman", "Belpa", "Kocaeli Park")

    /** Listede görünen markalar ve seçilenler. Seçim boşsa hepsi gösterilir. */
    class Choice(private val listKey: String, private val selectedKey: String, private val defaults: List<String>) {
        private var options: MutableState<List<String>>? = null
        private var chosen: MutableState<Set<String>>? = null

        val all: List<String>
            get() = (options ?: mutableStateOf(
                prefs.getString(listKey, null)?.split("\n")?.filter { it.isNotBlank() } ?: defaults
            ).also { options = it }).value
        val selected: Set<String>
            get() = (chosen ?: mutableStateOf(prefs.getStringSet(selectedKey, emptySet()).orEmpty().toSet())
                .also { chosen = it }).value

        fun toggle(name: String) {
            val next = if (name in selected) selected - name else selected + name
            chosen!!.value = next
            prefs.edit().putStringSet(selectedKey, next).apply()
        }

        fun add(name: String) {
            val n = name.trim()
            if (n.isEmpty() || n in all) return
            options!!.value = all + n
            prefs.edit().putString(listKey, options!!.value.joinToString("\n")).apply()
            if (n !in selected) toggle(n)
        }

        /** Yer adı seçili markalardan biriyle eşleşiyor mu? Hiç seçim yoksa her yer geçer. */
        fun matches(vararg names: String?): Boolean {
            if (selected.isEmpty()) return true
            val text = normalize(names.filterNotNull().joinToString(" "))
            val words = text.split(Regex("[^\\p{L}\\p{N}]+")).toSet()
            return selected.any { brand ->
                val key = normalize(brand)
                // Kısa adlar ("GO", "BP") başka kelimelerin içinde yanlış eşleşmesin diye tam kelime aranır.
                if (key.length <= 3) key in words else text.contains(key)
            }
        }
    }

    val fuelBrands = Choice("fuelBrands", "selectedFuelBrands", defaultFuelBrands)
    val parkingOperators = Choice("parkingOperators", "selectedParkingOperators", defaultParkingOperators)

    private fun normalize(text: String): String =
        java.text.Normalizer.normalize(text.lowercase(java.util.Locale("tr", "TR")), java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{Mn}+"), "").replace('ı', 'i')

    fun init(context: Context) {
        prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
    }
}
