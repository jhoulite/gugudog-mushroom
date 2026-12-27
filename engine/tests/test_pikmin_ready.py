"""啟動檢查流程測試（假裝置，不碰 BlueStacks）。"""
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import pikmin_ready as PR
import screen_state as SS

PIKMIN = PR.PIKMIN


class FakeDevice:
    """模擬皮克敏：screen/zoom/centered/tilt 會隨點擊與手勢改變。截圖就是狀態本身。"""

    def __init__(self, screen="map", zoom=1.0, centered=True, tilt=0.0, **kw):
        self.screen, self.zoom, self.centered, self.tilt = screen, zoom, centered, tilt
        self.is_installed = kw.get("installed", True)
        self.adb = kw.get("adb", True)
        self.running = kw.get("running", True)
        self.app = kw.get("app", PIKMIN)
        self.touch_works = kw.get("touch_works", True)
        self.is_busy = kw.get("busy", False)
        self.sea = kw.get("sea", False)
        self.dies = kw.get("dies", False)
        self.touches, self.t = [], 0.0

    def installed(self): return self.is_installed
    def adb_enabled(self): return self.adb
    def bluestacks_running(self): return self.running
    def connect(self): return bool(self.running and self.adb)
    def foreground(self): return self.app
    def busy(self): return self.is_busy
    def sleep(self, s): self.t += s
    def now(self): return self.t
    def open_bluestacks(self): self.running, self.app = True, "home"
    def open_pikmin(self): self.app, self.screen = PIKMIN, "home"

    def screenshot(self):
        if self.dies: raise PR.DeviceError("斷線")
        self.t += 0.5
        return dict(screen=self.screen, zoom=self.zoom, centered=self.centered, tilt=self.tilt, sea=self.sea)

    def tap(self, at):
        self.touches.append(at)
        if self.screen == "home" and at == SS.HOME_COMPASS: self.screen = "walk"
        elif self.screen == "walk" and at == SS.MAP_BUTTON:
            self.screen, self.zoom, self.centered = "map", 1.6, True
        elif self.screen == "map" and at == SS.RECENTER:
            assert not self.centered, "準心鈕沒出現就按了"
            self.centered = True
        elif self.screen == "map" and at == SS.NORTH: self.tilt = 0.0

    def pinch(self):
        self.touches.append("pinch")
        if self.touch_works: self.zoom, self.centered = max(1.0, self.zoom / 6), False


def fake_read(s):
    m = s["screen"] == "map"
    return {"screen": s["screen"], "recenter": m and not s["centered"], "tilt": s["tilt"] if m else 0.0}


def fake_same(a, b):
    if a["sea"]: return "unknown"
    return "same" if a["zoom"] == b["zoom"] else "different"


class Flow(unittest.TestCase):
    def setUp(self):
        for n, f in (("read_screen", fake_read), ("same_view", fake_same)):
            p = mock.patch.object(PR, n, f); p.start(); self.addCleanup(p.stop)

    def run_it(self, dev, open_apps=False):
        r = PR.run(dev, open_apps, lambda _t: None)
        return r, {i["id"]: i["state"] for i in r["items"]}

    def assertAdjusted(self, dev):
        self.assertEqual((dev.screen, dev.zoom, dev.centered), ("map", 1.0, True))
        self.assertLessEqual(abs(dev.tilt), 3)

    def test_every_start_state_ends_adjusted(self):
        for kw in ({}, {"zoom": 1.6}, {"zoom": 9.0}, {"centered": False}, {"tilt": 30.0, "centered": False, "zoom": 2},
                   {"screen": "walk"}, {"screen": "home"}):
            with self.subTest(kw):
                d = FakeDevice(**kw); r, s = self.run_it(d)
                self.assertTrue(r["ready"], r)
                self.assertEqual(s, {"bluestacks": "ok", "adb": "ok", "pikmin": "ok"})
                self.assertAdjusted(d)

    def test_gesture_not_received_is_unknown(self):
        r, s = self.run_it(FakeDevice(zoom=1.6, touch_works=False))
        self.assertEqual((r["ready"], s["pikmin"]), (False, "unknown"))

    def test_open_sea_is_unknown_but_still_centered(self):
        d = FakeDevice(sea=True, zoom=1.6); r, s = self.run_it(d)
        self.assertEqual((r["ready"], s["pikmin"]), (False, "unknown"))
        self.assertAdjusted(d)

    def test_popup_is_never_touched(self):
        d = FakeDevice(screen="other"); r, s = self.run_it(d)
        self.assertEqual((s["pikmin"], d.touches), ("problem", []))
        self.assertTrue(r["hint"])

    def test_busy_is_never_touched(self):
        d = FakeDevice(screen="walk", busy=True); r, s = self.run_it(d)
        self.assertEqual((s["pikmin"], d.touches), ("skipped", []))

    def test_fix_map_works_while_scanning(self):
        d = FakeDevice(screen="walk", busy=True)      # busy＝掃描腳本自己
        self.assertEqual(PR.fix_map(d)[0], "ok"); self.assertAdjusted(d)
        p = FakeDevice(screen="other", busy=True)
        self.assertEqual((PR.fix_map(p)[0], p.touches), ("problem", []))
        self.assertEqual(PR.fix_map(FakeDevice(dies=True))[0], "problem")

    def test_not_installed_stops_there(self):
        r, s = self.run_it(FakeDevice(installed=False))
        self.assertEqual(s, {"bluestacks": "problem", "adb": "skipped", "pikmin": "skipped"})
        self.assertIsNone(r["open_label"])

    def test_adb_off_explains_how(self):
        for running in (True, False):
            r, s = self.run_it(FakeDevice(adb=False, running=running))
            self.assertEqual(s, {"bluestacks": "ok", "adb": "problem", "pikmin": "skipped"})
            self.assertIn("Android Debug Bridge", r["hint"])
            self.assertIsNone(r["open_label"])

    def test_bluestacks_closed_offers_open(self):
        d = FakeDevice(running=False); r, s = self.run_it(d)
        self.assertEqual(s, {"bluestacks": "ok", "adb": "ok", "pikmin": "problem"})
        self.assertIn("BlueStacks", r["open_label"])
        self.assertFalse(d.running)

    def test_pikmin_closed_offers_open(self):
        r, s = self.run_it(FakeDevice(app="home"))
        self.assertEqual((s["pikmin"], r["open_label"]), ("problem", "開啟皮克敏"))

    def test_open_continues_to_ready(self):
        for kw in ({"running": False}, {"app": "home"}):
            d = FakeDevice(**kw); r, _ = self.run_it(d, open_apps=True)
            self.assertTrue(r["ready"], r); self.assertAdjusted(d)

    def test_lost_connection_gives_a_result(self):
        r, s = self.run_it(FakeDevice(dies=True))
        self.assertEqual((r["ready"], s["pikmin"]), (False, "problem"))


class Config(unittest.TestCase):
    def test_adb_setting(self):
        self.assertIs(PR.parse_adb_enabled('a="1"\nbst.enable_adb_access="1"\n'), True)
        self.assertIs(PR.parse_adb_enabled('bst.enable_adb_access="0"\nbst.enable_adb_remote_access="1"\n'), False)
        self.assertIsNone(PR.parse_adb_enabled('bst.enable_adb_remote_access="1"\n'))

    def test_pinch_fingers_stay_on_one_line_and_lift(self):
        ev = PR.pinch_events()
        fingers = {0: [], 1: []}; slot = 0; x = None; lifted = 0
        for t, c, v in ev:
            if (t, c) == (3, 47): slot = v
            elif (t, c) == (3, 53): x = v
            elif (t, c) == (3, 54): fingers[slot].append((x / 32767 * 1440, v / 32767 * 2560))
            elif (t, c, v) == (3, 57, 4294967295): lifted += 1
        self.assertEqual(lifted, 2)
        import math
        ang = [math.degrees(math.atan2(b[1] - a[1], b[0] - a[0])) for a, b in zip(*fingers.values())]
        self.assertLess(max(ang) - min(ang), 0.2)


if __name__ == "__main__":
    unittest.main()
