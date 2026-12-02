# Yol Arkadaşı – Android

iOS uygulamasının Android (Kotlin + Jetpack Compose) sürümü. API anahtarı ve ücret gerektirmez.

| iOS | Android |
| --- | --- |
| MapKit harita | MapLibre + OpenFreeMap (OpenStreetMap) |
| Apple Haritalar araması | Photon (OpenStreetMap) |
| MKDirections rota | Valhalla (FOSSGIS sunucusu), Türkçe talimatlar |
| AVSpeechSynthesizer | Android TextToSpeech (Türkçe) |
| CarPlay | Android Auto (harita, yönlendirme, hedefler, arama) |
| Harita önbelleği | Menü > Çevrimdışı haritalar: bölge indir, 30 günde bir Wi-Fi'de yenilenir |

## Kurulum
1. GitHub'da **Releases** sayfasından en son `YolArkadasi-android-v….apk` dosyasını telefona indir.
2. Dosyaya dokun. İlk seferde "Bilinmeyen uygulamaları yükle" izni istenir; tarayıcına bu izni ver.
3. Konum ve bildirim izinlerini ver.

Yeni sürümler eskisinin üstüne kurulur (aynı imza anahtarı). Anahtar kişisel kullanım için depoda durur.

Sesli yönlendirme için telefonda Türkçe ses paketi olmalı: Ayarlar > Sistem > Diller > Metin okuma çıkışı.

## Android Auto
Uygulama Play Store'dan gelmediği için Android Auto'da bir kez izin vermek gerekir:
1. Telefonda Android Auto ayarlarını aç, en alttaki **Sürüm** satırına 10 kez dokun (geliştirici modu).
2. Sağ üst menü > **Geliştirici ayarları** > **Bilinmeyen kaynaklar**'ı aç.
3. Telefonu araca bağla; Yol Arkadaşı uygulama listesinde görünür.

## Derleme
`main` dalına Android değişikliği girince GitHub Actions APK'yı derler ve yeni bir Release'e ekler.
Yerelde: `cd android && ./gradlew assembleRelease` (Android SDK gerekir).
