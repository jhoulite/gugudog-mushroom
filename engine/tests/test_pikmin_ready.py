"""啟動檢查流程測試（假裝置，不碰虛擬手機）。"""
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
        self.is_created = kw.get("created", True)
        self.is_running = kw.get("running", True)
        self.answers = kw.get("answers", True)
        self.app = kw.get("app", PIKMIN)
        self.touch_works = kw.get("touch_works", True)
        self.is_busy = kw.get("busy", False)
        self.sea = kw.get("sea", False)
        self.dies = kw.get("dies", False)
        self.lost_opens = kw.get("lost_opens", 0)
        self.pikmin_installed, self.store_opened = kw.get("pikmin_installed", True), False
        self.touches, self.t = [], 0.0

    def installed(self): return self.is_installed
    def created(self): return self.is_created
    def running(self): return self.is_running
    def connect(self): return self.is_running and self.answers
    def use_fast_network(self): pass
    def foreground(self): return self.app
    def busy(self): return self.is_busy
    def sleep(self, s): self.t += s
    def now(self): return self.t
    def open_phone(self): self.is_running, self.app = True, "home"
    def has_pikmin(self): return self.pikmin_installed
    def open_store(self): self.store_opened = True
    def open_pikmin(self):
        self.lost_opens -= 1
        if self.lost_opens < 0: self.app, self.screen = PIKMIN, "home"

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
    return {"screen": s["screen"], "recenter": m and not s["centered"], "tilt": s["tilt"] if m else 0.0,
            "north": SS.NORTH}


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
                self.assertEqual(s, {"emulator": "ok", "phone": "ok", "pikmin": "ok"})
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
        self.assertEqual(s, {"emulator": "problem", "phone": "skipped", "pikmin": "skipped"})
        self.assertIsNone(r["open_label"])

    def test_phone_not_created_explains_how(self):
        r, s = self.run_it(FakeDevice(created=False))
        self.assertEqual(s, {"emulator": "problem", "phone": "skipped", "pikmin": "skipped"})
        self.assertIn("setup.sh", r["hint"])

    def test_phone_closed_offers_open(self):
        d = FakeDevice(running=False); r, s = self.run_it(d)
        self.assertEqual(s, {"emulator": "ok", "phone": "problem", "pikmin": "skipped"})
        self.assertIn("虛擬手機", r["open_label"])
        self.assertFalse(d.is_running)

    def test_new_phone_without_pikmin_goes_to_store(self):
        d = FakeDevice(pikmin_installed=False, app="home"); r, s = self.run_it(d)
        self.assertEqual(s, {"emulator": "ok", "phone": "ok", "pikmin": "problem"})
        self.assertIn("Play 商店", r["open_label"]); self.assertFalse(d.store_opened)     # 沒按按鈕就不動手機
        d = FakeDevice(pikmin_installed=False, running=False)
        r = PR.run(d, True, lambda t: None)
        self.assertTrue(d.store_opened); self.assertFalse(r["ready"]); self.assertEqual(d.touches, [])

    def test_pikmin_that_never_opens_says_so(self):
        d = FakeDevice(app="home", lost_opens=999)
        r = PR.run(d, True, lambda t: None)
        self.assertEqual(r["items"][2], {"id": "pikmin", "state": "problem", "text": "皮克敏打不開"})
        self.assertIn("圖示", r["hint"]); self.assertLess(d.t, 45); self.assertEqual(d.touches, [])

    def test_phone_that_never_answers_gives_up(self):
        r, s = self.run_it(FakeDevice(answers=False))
        self.assertEqual((s["phone"], s["pikmin"]), ("problem", "skipped"))

    def test_pikmin_closed_offers_open(self):
        r, s = self.run_it(FakeDevice(app="home"))
        self.assertEqual((s["pikmin"], r["open_label"]), ("problem", "開啟皮克敏"))

    def test_open_continues_to_ready(self):
        for kw in ({"running": False}, {"app": "home"}, {"running": False, "lost_opens": 2}):
            d = FakeDevice(**kw); r, _ = self.run_it(d, open_apps=True)
            self.assertTrue(r["ready"], r); self.assertAdjusted(d)

    def test_lost_connection_gives_a_result(self):
        r, s = self.run_it(FakeDevice(dies=True))
        self.assertEqual((r["ready"], s["pikmin"]), (False, "problem"))


class RealDevice(unittest.TestCase):
    """不碰虛擬手機，只看送出去的指令。"""

    def device(self, replies):
        d = PR.Device(); d.dev = None; d.sent = []
        def run(args, timeout=15, binary=False):
            d.sent.append(args)
            return next((v for k, v in replies.items() if k in " ".join(args)), "")
        d._run = run
        return d

    def test_finds_phone_by_name_not_number(self):
        d = self.device({"devices": "List of devices attached\nemulator-5554\tdevice\nemulator-5556\tdevice\n",
                         "emulator-5554 emu avd name": "Medium_Phone\r\nOK\r\n",
                         "emulator-5556 emu avd name": PR.AVD + "\r\nOK\r\n", "boot_completed": "1\n"})
        self.assertTrue(d.connect()); self.assertEqual(d.dev, "emulator-5556")

    def test_other_phone_is_never_used(self):
        d = self.device({"devices": "emulator-5554\tdevice\n", "avd name": "Medium_Phone\r\nOK\r\n",
                         "boot_completed": "1\n"})
        self.assertFalse(d.connect()); self.assertIsNone(d.dev)

    def test_opens_pikmin_without_monkey(self):
        d = self.device({}); d.dev = "emulator-5554"; d.open_pikmin()
        self.assertIn("am start -n", d.sent[-1][-1]); self.assertNotIn("monkey", d.sent[-1][-1])

    def test_pinch_scales_and_reports_failure(self):
        d = self.device({"Pinch": "OK\n"}); d.dev = "emulator-5554"; d._size = (1080, 1920); d.pinch()
        self.assertIn("Pinch 540 960 420 68 ", d.sent[-1][-1])
        d = self.device({"Pinch": "Exception"}); d.dev = "emulator-5554"
        with self.assertRaises(PR.DeviceError): d.pinch()


if __name__ == "__main__":
    unittest.main()
