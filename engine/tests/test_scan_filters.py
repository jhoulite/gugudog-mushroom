"""掃描／剪枝遇到不該判讀的畫面時，絕不能把座標刪掉。"""
import subprocess
import sys
import unittest
from pathlib import Path

import cv2

ENGINE = Path(__file__).resolve().parents[1]
FIX = ENGINE / "tests" / "fixtures"
sys.path.insert(0, str(ENGINE))
import screen_state as SS


def out(script, name, *args):
    return subprocess.run([sys.executable, str(ENGINE / script), str(FIX / f"{name}.webp"), *args],
                          capture_output=True, text=True, timeout=60).stdout.strip()


WRONG = {"popup": "擋住", "other_app": "擋住", "walk": "步行", "night_walk": "步行", "home": "首頁",
         "map_zoomed_off_center": "沒置中"}


class WrongScreens(unittest.TestCase):
    def test_scan_never_deletes_the_point(self):
        for n, why in WRONG.items():
            v = out("scan_filter.py", n, "1", "1", "noone")
            self.assertTrue(v.startswith("NO 畫面不對"), f"{n}: {v}"); self.assertIn(why, v)

    def test_prune_never_deletes_the_point(self):
        for n, why in WRONG.items():
            v = out("prune_filter.py", n)
            self.assertTrue(v.startswith("KEEP 畫面不對"), f"{n}: {v}"); self.assertIn(why, v)


class NormalMaps(unittest.TestCase):
    def test_maps_are_still_analyzed(self):
        for n in ("map_ready", "night_map_a", "night_map_b"):
            self.assertNotIn("畫面不對", out("scan_filter.py", n, "1", "1", "any"), n)
            self.assertNotIn("畫面不對", out("prune_filter.py", n), n)

    def test_other_aspect_ratio_skips_the_check(self):
        # 按鈕位置只在 9:16 驗證過；其他比例維持原本行為，不能整批當成畫面不對
        i = cv2.imread(str(FIX / "popup.webp"))
        self.assertIsNone(SS.map_problem(cv2.resize(i, (1080, 2340))))


if __name__ == "__main__":
    unittest.main()
