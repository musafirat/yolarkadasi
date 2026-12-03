// Yol Arkadaşı canlı konum aktarıcısı.
// Bağımlılık yok: Node 18+ ile `node server.js` çalıştırılır.
// Veriler yalnızca bellekte tutulur; sunucu yeniden başlarsa silinir.
//
// PUT    /r/:kod/:uye  → üyenin son konumunu yazar (JSON, en çok 4 KB)
// GET    /r/:kod       → odadaki diğer üyelerin son konumları
// DELETE /r/:kod/:uye  → paylaşımı bitirir
// GET    /health       → "ok"
//
// TOKEN ortam değişkeni verilirse her istekte "Authorization: Bearer <TOKEN>" beklenir.

const http = require('http');

const PORT = Number(process.env.PORT || 8080);
const TOKEN = process.env.TOKEN || '';
const STALE_MS = 7 * 24 * 60 * 60 * 1000; // 7 gün hiç güncellenmeyen üye silinir
const MAX_ROOMS = 1000;
const MAX_MEMBERS = 8;
const MAX_BODY = 4096;

const rooms = new Map(); // kod -> Map(uye -> { data, at })

const CODE = /^[A-Z0-9]{4,16}$/;
const MEMBER = /^[A-Za-z0-9-]{4,64}$/;

function send(res, status, body) {
  const text = typeof body === 'string' ? body : JSON.stringify(body);
  res.writeHead(status, {
    'Content-Type': typeof body === 'string' ? 'text/plain' : 'application/json',
    'Cache-Control': 'no-store',
  });
  res.end(text);
}

function prune(now = Date.now()) {
  for (const [code, members] of rooms) {
    for (const [id, m] of members) {
      const until = Number(m.data.until) || 0;
      if (now - m.at > STALE_MS || (until && now > until * 1000)) members.delete(id);
    }
    if (members.size === 0) rooms.delete(code);
  }
}
setInterval(prune, 60 * 1000).unref();

function handle(req, res) {
  const url = new URL(req.url, 'http://x');
  if (url.pathname === '/health') return send(res, 200, 'ok');
  if (TOKEN && req.headers.authorization !== `Bearer ${TOKEN}`) return send(res, 401, { error: 'yetkisiz' });

  const [, r, code, member, extra] = url.pathname.split('/');
  if (r !== 'r' || !CODE.test(code || '') || extra !== undefined) return send(res, 404, { error: 'yok' });
  if (member !== undefined && !MEMBER.test(member)) return send(res, 400, { error: 'üye' });

  if (req.method === 'GET' && member === undefined) {
    prune();
    const me = url.searchParams.get('me');
    const members = rooms.get(code);
    const list = [];
    if (members) for (const [id, m] of members) if (id !== me) list.push({ ...m.data, id, at: m.at });
    return send(res, 200, { members: list });
  }

  if (req.method === 'DELETE' && member) {
    const members = rooms.get(code);
    if (members) {
      members.delete(member);
      if (members.size === 0) rooms.delete(code);
    }
    return send(res, 200, { ok: true });
  }

  if (req.method === 'PUT' && member) {
    let size = 0;
    const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size > MAX_BODY) req.destroy();
      else chunks.push(c);
    });
    req.on('end', () => {
      let data;
      try { data = JSON.parse(Buffer.concat(chunks).toString('utf8')); } catch { return send(res, 400, { error: 'json' }); }
      if (!data || typeof data !== 'object' || Array.isArray(data)
          || typeof data.lat !== 'number' || typeof data.lon !== 'number') return send(res, 400, { error: 'konum' });
      let members = rooms.get(code);
      if (!members) {
        if (rooms.size >= MAX_ROOMS) return send(res, 503, { error: 'dolu' });
        members = new Map();
        rooms.set(code, members);
      }
      if (!members.has(member) && members.size >= MAX_MEMBERS) return send(res, 403, { error: 'oda dolu' });
      members.set(member, { data, at: Date.now() });
      send(res, 200, { ok: true });
    });
    return;
  }

  send(res, 405, { error: 'yöntem' });
}

if (require.main === module) {
  http.createServer(handle).listen(PORT, () => console.log(`Yol Arkadaşı aktarıcı :${PORT}`));
}
module.exports = { handle, rooms, prune };
