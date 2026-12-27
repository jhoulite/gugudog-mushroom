import asyncio
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))
import core
import server
from mcp import Client, StdioServerParameters


def call(name, args=None, target=None):
    async def go():
        async with Client(target or server.mcp) as c:
            return await c.call_tool(name, args or {})
    return asyncio.run(go())


def text(r): return "".join(c.text for c in r.content if c.type == "text")


class PathSafety(unittest.TestCase):
    def test_outside_and_traversal_rejected(self):
        for p in ("/etc/hosts", "reference/../HANDOFF.md", "~/Pictures/Screenshots"):
            with self.subTest(p), self.assertRaisesRegex(core.UserError, "不在允許"):
                core.safe_path(p)

    def test_symlink_escape_rejected(self):
        with tempfile.TemporaryDirectory() as a, tempfile.TemporaryDirectory() as b:
            secret = Path(b, "x.png"); secret.write_bytes(b"x")
            os.symlink(secret, Path(a, "link.png"))
            with mock.patch.dict(os.environ, MUSHROOM_MCP_ROOTS=a):
                with self.assertRaises(core.UserError):
                    core.safe_path(f"{a}/link.png")
                self.assertEqual(core.scan_folder(a)["analyzed"], 0)

    def test_opt_in_root(self):
        with tempfile.TemporaryDirectory() as a:
            with mock.patch.dict(os.environ, MUSHROOM_MCP_ROOTS=a):
                self.assertEqual(core.safe_path(a, want_dir=True), Path(a).resolve())


class History(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory(); self.addCleanup(self.t.cleanup)
        p = mock.patch.object(core, "LIBRARY", Path(self.t.name)); p.start(); self.addCleanup(p.stop)

    def write(self, recs): Path(self.t.name, "history.json").write_text(json.dumps(recs))

    def test_filters_and_unknown_free(self):
        r = lambda i, free, size, at: {"id": i, "coord": i, "free": free, "sizes": [size], "count": 1, "attacked": False,
                                       "source": "S", "mode": "m", "foundAt": at, "imagePath": "/none"}
        self.write([r("a", 5, "giant", "2026-10-01T00:00:00Z"), r("b", 1, "giant", "2026-11-01T00:00:00Z"),
                    {k: v for k, v in r("c", 0, "giant", "2026-11-02T00:00:00Z").items() if k != "free"}])
        self.assertEqual([x["coord"] for x in core.search_history(min_free=2)["records"]], ["a"])
        self.assertEqual([x["coord"] for x in core.search_history(since="2026-11")["records"]], ["c", "b"])
        self.assertEqual(core.search_history(size="normal")["matched"], 0)

    def test_missing_and_corrupt(self):
        self.assertTrue(call("search_history").is_error)
        Path(self.t.name, "history.json").write_text("{")
        self.assertIn("損壞", text(call("search_history")))


class Profiles(unittest.TestCase):
    """全部寫到暫存檔，不碰使用中的設定。"""
    def setUp(self):
        self.t = tempfile.TemporaryDirectory(); self.addCleanup(self.t.cleanup)
        self.cur, self.cand = Path(self.t.name, "p.json"), Path(self.t.name, "p.candidate.json")
        self.cur.write_text('{"month": "old"}')
        self.store = Path(self.t.name, "store")
        for o, n, v in ((core, "PROFILE", self.cur), (core, "CANDIDATE", self.cand),
                        (core.event_mushroom, "PROFILE", self.cur), (core.event_mushroom, "STORE", self.store)):
            p = mock.patch.object(o, n, v); p.start(); self.addCleanup(p.stop)

    def test_calibrate_does_not_apply_then_apply_backs_up(self):
        r = core.calibrate("2026-11")
        self.assertFalse(r["applied"]); self.assertIn("month", r["changes_vs_current"])
        self.assertEqual(self.cur.read_text(), '{"month": "old"}')
        a = core.apply_candidate()
        self.assertEqual(json.loads(self.cur.read_text())["month"], "2026-11")
        self.assertEqual(Path(a["backup"]).read_text(), '{"month": "old"}')
        self.assertFalse(self.cand.exists())

    def test_switch_by_name(self):
        self.store.mkdir(); (self.store / "12.json").write_text('{"month": "2026-12"}')
        r = call("switch_event_mushroom", {"name": "奇異蘑菇"})
        self.assertFalse(r.is_error)
        self.assertEqual(json.loads(self.cur.read_text())["month"], "2026-12")
        self.assertEqual(Path(r.structured_content["backup"]).read_text(), '{"month": "old"}')
        self.assertEqual([e["month"] for e in core.list_events()["events"] if e["active"]], [12])
        self.assertEqual(core.event_mushroom.find("12月")["name"], "奇異蘑菇")

    def test_switch_refuses_uncalibrated_or_unknown(self):
        self.assertIn("還沒校準", text(call("switch_event_mushroom", {"name": "奇異蘑菇"})))
        self.assertIn("圖鑑裡沒有", text(call("switch_event_mushroom", {"name": "不存在"})))
        self.assertEqual(self.cur.read_text(), '{"month": "old"}')

    def test_applied_calibration_is_saved_to_catalog(self):
        core.calibrate("2026-11"); core.apply_candidate()
        self.assertEqual((self.store / "11.json").read_text(), self.cur.read_text())

    def test_bad_month_and_missing_candidate(self):
        for args in ({"month": "../x"}, {"month": "2026-13"}, {"month": "2020-01"}):
            self.assertTrue(call("calibrate", args).is_error)
        self.assertIn("calibrate", text(call("apply_candidate_profile")))


class Protocol(unittest.TestCase):
    def test_tools_and_safety_hints(self):
        async def go():
            async with Client(server.mcp) as c:
                return (await c.list_tools()).tools
        t = {x.name: x.annotations for x in asyncio.run(go())}
        self.assertEqual({n for n, a in t.items() if not a.read_only_hint}, {"calibrate", "apply_candidate_profile", "switch_event_mushroom"})
        self.assertTrue(t["apply_candidate_profile"].destructive_hint)

    def test_real_stdio_process(self):
        # 伺服器固定讀「使用中」的設定，所以依目前月份選圖，換活動菇時測試不會誤報失敗
        month = json.loads(core.PROFILE.read_text())["month"][-2:]
        image, expected = {"11": ("nov_02", [("normal", 5)]), "12": ("dec_04", [("giant", 5), ("normal", 5)])}.get(month, ("nov_02", None))
        path = f"eval/images/{image}.png"
        params = StdioServerParameters(command=sys.executable, args=[str(HERE / "server.py")], cwd="/")
        r = call("analyze_screenshot", {"path": path}, params)
        self.assertFalse(r.is_error)
        m = r.structured_content["mushrooms"]
        self.assertEqual(m, call("analyze_screenshot", {"path": path}).structured_content["mushrooms"])
        if expected:
            self.assertEqual(sorted((x["size"], x["free"]) for x in m), expected)

    def test_annotated_image(self):
        r = call("annotate_screenshot", {"path": "eval/images/nov_03.png"})
        self.assertEqual([c.type for c in r.content], ["image", "text"])

    def test_bad_argument_rejected(self):
        self.assertTrue(call("scan_folder", {"folder": "eval/images", "limit": 999}).is_error)


if __name__ == "__main__":
    unittest.main()
