package com.musafirat.yolarkadasi.store

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf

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

    /** Aynı yere ikinci kez gidince "sık kullanılanlara ekleyeyim mi?" sorusu. */
    val suggestFavorites = Flag("suggestFavorites", true)

    /** Araçtan inince park yerini kaydet, 200 m kala haber ver. İzin gerektirdiği için ilk açılışta sorulur. */
    val autoParking = Flag("autoParking", false)
    val parkingAsked = Flag("parkingAsked", false)

    fun init(context: Context) {
        prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
    }
}
