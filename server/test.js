// node --test server/test.js
const test = require('node:test');
const assert = require('node:assert');
const http = require('http');
const { handle, rooms, styleCache } = require('./server');

async function withServer(fn) {
  const srv = http.createServer(handle).listen(0);
  await new Promise((r) => srv.once('listening', r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  try { await fn(base); } finally { srv.close(); rooms.clear(); }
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
