package com.musafirat.yolarkadasi.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.musafirat.yolarkadasi.nav.NavigationManager
import com.musafirat.yolarkadasi.nav.NightMode
import com.musafirat.yolarkadasi.store.Settings
import kotlinx.coroutines.delay
import androidx.compose.ui.graphics.Color

/** Logo renkleri: koyu mavi ana renk, camgöbeği rota çizgisi, bronz vurgu. */
object Brand {
    val Blue = Color(0xFF1F6E95)
    val Cyan = Color(0xFF2EC5F0)
    val Bronze = Color(0xFFB07A4F)
    val Navy = Color(0xFF123A52)
}

/** Otomatik gece modu açıksa gün batımına göre, değilse telefonun ayarına göre koyu tema. */
@Composable
fun isNight(): Boolean {
    val system = isSystemInDarkTheme()
    var minute by remember { mutableLongStateOf(System.currentTimeMillis() / 60_000) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(60_000)
            minute = System.currentTimeMillis() / 60_000
        }
    }
    if (!Settings.autoNightMode.value) return system
    // Konum her güncellendiğinde değil, dakikada bir hesapla.
    val here = NavigationManager.location ?: return system
    return remember(minute, (here.latitude * 10).toInt(), (here.longitude * 10).toInt()) {
        NightMode.isDark(here.latitude, here.longitude)
    }
}

@Composable
fun YolTheme(content: @Composable () -> Unit) {
    val colors = if (isNight()) {
        darkColorScheme(primary = Brand.Cyan, secondary = Brand.Bronze, tertiary = Brand.Blue)
    } else {
        lightColorScheme(primary = Brand.Blue, secondary = Brand.Bronze, tertiary = Brand.Cyan)
    }
    MaterialTheme(colorScheme = colors, content = content)
}
