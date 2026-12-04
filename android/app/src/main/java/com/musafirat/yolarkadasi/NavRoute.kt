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
    /** Her adımın başladığı noktanın rota çizgisindeki sırası. */
    val stepPointIndices: List<Int> by lazy {
        var searchFrom = 0
        steps.map { step ->
            var best = searchFrom
            var bestDistance = Double.MAX_VALUE
            for (i in searchFrom until points.size) {
                val d = com.musafirat.yolarkadasi.nav.Geo.distance(step.latitude, step.longitude, points[i].first, points[i].second)
                if (d < bestDistance) { best = i; bestDistance = d }
                if (d < 1) break
            }
            searchFrom = best
            best
        }
    }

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
