// İstanbul'un olağan trafiği: İBB Açık Veri Portalı'nın "Saatlik Trafik Yoğunluk Veri Seti"nden
// (İBB Açık Veri Lisansı) her geohash hücresi (~600×900 m) için hafta içi / cumartesi / pazar × 24 saat,
// olağan hızın serbest akış hızına oranı (yüzde).
//
// GET /trafik/profil → { kaynak, uretildi, aylar, hucreler: { geohash: [72 sayı, 0 = veri yok] } }
//
// Sunucu açılınca ve 30 günde bir son iki ayın verisini (ayda ~140 MB CSV) indirip profili yeniden üretir.
// IBB_TRAFIK=0 ile kapatılır. Profil TRAFIK_DIZINI'nde (varsayılan /data/trafik) saklanır.

const fs = require('fs');
const path = require('path');
const readline = require('readline');
const { Readable } = require('stream');

const DIR = process.env.TRAFIK_DIZINI || '/data/trafik';
const FILE = path.join(DIR, 'profil.json');
const DATASET = 'https://data.ibb.gov.tr/api/3/action/package_show?id=3ee6d744-5da2-40c8-9cd6-0e3e41f1928f';
const REFRESH_MS = 30 * 24 * 60 * 60 * 1000;
const MONTHS = 2;
/** Bir dilimin hesaba girmesi için gereken en az araç gözlemi. */
const MIN_VEHICLES = 20;
/** Bir hücrenin tutulması için gereken en az dolu dilim. */
const MIN_SLOTS = 24;
const SLOTS = 72;

/** 0 hafta içi, 1 cumartesi, 2 pazar; × 24 + saat. Tarih "2024-10-01 08:00:00" biçiminde. */
function slotOf(dateTime) {
  const m = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2})/.exec(dateTime);
  if (!m) return -1;
  const day = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3])).getUTCDay();
  const type = day === 6 ? 1 : day === 0 ? 2 : 0;
  return type * 24 + Number(m[4]);
}

/** Satırları toplar: DATE_TIME, LATITUDE, LONGITUDE, GEOHASH, MINIMUM_SPEED, MAXIMUM_SPEED, AVERAGE_SPEED, NUMBER_OF_VEHICLES. */
class Builder {
  constructor() { this.cells = new Map(); }

  add(line) {
    const parts = line.replace(/"/g, '').split(',');
    if (parts.length < 8) return;
    const slot = slotOf(parts[0].trim());
    const geohash = parts[3].trim();
    const speed = Number(parts[6]);
    const vehicles = Number(parts[7]);
    if (slot < 0 || !/^[0-9a-z]{6}$/.test(geohash) || !(speed > 0) || !(vehicles > 0)) return;
    let cell = this.cells.get(geohash);
    if (!cell) {
      cell = { speed: new Float64Array(SLOTS), vehicles: new Float64Array(SLOTS) };
      this.cells.set(geohash, cell);
    }
    cell.speed[slot] += speed * vehicles;
    cell.vehicles[slot] += vehicles;
  }

  /** Serbest akış = hücrenin en hızlı üç diliminin ortalaması; her dilim bunun yüzdesi (10–100). */
  result() {
    const out = {};
    for (const [geohash, cell] of this.cells) {
      const mean = Array.from(cell.speed, (s, i) => (cell.vehicles[i] >= MIN_VEHICLES ? s / cell.vehicles[i] : NaN));
      const known = mean.filter((v) => !Number.isNaN(v));
      if (known.length < MIN_SLOTS) continue;
      const free = known.sort((a, b) => b - a).slice(0, 3).reduce((a, b) => a + b, 0) / 3;
      out[geohash] = mean.map((v) => (Number.isNaN(v) ? 0 : Math.max(10, Math.min(100, Math.round((v / free) * 100)))));
    }
    return out;
  }
}

async function addCsv(builder, url) {
  const res = await fetch(url, { headers: { 'User-Agent': 'YolArkadasi-sunucu/1.0' } });
  if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
  const lines = readline.createInterface({ input: Readable.fromWeb(res.body), crlfDelay: Infinity });
  for await (const line of lines) builder.add(line);
}

/** Veri setindeki en yeni aylık CSV'lerin adresleri. */
async function latestCsvs() {
  const res = await fetch(DATASET);
  if (!res.ok) throw new Error(`veri seti: HTTP ${res.status}`);
  const resources = (await res.json()).result.resources || [];
  return resources.map((r) => r.url).filter((u) => /\.csv$/i.test(u || '')).sort().slice(-MONTHS);
}

async function rebuild() {
  const urls = await latestCsvs();
  if (!urls.length) throw new Error('veri setinde CSV yok');
  const builder = new Builder();
  for (const url of urls) await addCsv(builder, url);
  const profile = {
    kaynak: 'İBB Açık Veri Portalı, Saatlik Trafik Yoğunluk Veri Seti (İBB Açık Veri Lisansı)',
    uretildi: new Date().toISOString(),
    aylar: urls.map((u) => path.basename(u)),
    hucreler: builder.result(),
  };
  fs.mkdirSync(DIR, { recursive: true });
  fs.writeFileSync(FILE + '.tmp', JSON.stringify(profile));
  fs.renameSync(FILE + '.tmp', FILE);
  console.log(`trafik profili: ${Object.keys(profile.hucreler).length} hücre (${profile.aylar.join(', ')})`);
}

function age() {
  try { return Date.now() - fs.statSync(FILE).mtimeMs; } catch { return Infinity; }
}

let building = false;
async function refreshIfOld() {
  if (building || age() < REFRESH_MS) return;
  building = true;
  try { await rebuild(); } catch (e) { console.error('trafik profili üretilemedi:', e.message); } finally { building = false; }
}

function start() {
  if (process.env.IBB_TRAFIK === '0') return;
  refreshIfOld();
  setInterval(refreshIfOld, 24 * 60 * 60 * 1000).unref();
}

/** GET /trafik/profil; bu yol değilse false. */
function handleTraffic(req, res, url, send) {
  if (url.pathname !== '/trafik/profil') return false;
  if (req.method !== 'GET') { send(res, 405, { error: 'yöntem' }); return true; }
  fs.readFile(FILE, (err, data) => {
    if (err) return send(res, 404, { error: 'profil henüz yok' });
    res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'max-age=86400' });
    res.end(data);
  });
  return true;
}

module.exports = { handleTraffic, start, Builder, slotOf, FILE };
