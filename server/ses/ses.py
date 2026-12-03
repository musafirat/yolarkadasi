"""Yol Arkadaşı doğal Türkçe ses servisi (Piper).

GET /?metin=...  -> audio/wav. Aynı cümle ikinci kez istenince diskteki kopyası döner.
GET /health      -> "ok"
Dışarıya açılmaz; istekler aktarıcı (server.js /ses) üzerinden, TOKEN kontrolünden sonra gelir.
"""
import hashlib
import io
import os
import threading
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

MAX_LEN = 300
CACHE = Path(os.environ.get("ONBELLEK", "/onbellek"))
MODEL = os.environ.get("MODEL", "/sesler/model.onnx")

_lock = threading.Lock()  # Piper aynı anda tek cümle üretsin, bellek şişmesin.
_voice = None


def synthesize(text: str) -> bytes:
    global _voice
    from piper import PiperVoice  # testlerde Piper kurulu olmadan da modül yüklenebilsin

    with _lock:
        if _voice is None:
            _voice = PiperVoice.load(MODEL)
        buf = io.BytesIO()
        with wave.open(buf, "wb") as w:
            _voice.synthesize_wav(text, w)
    return buf.getvalue()


def cached_wav(text: str, synth=synthesize) -> bytes:
    path = CACHE / (hashlib.sha256(text.encode("utf-8")).hexdigest() + ".wav")
    if path.exists():
        return path.read_bytes()
    data = synth(text)
    CACHE.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_bytes(data)
    tmp.replace(path)
    return data


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/health":
            return self.reply(200, b"ok", "text/plain")
        text = " ".join(parse_qs(url.query).get("metin", [""])[0].split())
        if url.path != "/" or not text or len(text) > MAX_LEN:
            return self.reply(400, b"metin", "text/plain")
        try:
            data = cached_wav(text)
        except Exception as e:  # model yok ya da bozuk
            self.log_error("ses üretilemedi: %s", e)
            return self.reply(500, b"hata", "text/plain")
        self.reply(200, data, "audio/wav")

    def reply(self, status, body, ctype):
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    synthesize("Hazır.")  # modeli açılışta yükle, ilk cümle beklemesin
    ThreadingHTTPServer(("0.0.0.0", 5000), Handler).serve_forever()
