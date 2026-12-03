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

Uygulamada: Menü > Ayarlar > Canlı konum bölümüne `https://ALAN_ADI` adresini ve aynı TOKEN'ı yaz.

## Docker'sız
Node 18+ yeterli: `TOKEN=... PORT=8080 node server.js`. iPhone düz `http` adresine bağlanmaz,
önüne HTTPS veren bir ters vekil (Caddy, nginx) koy.

## Test
`node --test test.js`

## Doğal Türkçe ses (isteğe bağlı)
Sesli yönlendirmeyi telefonun sesi yerine sunucudaki Piper yapay zekâ sesiyle okutur. iPhone ve Android aynı sesi duyar.
Yaklaşık 300 MB disk ve 300 MB bellek yeter, ekran kartı gerekmez.

```sh
cd server
docker compose --profile ses up -d --build
curl -H "Authorization: Bearer $TOKEN" "https://ALAN_ADI/ses?metin=Merhaba" -o deneme.wav   # dinleyip kontrol et
```

Ses seçimi: `.env` dosyasına `SES=tr_TR-dfki-medium` (kadın) ya da `SES=tr_TR-fettah-medium` yazıp aynı komutu
yeniden çalıştır. Varsayılan `tr_TR-fahrettin-medium` (erkek).

Uygulamada: Menü > Sesli yönlendirme > "Doğal ses (kendi sunucum)". Adres ve şifre Canlı konum ile ortaktır.
Uygulama okunan cümleleri telefonda saklar; sunucuya ulaşamazsa ya da cevap 1,5 saniyede gelmezse
o cümleyi telefonun kendi sesiyle okur, yönlendirme gecikmez.

Test: `python3 ses/test_ses.py`
