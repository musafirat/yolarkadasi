# Yol Arkadaşı

Kişisel kullanım için iOS navigasyon uygulaması. SwiftUI + MapKit, API anahtarı gerektirmez.

## Şu an yapabildikleri
- Haritada konumunu gösterir
- Hedef arama (Apple Haritalar araması)
- Araç rotası hesaplar, mesafe ve süreyi gösterir
- Adım adım Türkçe sesli yönlendirme (arka planda da çalışır)
- Rotadan çıkınca rotayı yeniden hesaplar
- CarPlay: harita, hedef arama, rota önizleme ve yönlendirme
- Araç ve yürüyüş rotası
- Otomatik park hatırlatması: araçtan inip yürümeye başlayınca (ya da CarPlay kopunca) park yerini kaydeder, fotoğraf çekmeni önerir, araca 200 m kalınca haber verir

Yönlendirme cümlelerini Apple Haritalar telefonun diline göre verir; Türkçe okunması için iPhone dili Türkçe olmalı.

## Çalıştırma
1. `YolArkadasi.xcodeproj` dosyasını Xcode 16 veya üstüyle aç.
2. Target > Signing & Capabilities altında kendi Apple ID'ni (Team) seç.
3. iPhone'unu bağlayıp Run'a bas. Simülatörde konumu Features > Location menüsünden verebilirsin.

Gereksinim: iOS 17+.

## Park hatırlatması için izinler
Konum iznini **Her Zaman** olarak ver (uygulama kapalıyken de park yerini algılayabilsin), Hareket ve Fitness'a ve bildirimlere izin ver.

## CarPlay
CarPlay navigasyon uygulamaları Apple'ın `com.apple.developer.carplay-maps` iznini gerektirir. Bu izin ücretli geliştirici hesabıyla
[Apple'a başvurularak](https://developer.apple.com/contact/carplay/) alınır. Proje bu izni şimdilik yalnızca simülatörde kullanır,
böylece telefona kurulum etkilenmez.

Simülatörde denemek için: uygulamayı simülatörde çalıştır, sonra simülatör menüsünden I/O > External Displays > CarPlay.

Apple izni verince `Config/YolArkadasi.entitlements` dosyasını cihaz derlemesine de ekle (Build Settings > Code Signing Entitlements).
