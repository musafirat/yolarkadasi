package com.musafirat.yolarkadasi.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

/** Logo renkleri: koyu mavi ana renk, camgöbeği rota çizgisi, bronz vurgu. */
object Brand {
    val Blue = Color(0xFF1F6E95)
    val Cyan = Color(0xFF2EC5F0)
    val Bronze = Color(0xFFB07A4F)
    val Navy = Color(0xFF123A52)
}

@Composable
fun YolTheme(content: @Composable () -> Unit) {
    val colors = if (isSystemInDarkTheme()) {
        darkColorScheme(primary = Brand.Cyan, secondary = Brand.Bronze, tertiary = Brand.Blue)
    } else {
        lightColorScheme(primary = Brand.Blue, secondary = Brand.Bronze, tertiary = Brand.Cyan)
    }
    MaterialTheme(colorScheme = colors, content = content)
}
