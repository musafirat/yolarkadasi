package com.musafirat.yolarkadasi

/** Aranan ya da seçilen bir yer. */
data class Place(
    val name: String,
    val subtitle: String,
    val latitude: Double,
    val longitude: Double,
)
