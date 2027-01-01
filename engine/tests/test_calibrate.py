"""校準測試：用專案裡的樣本重跑，確認學到的設定沒有變。"""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ENGINE = Path(__file__).resolve().parents[1]
SAMPLES = ENGINE.parent / "reference/event_samples"


def calibrate(folder, out):
    r = subprocess.run([sys.executable, str(ENGINE / "calibrate.py"), str(folder), "--out", str(out)],
                       capture_output=True, text=True)
    return json.loads(r.stdout.strip().splitlines()[-1].removeprefix("RESULT "))


class Calibrate(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(); self.addCleanup(self.tmp.cleanup)
        self.out = Path(self.tmp.name) / "profile.json"

    def test_samples_reproduce_saved_profiles(self):
        for month in ("2026-11", "2026-12", "2027-01"):
            self.assertTrue(calibrate(SAMPLES / month, self.out)["ok"], month)
            got, saved = (json.loads(p.read_text()) for p in (self.out, ENGINE / f"event_profiles/{month[-2:]}.json"))
            for d in (got, saved):
                d.pop("updated"); d.pop("validation_detected")       # 時間與參考用的計數，不影響偵測
            self.assertEqual(got, saved, month)

    def test_same_screenshot_twice_is_refused(self):
        d = Path(self.tmp.name) / "2027-01"; d.mkdir()
        for slot in ("giant_free", "normal_free"):
            shutil.copy(SAMPLES / "2027-01/giant_free.png", d / f"{slot}.png")
        self.assertEqual(calibrate(d, self.out), {"ok": False, "error": "same_image"})
        self.assertFalse(self.out.exists())


if __name__ == "__main__":
    unittest.main()
