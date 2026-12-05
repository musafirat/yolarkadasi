// Rota paylaşımı: uygulamanın gönderdiği bağlantı bu sayfayı açar, "Yol Arkadaşı'nda aç" ile uygulamaya geçer.
// Sunucuda hiçbir şey saklanmaz; rota bağlantının içindedir:
//   /rota?ad=Kadıköy&hedef=40.99,29.03&ara=41.01,28.97;41.00,29.00&yuru=1

const COORD = /^-?\d{1,3}(\.\d+)?,-?\d{1,3}(\.\d+)?$/;

function esc(text) {
  return String(text).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

/** Sorgudan rotayı okur; geçersizse null. */
function parseRoute(params) {
  const hedef = params.get('hedef') || '';
  if (!COORD.test(hedef)) return null;
  const ara = (params.get('ara') || '').split(';').filter(Boolean);
  if (ara.length > 10 || !ara.every((p) => COORD.test(p))) return null;
  return {
    name: (params.get('ad') || 'Hedef').slice(0, 100),
    hedef,
    ara,
    walking: params.get('yuru') === '1',
  };
}

function appQuery(route) {
  return `ad=${encodeURIComponent(route.name)}&hedef=${route.hedef}`
    + (route.ara.length ? `&ara=${route.ara.join(';')}` : '') + (route.walking ? '&yuru=1' : '');
}

function page(route) {
  const appLink = `yolarkadasi://rota?${appQuery(route)}`;
  const [lat, lon] = route.hedef.split(',');
  const apple = `https://maps.apple.com/?daddr=${route.hedef}&dirflg=${route.walking ? 'w' : 'd'}`;
  const google = `https://www.google.com/maps/dir/?api=1&destination=${route.hedef}`
    + (route.ara.length ? `&waypoints=${encodeURIComponent(route.ara.join('|'))}` : '')
    + `&travelmode=${route.walking ? 'walking' : 'driving'}`;
  const osm = `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lon}#map=15/${lat}/${lon}`;
  const stops = route.ara.length ? `<p>${route.ara.length} ara nokta ile</p>` : '';
  return `<!doctype html>
<html lang="tr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Yol Arkadaşı rotası: ${esc(route.name)}</title>
<meta property="og:title" content="Yol Arkadaşı rotası: ${esc(route.name)}">
<style>
:root{color-scheme:light dark;--bg:#f4f7fa;--card:#fff;--text:#14202b;--muted:#5b6b78;--primary:#1F6E95}
@media (prefers-color-scheme:dark){:root{--bg:#0e161d;--card:#18232d;--text:#e8eef3;--muted:#9fb0bd;--primary:#2EC5F0}}
body{margin:0;font-family:-apple-system,system-ui,sans-serif;background:var(--bg);color:var(--text);display:flex;min-height:100vh;align-items:center;justify-content:center}
main{background:var(--card);margin:16px;padding:24px;border-radius:16px;max-width:420px;width:100%;box-sizing:border-box}
h1{font-size:22px;margin:0 0 4px}p{color:var(--muted);margin:0 0 16px}
a{display:block;text-align:center;padding:14px;border-radius:12px;margin-top:10px;text-decoration:none;font-weight:600;color:var(--primary);border:1px solid var(--primary)}
a.main{background:var(--primary);color:#fff;border:none}
</style></head><body><main>
<h1>${esc(route.name)}</h1>
<p>${route.walking ? 'Yürüyüş' : 'Araç'} rotası</p>${stops}
<a class="main" href="${esc(appLink)}">Yol Arkadaşı'nda aç</a>
<a href="${esc(apple)}">Apple Haritalar</a>
<a href="${esc(google)}">Google Haritalar</a>
<a href="${esc(osm)}">Haritada gör</a>
</main></body></html>`;
}

/** /rota isteğini karşılar; yol uymuyorsa false döner. */
function handleRoute(req, res, url, send) {
  if (url.pathname !== '/rota' || req.method !== 'GET') return false;
  const route = parseRoute(url.searchParams);
  if (!route) { send(res, 400, 'Geçersiz rota bağlantısı'); return true; }
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'public, max-age=86400' });
  res.end(page(route));
  return true;
}

module.exports = { handleRoute, parseRoute };
