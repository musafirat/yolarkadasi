package com.musafirat.yolarkadasi.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.DirectionsCar
import androidx.compose.material.icons.filled.LocalGasStation
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.musafirat.yolarkadasi.store.FuelType
import com.musafirat.yolarkadasi.store.Vehicle
import com.musafirat.yolarkadasi.store.Vehicles
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

private val dayFormat get() = SimpleDateFormat("dd.MM.yyyy", Locale("tr", "TR")).apply { isLenient = false }
private fun num(text: String) = text.replace(',', '.').trim().toDoubleOrNull()
private fun numText(value: Double?) = value?.let { if (it % 1.0 == 0.0) it.toLong().toString() else it.toString().replace('.', ',') }.orEmpty()

@Composable
fun VehiclesScreen(onBack: () -> Unit) {
    var editing by remember { mutableStateOf<Vehicle?>(null) }
    var logging by remember { mutableStateOf(false) }
    Page("Araçlarım ve yakıt", onBack) {
        Column(Modifier.verticalScroll(rememberScrollState())) {
            Text(
                "Seçili araçla rota önizlemesinde tahmini yakıt ve tutar görünür. Dolumları kaydedersen gerçek " +
                    "tüketimin hesaplanır; kilometre, muayene, sigorta ve bakım için hatırlatma gelir.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
            Vehicles.vehicles.forEach { v ->
                Row(
                    Modifier.fillMaxWidth().clickable { Vehicles.select(v.id) }.padding(start = 8.dp, end = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    RadioButton(selected = Vehicles.selected?.id == v.id, onClick = { Vehicles.select(v.id) })
                    Column(Modifier.weight(1f)) {
                        Text(v.name, fontWeight = FontWeight.SemiBold)
                        Text(
                            "${v.fuel.title} · ${numText(v.consumption)} ${v.fuel.unit}/100 km" +
                                (v.odometer?.let { " · ${it.roundToInt()} km" } ?: ""),
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    TextButton(onClick = { editing = v }) { Text("Düzenle") }
                }
                HorizontalDivider()
            }
            Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = {
                    editing = Vehicle(java.util.UUID.randomUUID().toString().uppercase(), "", FuelType.Gasoline, 7.0)
                }) { Icon(Icons.Filled.Add, null); Spacer(Modifier.width(6.dp)); Text("Araç ekle") }
                if (Vehicles.selected != null) {
                    Button(onClick = { logging = true }) {
                        Icon(Icons.Filled.LocalGasStation, null); Spacer(Modifier.width(6.dp)); Text("Dolum kaydet")
                    }
                }
            }
            SectionTitle("Yakıt fiyatları (₺)")
            FuelType.entries.forEach { fuel ->
                var text by remember(fuel) { mutableStateOf(numText(Vehicles.price(fuel))) }
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it; num(it)?.let { p -> if (p > 0) Vehicles.setPrice(fuel, p) } },
                    label = { Text("${fuel.title} (₺/${fuel.unit})") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 4.dp),
                )
            }
            val log = Vehicles.selected?.let { s -> Vehicles.fuelLog.filter { it.vehicleId == s.id } }.orEmpty()
            if (log.isNotEmpty()) {
                SectionTitle("Dolumlar")
                log.take(20).forEach { e ->
                    Text(
                        "${dayFormat.format(Date(e.date))} · ${numText(e.amount)} ${Vehicles.selected?.fuel?.unit} · " +
                            "${e.cost.roundToInt()} ₺" + (e.odometer?.let { " · ${it.roundToInt()} km" } ?: "") +
                            if (e.fullTank) " · full" else "",
                        modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp),
                    )
                }
            }
        }
    }
    editing?.let { VehicleDialog(it, onDismiss = { editing = null }) }
    if (logging) FuelLogDialog(onDismiss = { logging = false })
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun VehicleDialog(vehicle: Vehicle, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(vehicle.name) }
    var fuel by remember { mutableStateOf(vehicle.fuel) }
    var consumption by remember { mutableStateOf(numText(vehicle.consumption)) }
    var odometer by remember { mutableStateOf(numText(vehicle.odometer)) }
    var inspection by remember { mutableStateOf(vehicle.inspection?.let { dayFormat.format(Date(it)) }.orEmpty()) }
    var insurance by remember { mutableStateOf(vehicle.insurance?.let { dayFormat.format(Date(it)) }.orEmpty()) }
    var kasko by remember { mutableStateOf(vehicle.kasko?.let { dayFormat.format(Date(it)) }.orEmpty()) }
    var oil by remember { mutableStateOf(numText(vehicle.nextOilKm)) }
    var tire by remember { mutableStateOf(numText(vehicle.nextTireKm)) }
    val exists = Vehicles.vehicles.any { it.id == vehicle.id }
    fun date(text: String) = text.trim().takeIf { it.isNotEmpty() }?.let { runCatching { dayFormat.parse(it)?.time }.getOrNull() }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (exists) "Aracı düzenle" else "Araç ekle") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                Field(name, { name = it }, "Ad (ör. Egea)")
                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    FuelType.entries.forEach { f ->
                        FilterChip(selected = fuel == f, onClick = { fuel = f }, label = { Text(f.title) })
                    }
                }
                Field(consumption, { consumption = it }, "Tüketim (${fuel.unit}/100 km)", number = true)
                Field(odometer, { odometer = it }, "Kilometre sayacı", number = true)
                Text("Hatırlatmalar (isteğe bağlı, gg.aa.yyyy)", style = MaterialTheme.typography.labelLarge,
                    modifier = Modifier.padding(top = 8.dp))
                Field(inspection, { inspection = it }, "Muayene bitişi")
                Field(insurance, { insurance = it }, "Trafik sigortası bitişi")
                Field(kasko, { kasko = it }, "Kasko bitişi")
                Field(oil, { oil = it }, "Sonraki yağ değişimi (km)", number = true)
                Field(tire, { tire = it }, "Sonraki lastik değişimi (km)", number = true)
            }
        },
        confirmButton = {
            TextButton(
                enabled = name.isNotBlank() && (num(consumption) ?: 0.0) > 0,
                onClick = {
                    val newOil = num(oil)
                    val newTire = num(tire)
                    Vehicles.save(
                        vehicle.copy(
                            name = name.trim(), fuel = fuel, consumption = num(consumption) ?: vehicle.consumption,
                            odometer = num(odometer), inspection = date(inspection), insurance = date(insurance),
                            kasko = date(kasko), nextOilKm = newOil, nextTireKm = newTire,
                            warnedOilKm = vehicle.warnedOilKm.takeIf { it == newOil },
                            warnedTireKm = vehicle.warnedTireKm.takeIf { it == newTire },
                        )
                    )
                    onDismiss()
                },
            ) { Text("Kaydet") }
        },
        dismissButton = {
            Row {
                if (exists) IconButton(onClick = { Vehicles.delete(vehicle); onDismiss() }) { Icon(Icons.Filled.Delete, "Sil") }
                TextButton(onClick = onDismiss) { Text("Vazgeç") }
            }
        },
    )
}

/** "Ne kadar aldın?": dolum kaydı. */
@Composable
fun FuelLogDialog(onDismiss: () -> Unit) {
    val vehicle = Vehicles.selected
    var amount by remember { mutableStateOf("") }
    var cost by remember { mutableStateOf("") }
    var odometer by remember { mutableStateOf(vehicle?.odometer?.roundToInt()?.toString().orEmpty()) }
    var full by remember { mutableStateOf(true) }
    AlertDialog(
        onDismissRequest = onDismiss,
        icon = { Icon(Icons.Filled.DirectionsCar, null) },
        title = { Text("Ne kadar aldın?") },
        text = {
            if (vehicle == null) {
                Text("Önce Menü > Araçlarım ve yakıt bölümünden bir araç ekle.")
            } else {
                Column {
                    Field(amount, { amount = it }, "Miktar (${vehicle.fuel.unit})", number = true)
                    Field(cost, { cost = it }, "Ödenen (₺)", number = true)
                    Field(odometer, { odometer = it }, "Kilometre sayacı", number = true)
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.clickable { full = !full }) {
                        Checkbox(checked = full, onCheckedChange = { full = it })
                        Text("Depo full")
                    }
                    Text("Kilometreyi ve depo full'ü girersen gerçek tüketimin hesaplanır.",
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        },
        confirmButton = {
            TextButton(enabled = vehicle != null && (num(amount) ?: 0.0) > 0, onClick = {
                Vehicles.logFuel(num(amount) ?: 0.0, num(cost) ?: 0.0, num(odometer), full)
                onDismiss()
            }) { Text("Kaydet") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Geç") } },
    )
}

@Composable
private fun Field(value: String, onChange: (String) -> Unit, label: String, number: Boolean = false) {
    OutlinedTextField(
        value = value, onValueChange = onChange, label = { Text(label) }, singleLine = true,
        keyboardOptions = if (number) KeyboardOptions(keyboardType = KeyboardType.Decimal) else KeyboardOptions.Default,
        modifier = Modifier.fillMaxWidth().padding(vertical = 2.dp),
    )
}
