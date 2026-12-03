# python3 server/ses/test_ses.py
import os, sys, tempfile, unittest
from pathlib import Path
sys.path.insert(0, os.path.dirname(__file__))
import ses


class OnbellekTest(unittest.TestCase):
    def test_ayni_cumle_bir_kez_uretilir(self):
        calls = []
        def fake(text):
            calls.append(text)
            return b"RIFF" + text.encode()
        with tempfile.TemporaryDirectory() as d:
            ses.CACHE = Path(d)
            self.assertEqual(ses.cached_wav("Sağa dönün.", fake), "RIFFSağa dönün.".encode())
            self.assertEqual(ses.cached_wav("Sağa dönün.", fake), "RIFFSağa dönün.".encode())
            self.assertEqual(calls, ["Sağa dönün."])


if __name__ == "__main__":
    unittest.main()
