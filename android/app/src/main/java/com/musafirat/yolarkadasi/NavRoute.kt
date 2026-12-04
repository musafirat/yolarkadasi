package com.musafirat.yolarkadasi

/**
 * Uygulamanın kendi rota modeli.
 *
 * Her adımın talimatı, o adımın başındaki manevrayı anlatır; `distance` o adımın uzunluğudur (metre).
 */
data class NavRoute(
    /** Metre. */
    val distance: Double,
    /** Saniye. */
    val duration: Double,
    val isWalking: Boolean,
    val steps: List<Step>,
    /** Rota çizgisi: (enlem, boylam) çiftleri. */
    val points: List<Pair<Double, Double>>,
    /** Özel adı olan rotalar için ("Tercih ettiğiniz rota"). */
    val name: String? = null,
) {
    data class Step(
        val instruction: String,
        val distance: Double,
        val latitude: Double,
        val longitude: Double,
        /** Valhalla manevra türü (sağa, sola, varış…); ok simgesi için. */
        val type: Int = 0,
        /** Döner kavşakta kaçıncı çıkış; bilinmiyorsa 0. */
        val roundaboutExit: Int = 0,
    ) {
        val turn: Turn
            get() = when (type) {
                9 -> Turn.SlightRight
                10 -> Turn.Right
                11 -> Turn.SharpRight
                16 -> Turn.SlightLeft
                15 -> Turn.Left
                14 -> Turn.SharpLeft
                12, 13 -> Turn.UTurn
                18, 20 -> Turn.ExitRight
                19, 21 -> Turn.ExitLeft
                23 -> Turn.KeepRight
                24 -> Turn.KeepLeft
                4, 5, 6 -> Turn.Arrive
                26 -> Turn.Roundabout
                else -> Turn.Straight
            }
    }

    /** Ok simgesi türü. Keep = çatalda o kolda kal; Exit = yoldan (bağlantı yoluna) çık. */
    enum class Turn {
        Straight, SlightLeft, SlightRight, Left, Right, SharpLeft, SharpRight, UTurn,
        KeepLeft, KeepRight, ExitLeft, ExitRight, Roundabout, Arrive,
    }
}
