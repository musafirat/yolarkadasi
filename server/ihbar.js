// Yol ihbarları: trafik, polis, kaza.
// Bir ihbar ancak aynı türden, yakın yerde (300 m) en az ESIK farklı cihazdan bildirim gelince
// başkalarına gösterilir. Bildirimler bellekte tutulur ve türüne göre bir süre sonra silinir.
//
// POST /ihbar           { tur, lat, lon, cihaz } → bildirimi kaydeder
// GET  /ihbar?lat&lon   → çevredeki (25 km) onaylanmış ihbarlar

const TURLER = { trafik: 30, polis: 60, kaza: 45 }; // geçerlilik süresi, dakika
const ESIK = 3; // en az bu kadar farklı cihaz
const YARICAP_M = 300; // aynı ihbar sayılacak uzaklık
const ARAMA_M = 25000;
const MAX_KAYIT = 20000;
const CIHAZ = /^[A-Za-z0-9-]{8,64}$/;

let kayitlar = []; // { tur, lat, lon, cihaz, at }

function metre(a, b) {
  const R = 6371000;
  const rad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * rad;
  const dLon = (b.lon - a.lon) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}

function temizle(now = Date.now()) {
  kayitlar = kayitlar.filter((k) => now - k.at < TURLER[k.tur] * 60000);
}

function bildir({ tur, lat, lon, cihaz }, now = Date.now()) {
  if (!TURLER[tur] || typeof lat !== 'number' || typeof lon !== 'number'
      || Math.abs(lat) > 90 || Math.abs(lon) > 180 || !CIHAZ.test(cihaz || '')) return false;
  temizle(now);
  // Aynı cihaz aynı ihbarı ikinci kez sayılmasın: eskisini yenisiyle değiştir.
  kayitlar = kayitlar.filter((k) => !(k.cihaz === cihaz && k.tur === tur && metre(k, { lat, lon }) < YARICAP_M));
  if (kayitlar.length >= MAX_KAYIT) kayitlar.shift();
  kayitlar.push({ tur, lat, lon, cihaz, at: now });
  return true;
}

// Yakındaki aynı tür bildirimleri gruplar; ESIK kadar farklı cihaz olan grupları döndürür.
function onaylananlar(merkez, now = Date.now()) {
  temizle(now);
  const yakin = kayitlar.filter((k) => metre(k, merkez) < ARAMA_M).sort((a, b) => b.at - a.at);
  const kullanildi = new Set();
  const sonuc = [];
  for (const tohum of yakin) {
    if (kullanildi.has(tohum)) continue;
    const grup = yakin.filter((k) => !kullanildi.has(k) && k.tur === tohum.tur && metre(k, tohum) < YARICAP_M);
    const cihazlar = new Set(grup.map((k) => k.cihaz));
    if (cihazlar.size < ESIK) continue;
    grup.forEach((k) => kullanildi.add(k));
    sonuc.push({
      tur: tohum.tur,
      lat: grup.reduce((s, k) => s + k.lat, 0) / grup.length,
      lon: grup.reduce((s, k) => s + k.lon, 0) / grup.length,
      sayi: cihazlar.size,
      son: tohum.at,
    });
  }
  return sonuc;
}

module.exports = { bildir, onaylananlar, temizle, ESIK, sifirla: () => { kayitlar = []; } };
