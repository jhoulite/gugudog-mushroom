"""畫面判斷測試。執行：cd engine && venv/bin/python -m unittest discover -s tests"""
import sys
import unittest
from pathlib import Path

import cv2
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import screen_state as SS


def img(name):
    i = cv2.imread(str(HERE / "fixtures" / f"{name}.webp"))
    assert i is not None, name
    return i


class ReadScreen(unittest.TestCase):
    def screen(self, name): return SS.read_screen(img(name))["screen"]

    def test_home_walk_map(self):
        self.assertEqual(self.screen("home"), "home")
        self.assertEqual(self.screen("walk"), "walk")
        for n in ("map_ready", "map_ready_after_pinch", "map_zoomed", "map_zoomed_off_center", "map_twisted"):
            self.assertEqual(self.screen(n), "map", n)

    def test_night(self):
        self.assertEqual(self.screen("night_map_a"), "map")
        self.assertEqual(self.screen("night_map_b"), "map")
        self.assertEqual(self.screen("night_walk"), "walk")

    def test_popup_and_other_apps_are_other(self):
        for n in ("popup", "other_app", "other_dialog"):
            self.assertEqual(self.screen(n), "other", n)
        self.assertEqual(SS.read_screen(np.zeros((2560, 1440, 3), np.uint8))["screen"], "other")

    def test_recenter_button(self):
        for n, want in {"map_ready": False, "map_zoomed": False, "night_map_a": False, "night_map_b": False,
                        "map_ready_after_pinch": True, "map_zoomed_off_center": True, "map_twisted": True}.items():
            self.assertEqual(SS.read_screen(img(n))["recenter"], want, n)

    def test_tilt(self):
        self.assertLess(abs(SS.read_screen(img("map_ready"))["tilt"]), 1.5)
        self.assertGreater(abs(SS.read_screen(img("map_twisted"))["tilt"]), 20)

    def test_compass_follows_status_bar_height(self):
        s = SS.read_screen(img("map_tall_status_bar"))       # Android Studio 虛擬手機，1080×1920
        self.assertEqual((s["screen"], s["recenter"]), ("map", False))
        self.assertLess(abs(s["tilt"]), 1.5)
        self.assertTrue(20 < s["north"][1] - SS.NORTH[1] < 50, s["north"])
        self.assertLess(abs(SS.read_screen(img("map_ready"))["north"][1] - SS.NORTH[1]), 6)

    def test_smaller_capture_gives_same_answer(self):
        small = cv2.resize(img("map_ready_after_pinch"), (1080, 1920), interpolation=cv2.INTER_AREA)
        s = SS.read_screen(small)
        self.assertEqual((s["screen"], s["recenter"]), ("map", True))


class SameView(unittest.TestCase):
    def test_already_smallest_is_same(self):
        self.assertEqual(SS.same_view(img("map_ready"), img("map_ready_after_pinch")), "same")

    def test_zoom_change_is_different(self):
        self.assertEqual(SS.same_view(img("map_ready"), img("map_zoomed")), "different")

    def test_small_zoom_change_is_different(self):
        a = img("map_ready")
        M = cv2.getRotationMatrix2D((720, 1280), 0, 1.04)
        self.assertEqual(SS.same_view(a, cv2.warpAffine(a, M, (1440, 2560))), "different")

    def test_night_map(self):
        for n in ("night_map_a", "night_map_b"):
            a = img(n)
            again = cv2.convertScaleAbs(a, alpha=1.0, beta=4)          # 同一範圍、亮度微變
            zoomed = cv2.warpAffine(a, cv2.getRotationMatrix2D((720, 1280), 0, 1.3), (1440, 2560))
            self.assertEqual(SS.same_view(a, again), "same", n)
            self.assertEqual(SS.same_view(a, zoomed), "different", n)

    def test_featureless_is_unknown(self):
        flat = np.full((2560, 1440, 3), (230, 150, 70), np.uint8)
        self.assertEqual(SS.same_view(flat, flat), "unknown")


if __name__ == "__main__":
    unittest.main()
