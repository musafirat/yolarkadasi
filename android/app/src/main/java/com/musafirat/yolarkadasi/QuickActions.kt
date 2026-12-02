package com.musafirat.yolarkadasi

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import com.musafirat.yolarkadasi.parking.ParkingStore
import com.musafirat.yolarkadasi.store.Favorites

/**
 * Tek dokunuşla yola çıkış: ana ekran aracı (widget) ve uygulama simgesine basılı tutunca çıkan kısayollar.
 * Hepsi MainActivity'yi "eve / işe / araca git" isteğiyle açar.
 */
object QuickActions {
    const val EXTRA_GO = "go"
    const val HOME = "home"
    const val WORK = "work"
    const val CAR = "car"

    /** İstenen hedef; konum hazır olunca ekran rotayı başlatır. */
    var pending by mutableStateOf<String?>(null)

    fun intent(context: Context, target: String) = Intent(context, MainActivity::class.java)
        .setAction("go.$target")
        .putExtra(EXTRA_GO, target)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)

    fun resolve(target: String): Pair<Place, Boolean>? = when (target) {
        HOME -> Favorites.home?.let { it to false }
        WORK -> Favorites.work?.let { it to false }
        CAR -> ParkingStore.parkedCar?.let { Place("Aracın", "", it.latitude, it.longitude) to true }
        else -> null
    }

    /** Uygulama simgesine basılı tutunca: Eve git / İşe git / Aracıma git. */
    fun updateShortcuts(context: Context) {
        val shortcuts = listOfNotNull(
            Favorites.home?.let { shortcut(context, HOME, "Eve git") },
            Favorites.work?.let { shortcut(context, WORK, "İşe git") },
            ParkingStore.parkedCar?.let { shortcut(context, CAR, "Aracıma git") },
        )
        runCatching { ShortcutManagerCompat.setDynamicShortcuts(context, shortcuts) }
        QuickWidget.refresh(context)
    }

    private fun shortcut(context: Context, id: String, label: String) =
        ShortcutInfoCompat.Builder(context, id)
            .setShortLabel(label)
            .setIcon(IconCompat.createWithResource(context, R.mipmap.ic_launcher))
            .setIntent(intent(context, id))
            .build()
}

/** Ana ekran aracı: Ev, İş, Aracım düğmeleri. */
class QuickWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { manager.updateAppWidget(it, views(context)) }
    }

    companion object {
        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, QuickWidget::class.java))
            if (ids.isNotEmpty()) ids.forEach { manager.updateAppWidget(it, views(context)) }
        }

        private fun views(context: Context) = RemoteViews(context.packageName, R.layout.widget_quick).apply {
            fun bind(viewId: Int, target: String, code: Int) = setOnClickPendingIntent(
                viewId,
                PendingIntent.getActivity(context, code, QuickActions.intent(context, target),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
            )
            bind(R.id.widget_home, QuickActions.HOME, 31)
            bind(R.id.widget_work, QuickActions.WORK, 32)
            bind(R.id.widget_car, QuickActions.CAR, 33)
        }
    }
}
