// Yedekleme ve eşitleme: favoriler, yolculuk geçmişi, araçlar ve dolum kaydı.
// Her yedek kodu için tek bir JSON dosyası: { sections: { ad: { updatedAt, data } } }.
//
// GET /yedek/:kod              → kayıtlı yedek (yoksa boş)
// PUT /yedek/:kod              → gönderilen bölümler, sunucudakinden yeniyse yazılır (bölüm bazında son yazan kazanır)
// PUT /yedek/:kod?birlestir=1  → ilk eşitleme: iki taraftaki listeler birleştirilir, hiçbir şey silinmez
// Her iki PUT da birleşmiş son hali döner.

const fs = require('fs');
const path = require('path');

const DIR = process.env.YEDEK_DIZINI || '/data/yedek';
const CODE = /^[A-Z0-9]{8,32}$/;
const SECTIONS = ['favorites', 'trips', 'vehicles'];
const MAX_BODY = 2 * 1024 * 1024;

function file(code) { return path.join(DIR, `${code}.json`); }

function load(code) {
  try { return JSON.parse(fs.readFileSync(file(code), 'utf8')); } catch { return { sections: {} }; }
}

function store(code, doc) {
  fs.mkdirSync(DIR, { recursive: true });
  const tmp = `${file(code)}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(doc));
  fs.renameSync(tmp, file(code));
}

const arr = (x) => (Array.isArray(x) ? x : []);
const placeKey = (p) => `${Number(p.lat).toFixed(3)},${Number(p.lon).toFixed(3)}`;
const minute = (ms) => Math.round(Number(ms) / 60000);

function unionBy(a, b, key) {
  const seen = new Set(a.map(key));
  return a.concat(b.filter((x) => !seen.has(key(x))));
}

// İlk eşitlemede iki cihazdaki veriler kaybolmasın diye birleştirme. a = sunucudaki, b = gelen.
const UNION = {
  favorites(a = {}, b = {}) {
    return {
      home: a.home || b.home || null,
      work: a.work || b.work || null,
      favorites: unionBy(arr(a.favorites), arr(b.favorites), placeKey),
    };
  },
  trips(a, b) {
    return unionBy(arr(a), arr(b), (t) => `${minute(t.date)}|${t.destination}`)
      .sort((x, y) => y.date - x.date).slice(0, 500);
  },
  vehicles(a = {}, b = {}) {
    return {
      vehicles: unionBy(arr(a.vehicles), arr(b.vehicles), (v) => String(v.id)),
      fuelLog: unionBy(arr(a.fuelLog), arr(b.fuelLog), (e) => `${e.vehicleId}|${minute(e.date)}`)
        .sort((x, y) => y.date - x.date),
    };
  },
};

function merge(doc, incoming, union, now = Date.now()) {
  const out = { sections: { ...doc.sections } };
  for (const name of SECTIONS) {
    const mine = out.sections[name];
    const theirs = incoming && incoming.sections && incoming.sections[name];
    if (!theirs || typeof theirs !== 'object' || !('data' in theirs)) continue;
    const at = Number(theirs.updatedAt) || 0;
    if (!mine) out.sections[name] = { updatedAt: union ? now : at, data: theirs.data };
    else if (union) out.sections[name] = { updatedAt: now, data: UNION[name](mine.data, theirs.data) };
    else if (at > (Number(mine.updatedAt) || 0)) out.sections[name] = { updatedAt: at, data: theirs.data };
  }
  return out;
}

/** /yedek/... isteğini karşılar; yol uymuyorsa false döner. */
function handleBackup(req, res, url, send) {
  const [, y, code, extra] = url.pathname.split('/');
  if (y !== 'yedek') return false;
  if (!CODE.test(code || '') || extra !== undefined) { send(res, 404, { error: 'yok' }); return true; }
  if (req.method === 'GET') { send(res, 200, load(code)); return true; }
  if (req.method !== 'PUT') { send(res, 405, { error: 'yöntem' }); return true; }
  let size = 0;
  const chunks = [];
  req.on('data', (c) => {
    size += c.length;
    if (size > MAX_BODY) req.destroy();
    else chunks.push(c);
  });
  req.on('end', () => {
    let body;
    try { body = JSON.parse(Buffer.concat(chunks).toString('utf8')); } catch { return send(res, 400, { error: 'json' }); }
    try {
      const doc = merge(load(code), body, url.searchParams.get('birlestir') === '1');
      store(code, doc);
      send(res, 200, doc);
    } catch (e) {
      send(res, 500, { error: String(e.message || e) });
    }
  });
  return true;
}

module.exports = { handleBackup, merge };
