# Yol Arkadaşı

Kişisel kullanım için iOS navigasyon uygulaması. SwiftUI + MapKit, API anahtarı gerektirmez.

## Şu an yapabildikleri
- Haritada konumunu gösterir
- Hedef arama (Apple Haritalar araması)
- Araç rotası hesaplar, mesafe ve süreyi gösterir
- Adım adım Türkçe sesli yönlendirme (arka planda da çalışır)
- Rotadan çıkınca rotayı yeniden hesaplar
- CarPlay: harita, hedef arama, rota önizleme ve yönlendirme

Yönlendirme cümlelerini Apple Haritalar telefonun diline göre verir; Türkçe okunması için iPhone dili Türkçe olmalı.

## Çalıştırma
1. `YolArkadasi.xcodeproj` dosyasını Xcode 16 veya üstüyle aç.
2. Target > Signing & Capabilities altında kendi Apple ID'ni (Team) seç.
3. iPhone'unu bağlayıp Run'a bas. Simülatörde konumu Features > Location menüsünden verebilirsin.

Gereksinim: iOS 17+.

## CarPlay
CarPlay navigasyon uygulamaları Apple'ın `com.apple.developer.carplay-maps` iznini gerektirir. Bu izin ücretli geliştirici hesabıyla
[Apple'a başvurularak](https://developer.apple.com/contact/carplay/) alınır. Proje bu izni şimdilik yalnızca simülatörde kullanır,
böylece telefona kurulum etkilenmez.

Simülatörde denemek için: uygulamayı simülatörde çalıştır, sonra simülatör menüsünden I/O > External Displays > CarPlay.

Apple izni verince `Config/YolArkadasi.entitlements` dosyasını cihaz derlemesine de ekle (Build Settings > Code Signing Entitlements).
