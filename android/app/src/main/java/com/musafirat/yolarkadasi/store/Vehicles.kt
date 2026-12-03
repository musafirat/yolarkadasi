package com.musafirat.yolarkadasi.store

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.app.NotificationCompat
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.musafirat.yolarkadasi.R
import com.musafirat.yolarkadasi.net.Backup
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.roundToInt

enum class FuelType(val title: String, val unit: String, val defaultPrice: Double) {
    Gasoline("Benzin", "L", 45.0),
    Diesel("Dizel", "L", 46.0),
    Lpg("LPG", "L", 24.0),
    Electric("Elektrik", "kWh", 9.0),
}

data class Vehicle(
    /** iPhone ile ortak yedek için metin (eski kayıtlarda sayı). */
    val id: String,
    val name: String,
    val fuel: FuelType,
    /** 100 km'de L ya da kWh. Dolum kayıtlarından ölçülünce kendiliğinden güncellenir. */
    val consumption: Double,
    /** Kilometre sayacı; yönlendirmeli yolculuklar ve dolumlarla güncellenir. */
    val odometer: Double? = null,
    val inspection: Long? = null,
    val insurance: Long? = null,
    val kasko: Long? = null,
    val nextOilKm: Double? = null,
    val nextTireKm: Double? = null,
    val warnedOilKm: Double? = null,
    val warnedTireKm: Double? = null,
)

/** Bir yakıt / şarj dolumu. */
data class FuelEntry(
    val date: Long,
    val vehicleId: String,
    val amount: Double,
    val cost: Double,
    val odometer: Double?,
    val fullTank: Boolean,
)

data class FuelEstimate(val amount: Double, val unit: String, val cost: Double) {
    val text: String
        get() = "≈ ${"%.1f".format(Locale("tr", "TR"), amount)} $unit · ${cost.roundToInt()} ₺"
}

/** Araçlar, seçili araç, yakıt fiyatları ve dolum kaydı; rota için tahmini yakıt ve maliyet. */
object Vehicles {
    var vehicles by mutableStateOf<List<Vehicle>>(emptyList())
        private set
    var selectedId by mutableStateOf<String?>(null)
        private set
    var fuelLog by mutableStateOf<List<FuelEntry>>(emptyList())
        private set
    private var prices by mutableStateOf<Map<FuelType, Double>>(emptyMap())

    private lateinit var prefs: SharedPreferences
    private lateinit var context: Context

    val selected: Vehicle? get() = vehicles.firstOrNull { it.id == selectedId } ?: vehicles.firstOrNull()

    fun init(context: Context) {
        this.context = context.applicationContext
        prefs = context.getSharedPreferences("vehicles", Context.MODE_PRIVATE)
        vehicles = JSONArray(prefs.getString("vehicles", "[]")).objects().map { vehicleOf(it) }
        fuelLog = JSONArray(prefs.getString("fuelLog", "[]")).objects().map { fuelEntryOf(it) }
        prices = JSONObject(prefs.getString("prices", "{}")).let { o ->
            FuelType.entries.filter { o.has(it.name) }.associateWith { o.getDouble(it.name) }
        }
        selectedId = prefs.getString("selectedId", null)
            ?: prefs.getLong("selected", -1).takeIf { it >= 0 }?.toString()
        // Muayene / sigorta / kasko hatırlatması: günde bir kez kontrol (telefon yeniden başlasa da sürer).
        WorkManager.getInstance(context).enqueueUniquePeriodicWork(
            "maintenance", ExistingPeriodicWorkPolicy.KEEP,
            PeriodicWorkRequestBuilder<MaintenanceWorker>(1, TimeUnit.DAYS).build(),
        )
    }

    fun price(fuel: FuelType) = prices[fuel] ?: fuel.defaultPrice

    fun setPrice(fuel: FuelType, price: Double) {
        prices = prices + (fuel to price)
        prefs.edit().putString("prices", JSONObject(prices.mapKeys { it.key.name }).toString()).apply()
    }

    fun select(id: String) {
        selectedId = id
        prefs.edit().putString("selectedId", id).apply()
    }

    /** Yedekten gelen araçlar ve dolum kaydı (değişiklik sayılmaz). */
    fun replaceAll(vehicles: List<Vehicle>, fuelLog: List<FuelEntry>) {
        this.vehicles = vehicles
        this.fuelLog = fuelLog.sortedByDescending { it.date }
        writeVehicles()
        writeFuelLog()
    }

    fun save(vehicle: Vehicle) {
        vehicles = if (vehicles.any { it.id == vehicle.id }) vehicles.map { if (it.id == vehicle.id) vehicle else it }
        else vehicles + vehicle
        if (vehicles.size == 1) select(vehicle.id)
        persist()
    }

    fun delete(vehicle: Vehicle) {
        vehicles = vehicles.filter { it.id != vehicle.id }
        persist()
    }

    /** Seçili araçla bu mesafenin tahmini yakıtı ve maliyeti. Araç yoksa null. */
    fun estimate(meters: Double): FuelEstimate? {
        val v = selected ?: return null
        if (v.consumption <= 0) return null
        val amount = meters / 100_000 * v.consumption
        return FuelEstimate(amount, v.fuel.unit, amount * price(v.fuel))
    }

    /** Yönlendirmeli bir araç yolculuğu bitti: sayaca ekle, km bakımlarını kontrol et. */
    fun addDistance(meters: Double) {
        val v = selected ?: return
        val odometer = v.odometer ?: return
        update(checkKm(v.copy(odometer = odometer + meters / 1000)))
    }

    /** Dolum kaydeder; birim fiyatı ve (iki "depo full" arasında) gerçek tüketimi günceller. */
    fun logFuel(amount: Double, cost: Double, odometer: Double?, fullTank: Boolean) {
        var v = selected ?: return
        if (amount <= 0) return
        fuelLog = listOf(FuelEntry(System.currentTimeMillis(), v.id, amount, cost, odometer, fullTank)) + fuelLog
        if (cost > 0) setPrice(v.fuel, cost / amount)
        if (odometer != null) v = checkKm(v.copy(odometer = odometer))
        measuredConsumption(v.id)?.let { v = v.copy(consumption = (it * 10).roundToInt() / 10.0) }
        update(v)
        writeFuelLog()
    }

    private fun writeFuelLog() {
        prefs.edit().putString("fuelLog", JSONArray(fuelLog.take(300).map { jsonOf(it) }).toString()).apply()
    }

    /** Son iki "depo full" dolum arasında: harcanan yakıt / gidilen km × 100. */
    fun measuredConsumption(vehicleId: String): Double? {
        val entries = fuelLog.filter { it.vehicleId == vehicleId && it.odometer != null }.sortedBy { it.odometer }
        val full = entries.indices.filter { entries[it].fullTank }
        if (full.size < 2) return null
        val start = full[full.size - 2]
        val end = full.last()
        val km = entries[end].odometer!! - entries[start].odometer!!
        if (km <= 50) return null
        return entries.subList(start + 1, end + 1).sumOf { it.amount } / km * 100
    }

    private fun checkKm(vehicle: Vehicle): Vehicle {
        var v = vehicle
        val odometer = v.odometer ?: return v
        v.nextOilKm?.let { next ->
            if (odometer >= next - 500 && v.warnedOilKm != next) {
                v = v.copy(warnedOilKm = next)
                notify(context, "Yağ değişimi yaklaştı", "${v.name}: yağ değişimine ${kmText(next - odometer)} kaldı.")
            }
        }
        v.nextTireKm?.let { next ->
            if (odometer >= next - 500 && v.warnedTireKm != next) {
                v = v.copy(warnedTireKm = next)
                notify(context, "Lastik değişimi yaklaştı", "${v.name}: lastik değişimine ${kmText(next - odometer)} kaldı.")
            }
        }
        return v
    }

    private fun kmText(km: Double) = if (km <= 0) "0 km (zamanı geldi)" else "${km.roundToInt()} km"

    private fun update(vehicle: Vehicle) {
        vehicles = vehicles.map { if (it.id == vehicle.id) vehicle else it }
        persist()
    }

    private fun persist() {
        writeVehicles()
        Backup.changed(Backup.Section.Vehicles)
    }

    private fun writeVehicles() {
        prefs.edit().putString("vehicles", JSONArray(vehicles.map { jsonOf(it) }).toString()).apply()
    }

    /** Muayene, sigorta ve kasko: 7 gün kala ve son gün bildirim (günlük kontrolden). */
    fun checkDates(context: Context) {
        if (!::prefs.isInitialized) init(context)
        val today = startOfDay(System.currentTimeMillis())
        val warned = prefs.getStringSet("warnedDates", emptySet()).orEmpty().toMutableSet()
        val format = SimpleDateFormat("d MMM yyyy", Locale("tr", "TR"))
        for (v in vehicles) {
            listOf("Araç muayenesi" to v.inspection, "Trafik sigortası" to v.insurance, "Kasko" to v.kasko)
                .forEach { (title, date) ->
                    if (date == null) return@forEach
                    val days = ((startOfDay(date) - today) / 86_400_000L).toInt()
                    val key = "${v.id}-$title-$date-${if (days <= 0) 0 else 7}"
                    if (days in 0..7 && key !in warned) {
                        warned += key
                        notify(context, "$title: ${v.name}",
                            if (days == 0) "Bugün son gün." else "Bitişine $days gün kaldı (${format.format(Date(date))}).")
                    }
                }
        }
        prefs.edit().putStringSet("warnedDates", warned).apply()
    }

    private fun startOfDay(time: Long) = Calendar.getInstance().apply {
        timeInMillis = time
        set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    private fun notify(context: Context, title: String, text: String) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel("maintenance") == null) {
            manager.createNotificationChannel(NotificationChannel("maintenance", "Bakım hatırlatmaları", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val notification = NotificationCompat.Builder(context, "maintenance")
            .setSmallIcon(R.drawable.ic_navigation).setContentTitle(title).setContentText(text).setAutoCancel(true).build()
        try {
            manager.notify((title + text).hashCode(), notification)
        } catch (_: SecurityException) {
        }
    }

    fun jsonOf(e: FuelEntry): JSONObject = JSONObject().put("date", e.date).put("vehicleId", e.vehicleId)
        .put("amount", e.amount).put("cost", e.cost).put("odometer", e.odometer ?: JSONObject.NULL)
        .put("fullTank", e.fullTank)

    fun fuelEntryOf(o: JSONObject) = FuelEntry(o.getLong("date"), o.get("vehicleId").toString(), o.getDouble("amount"),
        o.getDouble("cost"), o.optNullableDouble("odometer"), o.optBoolean("fullTank"))

    fun jsonOf(v: Vehicle): JSONObject = JSONObject().put("id", v.id).put("name", v.name).put("fuel", v.fuel.name)
        .put("consumption", v.consumption).put("odometer", v.odometer ?: JSONObject.NULL)
        .put("inspection", v.inspection ?: JSONObject.NULL).put("insurance", v.insurance ?: JSONObject.NULL)
        .put("kasko", v.kasko ?: JSONObject.NULL).put("nextOilKm", v.nextOilKm ?: JSONObject.NULL)
        .put("nextTireKm", v.nextTireKm ?: JSONObject.NULL).put("warnedOilKm", v.warnedOilKm ?: JSONObject.NULL)
        .put("warnedTireKm", v.warnedTireKm ?: JSONObject.NULL)

    fun vehicleOf(o: JSONObject) = Vehicle(
        o.get("id").toString(), o.getString("name"),
        FuelType.entries.firstOrNull { it.name.equals(o.getString("fuel"), ignoreCase = true) } ?: FuelType.Gasoline,
        o.getDouble("consumption"),
        o.optNullableDouble("odometer"), o.optNullableLong("inspection"), o.optNullableLong("insurance"),
        o.optNullableLong("kasko"), o.optNullableDouble("nextOilKm"), o.optNullableDouble("nextTireKm"),
        o.optNullableDouble("warnedOilKm"), o.optNullableDouble("warnedTireKm"),
    )

    private fun JSONArray.objects() = (0 until length()).map { getJSONObject(it) }
    private fun JSONObject.optNullableDouble(key: String) = if (isNull(key)) null else optDouble(key)
    private fun JSONObject.optNullableLong(key: String) = if (isNull(key)) null else optLong(key)
}

class MaintenanceWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        Vehicles.checkDates(applicationContext)
        return Result.success()
    }
}
