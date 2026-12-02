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
) {
    data class Step(
        val instruction: String,
        val distance: Double,
        val latitude: Double,
        val longitude: Double,
    )
}
