#!/bin/sh
# Türkiye harita verisini OpenStreetMap'ten yeniler: karolar, rotalar. (Arama kendini 30 günde bir yeniler.)
# İlk kurulumda bir kez, sonra ayda bir çalıştır. Örnek cron (her ayın 1'i, 04:00):
#   0 4 1 * * /yol/server/guncelle.sh >> /var/log/yolarkadasi-harita.log 2>&1
set -e
cd "$(dirname "$0")"
mkdir -p veri/karolar veri/valhalla veri/photon

echo "$(date) karolar üretiliyor (Türkiye için 10-30 dk)..."
docker compose --profile araclar run --rm planetiler
mv veri/karolar/turkiye-yeni.pmtiles veri/karolar/turkiye.pmtiles
rm -rf veri/karolar/gecici veri/karolar/kaynak

# Valhalla eski OSM dosyası silinince yeniden başlarken yenisini indirip rotaları baştan kurar (30-60 dk).
rm -f veri/valhalla/*.pbf
docker compose --profile harita up -d
docker compose --profile harita restart martin valhalla
echo "$(date) bitti."
