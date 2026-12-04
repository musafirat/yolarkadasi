package com.musafirat.yolarkadasi.nav

import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

object Geo {
    private const val METERS_PER_DEGREE = 111_320.0

    /** Kısa mesafeler için yeterince doğru, hızlı düz-yüzey yaklaşımı (metre). */
    fun distance(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val x = (lon2 - lon1) * cos(Math.toRadians((lat1 + lat2) / 2)) * METERS_PER_DEGREE
        val y = (lat2 - lat1) * METERS_PER_DEGREE
        return sqrt(x * x + y * y)
    }

    /** Noktanın çizgiye en kısa uzaklığı (metre). */
    fun distanceToPolyline(lat: Double, lon: Double, points: List<Pair<Double, Double>>): Double {
        if (points.size < 2) return 0.0
        val k = cos(Math.toRadians(lat)) * METERS_PER_DEGREE
        var best = Double.MAX_VALUE
        for (i in 0 until points.size - 1) {
            val ax = (points[i].second - lon) * k
            val ay = (points[i].first - lat) * METERS_PER_DEGREE
            val bx = (points[i + 1].second - lon) * k
            val by = (points[i + 1].first - lat) * METERS_PER_DEGREE
            val dx = bx - ax
            val dy = by - ay
            val lengthSquared = dx * dx + dy * dy
            val t = if (lengthSquared > 0) min(max(-(ax * dx + ay * dy) / lengthSquared, 0.0), 1.0) else 0.0
            val px = ax + t * dx
            val py = ay + t * dy
            best = min(best, sqrt(px * px + py * py))
        }
        return best
    }

    /**
     * Noktanın çizginin hangi parçası (i → i+1) üstünde olduğu. `from` parçasından ileriye bakılır,
     * `tolerance` metreden yakın ilk parça grubunun en yakını seçilir; böylece rota kendine yaklaşsa da geri atlamaz.
     */
    fun segmentNear(lat: Double, lon: Double, points: List<Pair<Double, Double>>, from: Int, tolerance: Double): Int? {
        val k = cos(Math.toRadians(lat)) * METERS_PER_DEGREE
        var best: Int? = null
        var bestDistance = Double.MAX_VALUE
        for (i in max(0, from) until points.size - 1) {
            val ax = (points[i].second - lon) * k
            val ay = (points[i].first - lat) * METERS_PER_DEGREE
            val dx = (points[i + 1].second - lon) * k - ax
            val dy = (points[i + 1].first - lat) * METERS_PER_DEGREE - ay
            val lengthSquared = dx * dx + dy * dy
            val t = if (lengthSquared > 0) min(max(-(ax * dx + ay * dy) / lengthSquared, 0.0), 1.0) else 0.0
            val px = ax + t * dx
            val py = ay + t * dy
            val d = sqrt(px * px + py * py)
            if (d <= tolerance) {
                if (d < bestDistance) { best = i; bestDistance = d }
            } else if (best != null) {
                break
            }
        }
        return best
    }

    /** Çizgiden örnek noktalar: aralarında yaklaşık `spacing` metre, en fazla `limit` tane. */
    fun samplePoints(points: List<Pair<Double, Double>>, spacing: Double, limit: Int): List<Pair<Double, Double>> {
        val result = mutableListOf<Pair<Double, Double>>()
        var last: Pair<Double, Double>? = null
        for (p in points) {
            if (last == null || distance(last.first, last.second, p.first, p.second) >= spacing) {
                result += p
                last = p
            }
        }
        if (result.size <= limit) return result
        val step = result.size.toDouble() / limit
        return (0 until limit).map { result[(it * step).toInt()] }
    }

    /** Çizgi üzerinde noktaya en yakın köşenin sırası (rotada ne kadar ilerlendiğini bulmak için). */
    fun nearestIndex(lat: Double, lon: Double, points: List<Pair<Double, Double>>): Int =
        points.indices.minByOrNull { distance(lat, lon, points[it].first, points[it].second) } ?: 0

    /** Sesli okuma için: "300 metre", "1,5 kilometre". */
    fun spoken(meters: Double): String {
        if (meters >= 1000) {
            val km = (meters / 100).roundToInt() / 10.0
            val text = if (km % 1.0 == 0.0) km.toInt().toString() else km.toString().replace('.', ',')
            return "$text kilometre"
        }
        return "${max(10, ((meters / 10).roundToInt() * 10))} metre"
    }

    /** Ekranda kısa gösterim: "300 m", "1,5 km". */
    fun short(meters: Double): String {
        if (meters >= 1000) {
            val km = (meters / 100).roundToInt() / 10.0
            return (if (km >= 100) km.roundToInt().toString() else km.toString().replace('.', ',')) + " km"
        }
        return "${max(0, ((meters / 10).roundToInt() * 10))} m"
    }

    /** "1 sa 25 dk", "12 dk". */
    fun duration(seconds: Double): String {
        val minutes = (seconds / 60).roundToInt().coerceAtLeast(1)
        return if (minutes >= 60) "${minutes / 60} sa ${minutes % 60} dk" else "$minutes dk"
    }
}
