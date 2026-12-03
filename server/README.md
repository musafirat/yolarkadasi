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
