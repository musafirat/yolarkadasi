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
    ) {
        val turn: Turn
            get() = when (type) {
                9, 10, 11, 18, 20, 23 -> Turn.Right
                14, 15, 16, 19, 21, 24 -> Turn.Left
                12, 13 -> Turn.UTurn
                4, 5, 6 -> Turn.Arrive
                26, 27 -> Turn.Roundabout
                else -> Turn.Straight
            }
    }

    enum class Turn { Straight, Left, Right, UTurn, Roundabout, Arrive }
}
