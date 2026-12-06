// node --test server/test.js
const test = require('node:test');
const assert = require('node:assert');
const http = require('http');
const os = require('os');
const fs = require('fs');
const path = require('path');
process.env.YEDEK_DIZINI = fs.mkdtempSync(path.join(os.tmpdir(), 'yedek-'));
const { handle, rooms, molas, styleCache } = require('./server');

async function withServer(fn) {
  const srv = http.createServer(handle).listen(0);
  await new Promise((r) => srv.once('listening', r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  try { await fn(base); } finally { srv.close(); rooms.clear(); molas.clear(); }
}

test('iki üye birbirini görür, kendini görmez', () => withServer(async (base) => {
  const put = (m, body) => fetch(`${base}/r/ABC123/${m}`, { method: 'PUT', body: JSON.stringify(body) });
  assert.equal((await put('uye-aaaa', { lat: 41, lon: 29, name: 'Musa' })).status, 200);
  assert.equal((await put('uye-bbbb', { lat: 40, lon: 32, name: 'Ali' })).status, 200);
  const r = await (await fetch(`${base}/r/ABC123?me=uye-aaaa`)).json();
  assert.equal(r.members.length, 1);
  assert.equal(r.members[0].name, 'Ali');
  assert.equal(r.members[0].id, 'uye-bbbb');
}));

test('bitir ve süresi dolan paylaşım görünmez', () => withServer(async (base) => {
  const past = Math.floor(Date.now() / 1000) - 5;
  await fetch(`${base}/r/ROOM1/uye-aaaa`, { method: 'PUT', body: JSON.stringify({ lat: 1, lon: 2, until: past }) });
  await fetch(`${base}/r/ROOM1/uye-bbbb`, { method: 'PUT', body: JSON.stringify({ lat: 1, lon: 2 }) });
  await fetch(`${base}/r/ROOM1/uye-bbbb`, { method: 'DELETE' });
  const r = await (await fetch(`${base}/r/ROOM1?me=x`)).json();
  assert.equal(r.members.length, 0);
}));

test('geçersiz istekler reddedilir', () => withServer(async (base) => {
  assert.equal((await fetch(`${base}/r/abc/uye-aaaa`, { method: 'PUT', body: '{}' })).status, 404);
  assert.equal((await fetch(`${base}/r/ABCD/uye-aaaa`, { method: 'PUT', body: '{"lat":"x"}' })).status, 400);
  assert.equal((await fetch(`${base}/health`)).status, 200);
}));

test('harita stili kendi karolarımızı gösterir, şifre istemez', () => withServer(async (base) => {
  styleCache.set('liberty', { at: Date.now(), json: {
    version: 8,
    sources: { openmaptiles: { type: 'vector', url: 'https://tiles.openfreemap.org/planet' } },
    layers: [],
  } });
  const r = await fetch(`${base}/stil/liberty`, { headers: { 'X-Forwarded-Proto': 'https', 'X-Forwarded-Host': 'harita.ornek.com' } });
  assert.equal(r.status, 200);
  const style = await r.json();
  assert.deepEqual(style.sources.openmaptiles.tiles, ['https://harita.ornek.com/tiles/turkiye/{z}/{x}/{y}']);
  assert.equal((await fetch(`${base}/stil/yok`)).status, 404);
  styleCache.clear();
}));

test('yedek: yeni bölüm yazılır, eskisi üzerine yazamaz', () => withServer(async (base) => {
  const put = (body, q = '') => fetch(`${base}/yedek/KOD12345${q}`, { method: 'PUT', body: JSON.stringify(body) }).then((r) => r.json());
  await put({ sections: { trips: { updatedAt: 100, data: [{ date: 1, destination: 'A' }] } } });
  let doc = await put({ sections: { trips: { updatedAt: 50, data: [] } } });
  assert.equal(doc.sections.trips.data.length, 1);
  doc = await put({ sections: { trips: { updatedAt: 200, data: [] } } });
  assert.equal(doc.sections.trips.data.length, 0);
  assert.equal((await (await fetch(`${base}/yedek/KOD12345`)).json()).sections.trips.updatedAt, 200);
}));

test('yedek: ilk eşitlemede iki cihazın verisi birleşir', () => withServer(async (base) => {
  const put = (body, q = '') => fetch(`${base}/yedek/KOD99999${q}`, { method: 'PUT', body: JSON.stringify(body) }).then((r) => r.json());
  await put({ sections: { favorites: { updatedAt: 1, data: { home: { name: 'Ev', lat: 41, lon: 29 }, favorites: [{ name: 'Annem', lat: 40, lon: 30 }] } } } });
  const doc = await put({ sections: { favorites: { updatedAt: 0, data: { favorites: [
    { name: 'Annemler', lat: 40.0001, lon: 30.0001 }, { name: 'Spor', lat: 39, lon: 32 }] } } } }, '?birlestir=1');
  const fav = doc.sections.favorites.data;
  assert.equal(fav.home.name, 'Ev');
  assert.deepEqual(fav.favorites.map((f) => f.name), ['Annem', 'Spor']);
  assert.ok(doc.sections.favorites.updatedAt > 1);
  assert.equal((await fetch(`${base}/yedek/kisa`)).status, 404);
}));

test('ihbar en az 3 farklı cihaz bildirince görünür', () => withServer(async (base) => {
  const ihbar = require('./ihbar');
  ihbar.sifirla();
  const post = (cihaz, lat, tur = 'kaza') => fetch(`${base}/ihbar`, {
    method: 'POST', body: JSON.stringify({ tur, lat, lon: 29.0, cihaz }),
  });
  const list = async () => (await (await fetch(`${base}/ihbar?lat=41&lon=29`)).json()).ihbarlar;
  assert.equal((await post('cihaz-aaaa', 41.0)).status, 200);
  assert.equal((await post('cihaz-aaaa', 41.0005)).status, 200); // aynı cihaz tekrar: sayılmaz
  assert.equal((await post('cihaz-bbbb', 41.001)).status, 200);
  assert.equal((await post('cihaz-cccc', 41.0, 'polis')).status, 200); // başka tür: sayılmaz
  assert.equal((await post('cihaz-dddd', 41.05)).status, 200); // 5 km uzakta: sayılmaz
  assert.equal((await list()).length, 0);
  await post('cihaz-eeee', 41.0012);
  const r = await list();
  assert.equal(r.length, 1);
  assert.equal(r[0].tur, 'kaza');
  assert.equal(r[0].sayi, 3);
  assert.equal((await post('cihaz-ffff', 41, 'yangin')).status, 400);
  assert.equal((await post('x', 41)).status, 400);
  ihbar.sifirla();
}));

test('ihbar süresi dolunca silinir', () => {
  const ihbar = require('./ihbar');
  ihbar.sifirla();
  const t0 = Date.now();
  for (const c of ['cihaz-1111', 'cihaz-2222', 'cihaz-3333']) ihbar.bildir({ tur: 'trafik', lat: 41, lon: 29, cihaz: c }, t0);
  assert.equal(ihbar.onaylananlar({ lat: 41, lon: 29 }, t0).length, 1);
  assert.equal(ihbar.onaylananlar({ lat: 41, lon: 29 }, t0 + 31 * 60000).length, 0);
  ihbar.sifirla();
});

test('rota sayfası uygulama bağlantısı verir, kötü girdiyi reddeder', () => withServer(async (base) => {
  const r = await fetch(`${base}/rota?ad=${encodeURIComponent('Kadıköy <b>')}&hedef=40.99,29.03&ara=41.01,28.97&yuru=1`);
  assert.equal(r.status, 200);
  const html = await r.text();
  assert.ok(html.includes('yolarkadasi://rota?ad=Kad%C4%B1k%C3%B6y%20%3Cb%3E&amp;hedef=40.99,29.03&amp;ara=41.01,28.97&amp;yuru=1'));
  assert.ok(html.includes('Kadıköy &lt;b&gt;'));
  assert.ok(!html.includes('<b>'));
  assert.equal((await fetch(`${base}/rota?hedef=abc`)).status, 400);
}));

test('konvoy: mola noktası odadaki herkese görünür, kaldırılabilir', () => withServer(async (base) => {
  const put = (m) => fetch(`${base}/r/KONVOY1/${m}`, { method: 'PUT', body: JSON.stringify({ lat: 41, lon: 29 }) });
  for (const m of ['uye-aaaa', 'uye-bbbb', 'uye-cccc']) await put(m);
  const mola = { lat: 40.5, lon: 30.1, name: 'Bolu Dağı tesisleri', by: 'Musa' };
  assert.equal((await fetch(`${base}/r/YOKODA/_mola`, { method: 'PUT', body: JSON.stringify(mola) })).status, 404);
  assert.equal((await fetch(`${base}/r/KONVOY1/_mola`, { method: 'PUT', body: JSON.stringify(mola) })).status, 200);
  let r = await (await fetch(`${base}/r/KONVOY1?me=uye-cccc`)).json();
  assert.equal(r.members.length, 2);
  assert.equal(r.mola.name, 'Bolu Dağı tesisleri');
  assert.equal(r.mola.by, 'Musa');
  await fetch(`${base}/r/KONVOY1/_mola`, { method: 'DELETE' });
  r = await (await fetch(`${base}/r/KONVOY1?me=uye-cccc`)).json();
  assert.equal(r.mola, null);
}));

test('trafik profili: dilim ve oran hesabı', () => {
  const { Builder, slotOf } = require('./trafik');
  assert.equal(slotOf('2024-10-07 08:00:00'), 8); // pazartesi
  assert.equal(slotOf('2024-10-05 08:00:00'), 24 + 8); // cumartesi
  assert.equal(slotOf('2024-10-06 23:00:00'), 48 + 23); // pazar
  const b = new Builder();
  b.add('DATE_TIME,LATITUDE,LONGITUDE,GEOHASH,MINIMUM_SPEED,MAXIMUM_SPEED,AVERAGE_SPEED,NUMBER_OF_VEHICLES');
  // Hafta içi 24 saatin hepsi 60 km/s, sabah 8'de 30 km/s.
  for (let h = 0; h < 24; h++) {
    const hh = String(h).padStart(2, '0');
    b.add(`"2024-10-07 ${hh}:00:00","41.0","29.0",sxk9a1,10,90,${h === 8 ? 30 : 60},50`);
  }
  b.add('"2024-10-07 08:00:00","41.0","29.0",sxk9zz,10,90,30,50'); // tek dilimli hücre atılır
  const cells = b.result();
  assert.deepEqual(Object.keys(cells), ['sxk9a1']);
  assert.equal(cells.sxk9a1[8], 50);
  assert.equal(cells.sxk9a1[9], 100);
  assert.equal(cells.sxk9a1[30], 0); // cumartesi verisi yok
});

test('trafik profili henüz yoksa 404', () => withServer(async (base) => {
  const r = await fetch(`${base}/trafik/profil`);
  assert.equal(r.status, 404);
}));
