# Canlı konum aktarıcısı

İki (en çok 8) cihazın aynı eşleşme koduyla birbirinin konumunu görmesini sağlayan küçük sunucu.
Bağımlılığı yok, veriyi yalnızca bellekte tutar, 7 gün hiç güncellenmeyen ya da süresi dolan paylaşımı siler.

## Docker ile kurulum (HTTPS dahil)
Gerekenler: Docker, sunucuya yönlenmiş bir alan adı (DNS A kaydı), açık 80 ve 443 portları.

```sh
cd server
cp .env.example .env      # ALAN_ADI ve TOKEN değerlerini düzenle
docker compose up -d
curl https://ALAN_ADI/health   # "ok" dönmeli
```

Caddy sertifikayı Let's Encrypt'ten kendisi alır ve yeniler.

## Traefik ile kurulum (80/443 zaten Traefik'te ise)
Caddy dışarıya port açmaz; Traefik `ALAN_ADI`'na gelen istekleri ona yollar, HTTPS sertifikasını Traefik alır.
Yeni port açmaya gerek yok.

1. DNS: `ALAN_ADI` için sunucunun IP'sine A kaydı (ör. `yol.alanadin.com`).
2. Traefik'in ağını, giriş noktasını ve sertifika çözücüsünü öğren:
   ```sh
   docker network ls                                   # Traefik'in bağlı olduğu ağ (ör. traefik, proxy, web)
   docker inspect traefik --format '{{json .Args}}'    # --entrypoints.XXX.address=:443 ve --certificatesresolvers.YYY
   ```
   (Ayarlar `traefik.yml` dosyasındaysa: `entryPoints` altındaki 443 olanın adı ve `certificatesResolvers` adı.)
3. `.env` içinde `COMPOSE_FILE`, `TRAEFIK_AGI`, `TRAEFIK_GIRIS`, `TRAEFIK_SERTIFIKA` satırlarını açıp bu adlarla doldur.
4. `docker compose up -d --build` (harita için ayrıca `./guncelle.sh` ve `docker compose --profile harita up -d`).

Traefik'te `exposedByDefault=false` olsa da çalışır (etiketlerde `traefik.enable=true` var).

Uygulamada: Menü > Ayarlar > Canlı konum bölümüne `https://ALAN_ADI` adresini ve aynı TOKEN'ı yaz.

## Harita sunucusu (isteğe bağlı)
Android uygulaması harita karolarını, yer aramayı ve rotayı da bu sunucudan alabilir. Böylece genel
servislerin sınırlarına takılmazsın. Yalnızca **Türkiye** verisi kurulur; yurt dışında harita boş görünür.

**Sunucu gereksinimi:** en az 4 GB RAM (8 GB rahat), 2+ çekirdek, ~30 GB boş disk.
Kurulum ve aylık güncellemede rota verisi baştan kurulurken bellek en çok kullanılır.
RAM 4 GB ise `.env` içinde `VALHALLA_IS_PARCACIGI=1` ve `PLANETILER_BELLEK=2g` yap, 2 GB takas (swap) aç.

| Yol | Servis | Ne yapar |
| --- | --- | --- |
| `/tiles/` | martin | Harita karoları (OpenMapTiles, planetiler ile üretilir) |
| `/stil/liberty`, `/stil/dark` | relay | Gündüz/gece harita stili, karoları buradan alır |
| `/photon/` | photon | Yer arama (Türkiye dizini, 30 günde bir kendini yeniler) |
| `/valhalla/` | valhalla | Rota (Türkçe talimat) |

```sh
cd server
./guncelle.sh                          # ilk kurulum: karolar + rota verisi (toplam ~1 saat)
docker compose --profile harita up -d
curl "https://ALAN_ADI/photon/api?q=Kadıköy&limit=1"
```
İlk açılışta arama dizini ve rota verisi arka planda iner/kurulur; bitene kadar uygulama genel servisleri kullanır.

**Aylık yenileme:** `crontab -e` ile ayda bir `guncelle.sh` çalıştır:
```
0 4 1 * * /TAM/YOL/server/guncelle.sh >> /var/log/yolarkadasi-harita.log 2>&1
```
Telefondaki çevrimdışı bölgeler zaten 30 günde bir Wi-Fi'de yenilenir, böylece güncel veriyi çeker.

Uygulamada (Android): Menü > Ayarlar > Kendi sunucum > "Harita, arama ve rota için kullan" aç ve adresi yaz.
Sunucuya ulaşılamazsa uygulama arama ve rotada kendiliğinden genel servislere döner.
Harita stilindeki yazı tipi ve simgeler OpenFreeMap'ten gelir (sabit dosyalar).

## Yedekleme ve eşitleme
Sık kullanılanlar, yolculuk geçmişi, araçlar ve dolum kaydı `/yedek/<kod>` altında, `yedek` Docker biriminde
dosya olarak saklanır (TOKEN gerekir). Uygulamada: iPhone'da Menü > Yedekleme ve eşitleme,
Android'de Ayarlar > Kendi sunucum > "Yedekle ve eşitle". Bir cihazda kod oluştur, diğerinde "Bu koda bağlan".
İlk bağlanışta iki cihazdaki kayıtlar birleşir; sonra her bölümde en son değiştiren cihaz kazanır.
Yedeği ayrıca saklamak için: `docker compose cp relay:/data/yedek ./yedek-kopya`.

## Yol ihbarları (trafik, polis, kaza)
Yönlendirme ekranındaki sarı ünlem düğmesiyle gönderilir, Canlı konum ile aynı adresi ve TOKEN'ı kullanır.
Bir ihbar **en az 3 farklı cihaz** aynı türü 300 m içinde bildirince diğer kullanıcılara gösterilir.
Aynı cihazın tekrar bildirmesi sayılmaz. Bildirimler bellekte tutulur ve kendiliğinden silinir:
trafik 30 dk, kaza 45 dk, polis 60 dk. Ek kurulum gerekmez.

## Konvoy modu
Canlı konumda aynı koda en fazla 8 kişi katılır, herkes birbirini haritada görür. Canlı konum ekranındaki
"Konvoy" bölümünden sıradaki durak ya da bulunduğun yer **mola noktası** olarak önerilir; herkesin haritasında
mor işaretle görünür ve "rotaya ekleyeyim mi?" diye sorulur. Mola 12 saat sonra ya da oda kapanınca silinir.

## Rota paylaşımı
Önizlemedeki menüden "Rotayı paylaş" bir bağlantı gönderir: `https://ALAN_ADI/rota?ad=…&hedef=…`.
Bağlantı hedef, ara noktalar ve yürüyüş bilgisini içinde taşır; sunucuda bir şey saklanmaz, şifre gerekmez.
Açan kişi "Yol Arkadaşı'nda aç" ile uygulamada önizlemeyi görür; uygulaması yoksa Apple/Google Haritalar düğmeleri var.

## İstanbul trafiği (İBB)

Sunucu açılınca ve 30 günde bir İBB Açık Veri Portalı'nın "Saatlik Trafik Yoğunluk Veri Seti"nden son iki ayı
(ayda ~140 MB) indirip İstanbul'un saatlik olağan trafik profilini üretir ve `GET /trafik/profil` ile verir
(şifresiz, kişisel veri yok). Uygulamalar TomTom anahtarı yokken İstanbul'da rotayı buna göre renklendirir.
İlk üretim birkaç dakika sürer; `docker compose logs relay` içinde "trafik profili: … hücre" satırı görünür.
Kapatmak için `.env` içine `IBB_TRAFIK=0` yaz. Veri: İBB Açık Veri Lisansı.

## Docker'sız
Node 18+ yeterli: `TOKEN=... PORT=8080 node server.js`. iPhone düz `http` adresine bağlanmaz,
önüne HTTPS veren bir ters vekil (Caddy, nginx) koy.

## Test
`node --test test.js`
