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
