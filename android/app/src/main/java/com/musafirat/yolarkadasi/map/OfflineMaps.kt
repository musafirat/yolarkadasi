package com.musafirat.yolarkadasi.map

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.ui.lightStyleUrl
import org.json.JSONObject
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.offline.OfflineManager
import org.maplibre.android.offline.OfflineRegion
import org.maplibre.android.offline.OfflineRegionError
import org.maplibre.android.offline.OfflineRegionStatus
import org.maplibre.android.offline.OfflineTilePyramidRegionDefinition
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.tan

/**
 * Çevrimdışı harita bölgeleri ve harita önbelleği.
 *
 * - Bir kez görülen harita parçaları önbellekte kalır (300 MB'a kadar), tekrar indirilmez.
 * - İndirilen bölgeler internetsiz de görünür. 30 günden eskiyse Wi-Fi'deyken kendiliğinden yenilenir.
 */
object OfflineMaps {
    data class Region(
        val id: Long,
        val name: String,
        val downloadedAt: Long,
        val progress: Float,
        val sizeBytes: Long,
        val complete: Boolean,
        val failed: Boolean = false,
    )

    var regions by mutableStateOf<List<Region>>(emptyList())
        private set

    /** OpenFreeMap parçaları en fazla 14. yakınlaşmada; üstü bu parçalardan çizilir, yani tam ayrıntı. */
    private const val MAX_ZOOM = 14.0
    const val MAX_TILES = 60_000L
    private const val REFRESH_AFTER_MS = 30L * 24 * 60 * 60 * 1000
    private const val AMBIENT_CACHE_BYTES = 300L * 1024 * 1024

    private lateinit var context: Context
    private lateinit var manager: OfflineManager
    private val live = mutableMapOf<Long, OfflineRegion>()

    fun init(context: Context) {
        this.context = context.applicationContext
        manager = OfflineManager.getInstance(this.context)
        manager.setOfflineMapboxTileCountLimit(MAX_TILES * 4)
        manager.setMaximumAmbientCacheSize(AMBIENT_CACHE_BYTES, null)
        reload(refreshStale = true)
    }

    private fun reload(refreshStale: Boolean = false) {
        manager.listOfflineRegions(object : OfflineManager.ListOfflineRegionsCallback {
            override fun onList(offlineRegions: Array<OfflineRegion>?) {
                val list = offlineRegions.orEmpty()
                list.forEach { region ->
                    live[region.id] = region
                    upsert(infoOf(region, progress = 0f, size = 0, complete = false))
                    region.getStatus(object : OfflineRegion.OfflineRegionStatusCallback {
                        override fun onStatus(status: OfflineRegionStatus?) {
                            status?.let { update(region, it) }
                            if (refreshStale) refreshIfStale(region)
                            // Yarım kalmış indirmeyi sürdür.
                            if (status != null && !status.isComplete && !isStale(region)) {
                                observe(region)
                                region.setDownloadState(OfflineRegion.STATE_ACTIVE)
                            }
                        }
                        override fun onError(error: String?) {}
                    })
                }
            }
            override fun onError(error: String) {}
        })
    }

    /** Parça sayısı tahmini; çok büyük alanlar reddedilir. */
    fun tileCount(bounds: LatLngBounds): Long {
        var total = 0L
        for (z in 0..MAX_ZOOM.toInt()) {
            val n = 1 shl z
            fun x(lon: Double) = floor((lon + 180) / 360 * n).toLong()
            fun y(lat: Double): Long {
                val r = Math.toRadians(lat.coerceIn(-85.0, 85.0))
                return floor((1 - ln(tan(r) + 1 / cos(r)) / PI) / 2 * n).toLong()
            }
            val dx = x(bounds.longitudeEast) - x(bounds.longitudeWest) + 1
            val dy = y(bounds.latitudeSouth) - y(bounds.latitudeNorth) + 1
            total += dx * dy
        }
        return total
    }

    fun download(name: String, bounds: LatLngBounds) {
        val definition = OfflineTilePyramidRegionDefinition(
            lightStyleUrl(), bounds, 0.0, MAX_ZOOM, context.resources.displayMetrics.density,
        )
        manager.createOfflineRegion(definition, metadata(name, System.currentTimeMillis()),
            object : OfflineManager.CreateOfflineRegionCallback {
                override fun onCreate(offlineRegion: OfflineRegion) {
                    live[offlineRegion.id] = offlineRegion
                    upsert(infoOf(offlineRegion, 0f, 0, false))
                    observe(offlineRegion)
                    offlineRegion.setDownloadState(OfflineRegion.STATE_ACTIVE)
                }
                override fun onError(error: String) {}
            })
    }

    fun delete(id: Long) {
        val region = live[id] ?: return
        region.setDownloadState(OfflineRegion.STATE_INACTIVE)
        region.delete(object : OfflineRegion.OfflineRegionDeleteCallback {
            override fun onDelete() {
                live.remove(id)
                regions = regions.filter { it.id != id }
            }
            override fun onError(error: String) {}
        })
    }

    /** Elle yenileme (ya da 30 gün dolunca): parçaları eskimiş sayıp yeniden indirir. */
    fun refresh(id: Long) {
        val region = live[id] ?: return
        region.invalidate(object : OfflineRegion.OfflineRegionInvalidateCallback {
            override fun onInvalidate() {
                val name = nameOf(region)
                region.updateMetadata(metadata(name, System.currentTimeMillis()),
                    object : OfflineRegion.OfflineRegionUpdateMetadataCallback {
                        override fun onUpdate(metadata: ByteArray) {
                            observe(region)
                            region.setDownloadState(OfflineRegion.STATE_ACTIVE)
                        }
                        override fun onError(error: String) {}
                    })
            }
            override fun onError(error: String) {}
        })
    }

    private fun isStale(region: OfflineRegion) =
        System.currentTimeMillis() - downloadedAt(region) > REFRESH_AFTER_MS

    /** Mobil veriyi harcamamak için yalnızca Wi-Fi (ücretsiz ağ) varken. */
    private fun refreshIfStale(region: OfflineRegion) {
        if (isStale(region) && onUnmeteredNetwork()) refresh(region.id)
    }

    private fun onUnmeteredNetwork(): Boolean {
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return false
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
    }

    private fun observe(region: OfflineRegion) {
        region.setObserver(object : OfflineRegion.OfflineRegionObserver {
            override fun onStatusChanged(status: OfflineRegionStatus) {
                update(region, status)
                if (status.isComplete) region.setDownloadState(OfflineRegion.STATE_INACTIVE)
            }
            override fun onError(error: OfflineRegionError) {
                // Geçici ağ hataları kendiliğinden yeniden denenir; ekranda yalnızca işaretlenir.
                regions.find { it.id == region.id }?.let { upsert(it.copy(failed = true)) }
            }
            override fun mapboxTileCountLimitExceeded(limit: Long) {
                region.setDownloadState(OfflineRegion.STATE_INACTIVE)
                regions.find { it.id == region.id }?.let { upsert(it.copy(failed = true)) }
            }
        })
    }

    private fun update(region: OfflineRegion, status: OfflineRegionStatus) {
        val progress = if (status.requiredResourceCount > 0)
            status.completedResourceCount.toFloat() / status.requiredResourceCount else 0f
        upsert(infoOf(region, progress, status.completedResourceSize, status.isComplete))
    }

    private fun upsert(info: Region) {
        regions = (regions.filter { it.id != info.id } + info).sortedBy { it.name }
    }

    private fun infoOf(region: OfflineRegion, progress: Float, size: Long, complete: Boolean) =
        Region(region.id, nameOf(region), downloadedAt(region), progress, size, complete)

    private fun metadata(name: String, time: Long): ByteArray =
        JSONObject().put("name", name).put("downloadedAt", time).toString().toByteArray()

    private fun json(region: OfflineRegion) = runCatching { JSONObject(String(region.metadata)) }.getOrNull()
    private fun nameOf(region: OfflineRegion) = json(region)?.optString("name").orEmpty().ifBlank { "Bölge" }
    private fun downloadedAt(region: OfflineRegion) = json(region)?.optLong("downloadedAt") ?: 0L
}
