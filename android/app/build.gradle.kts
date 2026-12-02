plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.musafirat.yolarkadasi"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.musafirat.yolarkadasi"
        minSdk = 26
        targetSdk = 35
        // CI her derlemede numarayı artırır; telefondaki uygulama üstüne güncellenir.
        versionCode = (System.getenv("GITHUB_RUN_NUMBER") ?: "1").toInt()
        versionName = "1.0.$versionCode"
        // Telefonlar ARM işlemcili; emülatör (x86) kütüphaneleri APK'yı boşuna büyütür.
        ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") }
    }

    signingConfigs {
        // Kişisel kullanım: sabit anahtar, böylece her yeni APK eskisinin üstüne kurulur.
        create("release") {
            storeFile = file("yolarkadasi.keystore")
            storePassword = "yolarkadasi"
            keyAlias = "yolarkadasi"
            keyPassword = "yolarkadasi"
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
    buildFeatures {
        compose = true
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.12.01"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("org.maplibre.gl:android-sdk:11.5.2")
    // Yalnızca park algılama için: hareket algılama ve 200 m bölgesi (pil dostu).
    implementation("com.google.android.gms:play-services-location:21.3.0")
    implementation("androidx.work:work-runtime-ktx:2.9.1")
    // Android Auto
    implementation("androidx.car.app:app:1.4.0")
}
