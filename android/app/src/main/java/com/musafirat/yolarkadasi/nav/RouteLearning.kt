package com.musafirat.yolarkadasi.nav

/** Sürülen yolları karşılaştırma hesapları (iOS'taki RouteLearning'in karşılığı). Noktalar (enlem, boylam). */
object RouteLearning {
    /** İki yolculuk "aynı yol" sayılırken noktaların yola en fazla bu kadar uzak olabileceği (metre). */
    private const val TOLERANCE = 100.0

    /** `a`'nın noktalarının ne kadarı `b` çizgisine yakın (0…1). */
    fun overlap(a: List<Pair<Double, Double>>, b: List<Pair<Double, Double>>): Double {
        if (a.isEmpty()) return 0.0
        return a.count { Geo.distanceToPolyline(it.first, it.second, b) <= TOLERANCE }.toDouble() / a.size
    }

    /** İki yol neredeyse tamamen üst üste mi (iki yönden de bakılır, biri ötekinin bir parçası olmasın). */
    fun isSame(a: List<Pair<Double, Double>>, b: List<Pair<Double, Double>>, minimum: Double = 0.85): Boolean =
        overlap(a, b) >= minimum && overlap(b, a) >= minimum

    /** Aynı yoldan en az `minCount` kez gidilmişse o gruptaki en yeni yolculuğun sırası. `tracks` yeniden eskiye. */
    fun habitual(tracks: List<List<Pair<Double, Double>>>, minCount: Int = 2): Int? {
        var best: Int? = null
        var bestCount = 0
        for (i in tracks.indices) {
            val count = 1 + tracks.indices.count { it != i && isSame(tracks[i], tracks[it]) }
            if (count >= minCount && count > bestCount) {
                best = i
                bestCount = count
            }
        }
        return best
    }

    /**
     * `track`'in `route`'tan ayrıldığı her bölümde rotadan en uzak noktanın sırası (yol boyunca sıralı).
     * Bu noktalardan geçmeye zorlanan rota, sürülen yolu izler. Tek noktalık sapmalar GPS hatası sayılır.
     */
    fun detours(
        track: List<Pair<Double, Double>>,
        route: List<Pair<Double, Double>>,
        threshold: Double = 150.0,
        limit: Int = 4,
    ): List<Int> {
        val stretches = mutableListOf<Pair<Int, Int>>() // (zirve, uzunluk)
        var peak = -1
        var peakDistance = 0.0
        var length = 0
        fun close() {
            if (peak >= 0 && length >= 2) stretches += peak to length
            peak = -1
            peakDistance = 0.0
            length = 0
        }
        track.forEachIndexed { i, p ->
            val d = Geo.distanceToPolyline(p.first, p.second, route)
            if (d > threshold) {
                length++
                if (d > peakDistance) {
                    peak = i
                    peakDistance = d
                }
            } else {
                close()
            }
        }
        close()
        return stretches.sortedByDescending { it.second }.take(limit).map { it.first }.sorted()
    }
}
