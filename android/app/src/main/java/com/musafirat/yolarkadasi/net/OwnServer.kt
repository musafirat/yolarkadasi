package com.musafirat.yolarkadasi.net

import com.musafirat.yolarkadasi.store.Settings

/** Kullanıcının kendi sunucusu (server/README.md). Adres Canlı konum ile ortak. */
object OwnServer {
    /** Ayarlarda harita sunucusu açık ve adres yazılmışsa sunucu kökü, değilse null. */
    val base: String?
        get() = LiveShare.serverUrl.trim().trimEnd('/')
            .takeIf { Settings.ownMapServer.value && it.startsWith("http") }
}
