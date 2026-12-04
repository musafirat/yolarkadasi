package com.musafirat.yolarkadasi.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.musafirat.yolarkadasi.NavRoute
import com.musafirat.yolarkadasi.NavRoute.Turn
import com.musafirat.yolarkadasi.nav.Geo
import com.musafirat.yolarkadasi.store.Settings
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/** Manevra oku: dönüşler, çatal (doğru kol vurgulu), yoldan çıkış, döner kavşak (çıkış numarasıyla). */
@Composable
fun ManeuverGlyph(turn: Turn, exit: Int, color: Color, modifier: Modifier = Modifier) {
    val measurer = rememberTextMeasurer()
    Canvas(modifier) {
        val u = size.minDimension / 100f
        fun p(x: Float, y: Float) = Offset(x * u, y * u)
        val bold = Stroke(width = 11 * u, cap = StrokeCap.Round, join = StrokeJoin.Round)
        val faint = Stroke(width = 7 * u, cap = StrokeCap.Round, join = StrokeJoin.Round)
        val dim = color.copy(alpha = 0.35f)

        /** Ucunda üçgen olan çizgi; `control` verilirse son parça eğri olur. */
        fun DrawScope.arrow(points: List<Offset>, control: Offset? = null) {
            val to = points.last()
            val from = control ?: points[points.size - 2]
            val len = hypot(to.x - from.x, to.y - from.y).coerceAtLeast(0.001f)
            val d = Offset((to.x - from.x) / len, (to.y - from.y) / len)
            val stop = to - d * (12 * u)
            val base = to - d * (20 * u)
            val line = Path().apply {
                moveTo(points[0].x, points[0].y)
                points.drop(1).dropLast(1).forEach { lineTo(it.x, it.y) }
                if (control != null) quadraticTo(control.x, control.y, stop.x, stop.y) else lineTo(stop.x, stop.y)
            }
            drawPath(line, color, style = bold)
            val head = Path().apply {
                moveTo(to.x, to.y)
                lineTo(base.x - d.y * 15 * u, base.y + d.x * 15 * u)
                lineTo(base.x + d.y * 15 * u, base.y - d.x * 15 * u)
                close()
            }
            drawPath(head, color)
        }

        fun DrawScope.turnBy(degrees: Double) {
            // Dirsek, dönüş yönünün tersine kaydırılır; keskin dönüşte yukarı alınır ki ok sığsın.
            val r = degrees * PI / 180
            val knee = p((50 - sin(r) * 14).toFloat(), (52 - maxOf(0.0, abs(degrees) - 90) * 0.35).toFloat())
            arrow(listOf(Offset(knee.x, 94 * u), knee, Offset(knee.x + (sin(r) * 38 * u).toFloat(), knee.y - (cos(r) * 38 * u).toFloat())))
        }

        when (turn) {
            Turn.Straight -> arrow(listOf(p(50f, 94f), p(50f, 8f)))
            Turn.SlightLeft -> turnBy(-45.0)
            Turn.SlightRight -> turnBy(45.0)
            Turn.Left -> turnBy(-90.0)
            Turn.Right -> turnBy(90.0)
            Turn.SharpLeft -> turnBy(-135.0)
            Turn.SharpRight -> turnBy(135.0)
            Turn.UTurn -> {
                val line = Path().apply {
                    moveTo(66 * u, 94 * u)
                    lineTo(66 * u, 42 * u)
                    cubicTo(66 * u, 14 * u, 34 * u, 14 * u, 34 * u, 42 * u)
                    lineTo(34 * u, 58 * u)
                }
                drawPath(line, color, style = bold)
                arrow(listOf(p(34f, 50f), p(34f, 76f)))
            }
            Turn.KeepLeft, Turn.KeepRight -> {
                val s = if (turn == Turn.KeepRight) 1f else -1f
                val other = Path().apply {
                    moveTo(50 * u, 60 * u)
                    quadraticTo((50 - s * 4) * u, 36 * u, (50 - s * 28) * u, 10 * u)
                }
                drawPath(other, dim, style = faint)
                arrow(listOf(p(50f, 94f), p(50f, 60f), p(50 + s * 28, 8f)), control = p(50 + s * 4, 36f))
            }
            Turn.ExitLeft, Turn.ExitRight -> {
                val s = if (turn == Turn.ExitRight) 1f else -1f
                drawLine(dim, p(50 - s * 6, 94f), p(50 - s * 6, 6f), strokeWidth = 7 * u, cap = StrokeCap.Round)
                arrow(listOf(p(50 - s * 6, 94f), p(50 - s * 6, 66f), p(50 + s * 34, 18f)), control = p(50 - s * 4, 36f))
            }
            Turn.Roundabout -> {
                drawCircle(dim, radius = 24 * u, center = p(50f, 34f), style = faint)
                drawLine(color, p(50f, 96f), p(50f, 64f), strokeWidth = 11 * u, cap = StrokeCap.Round)
                if (exit > 0) {
                    val text = measurer.measure(exit.toString(),
                        TextStyle(color = color, fontSize = (38 * u).toSp(), fontWeight = FontWeight.Black))
                    drawText(text, topLeft = p(50f, 34f) - Offset(text.size.width / 2f, text.size.height / 2f))
                } else {
                    arrow(listOf(p(62f, 56f), p(70f, 34f)), control = p(72f, 50f))
                }
            }
            Turn.Arrive -> {
                drawCircle(color, radius = 24 * u, center = p(50f, 36f))
                drawPath(Path().apply {
                    moveTo(30 * u, 46 * u); lineTo(50 * u, 94 * u); lineTo(70 * u, 46 * u); close()
                }, color)
                drawCircle(Brand.Navy, radius = 10 * u, center = p(50f, 36f))
            }
        }
    }
}

/** Yönlendirmede haritanın üst köşesinde (ya da ortasında) duran büyük yön oku ve mesafe. */
@Composable
fun ManeuverCard(step: NavRoute.Step, distance: Double, modifier: Modifier = Modifier) {
    Surface(
        modifier = modifier
            .widthIn(min = 100.dp)
            .semantics { contentDescription = "${Geo.short(distance)} sonra ${step.instruction}" },
        color = Brand.Navy,
        contentColor = Color.White,
        shape = RoundedCornerShape(18.dp),
        shadowElevation = 6.dp,
    ) {
        Column(Modifier.padding(10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            ManeuverGlyph(step.turn, step.roundaboutExit, Brand.Cyan, Modifier.size(72.dp))
            Text(Geo.short(distance), fontSize = 20.sp, fontWeight = FontWeight.Bold)
        }
    }
}

/** Ayarlarda yön okunun yerini seçme. */
@Composable
fun ManeuverPositionPicker() {
    val options = listOf("left" to "Sol", "center" to "Orta", "right" to "Sağ", "banner" to "Başlıkta")
    Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp)) {
        Text("Kavşak yön oku")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            options.forEach { (key, title) ->
                FilterChip(
                    selected = Settings.maneuverArrowPosition.value == key,
                    onClick = { Settings.maneuverArrowPosition.value = key },
                    label = { Text(title) },
                )
            }
        }
    }
}
