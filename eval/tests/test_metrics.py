import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import metrics as M


def lab(x, y, size="normal", people=0): return {"x": x, "y": y, "size": size, "people": people}
def pred(x, y, size="normal", people=0): return {**lab(x, y, size, people), "attacked": people != 0}
def case(mush=(), ignore=(), view="map"):
    return {"id": "a", "view": view, "mushrooms": list(mush), "ignore": list(ignore)}
def score(c, preds, status="map"):
    return M.score([c], {"a": {"status": status, "mushrooms": preds}})


class Metrics(unittest.TestCase):
    def test_one_detection_cannot_cover_two_labels(self):
        s = score(case([lab(100, 100), lab(150, 100)]), [pred(110, 100)])
        self.assertEqual((s["tp"], s["fn"], s["fp"]), (1, 1, 0))

    def test_adjacent_mushrooms_both_matched(self):
        # 偵測點在帽子上方，相鄰兩顆時「先配最近的」會讓第二顆落單
        s = score(case([lab(480, 810), lab(546, 864)]), [pred(545, 794), pred(483, 735)])
        self.assertEqual((s["tp"], s["fn"], s["fp"]), (2, 0, 0))

    def test_double_detection_is_false_positive(self):
        s = score(case([lab(100, 100)]), [pred(100, 100), pred(120, 100)])
        self.assertEqual((s["tp"], s["fp"]), (1, 1))

    def test_far_detection_is_miss_and_false_positive(self):
        s = score(case([lab(100, 100)]), [pred(600, 100)])
        self.assertEqual((s["tp"], s["fn"], s["fp"]), (0, 1, 1))

    def test_ignore_region_is_neutral(self):
        s = score(case(ignore=[{"x": 100, "y": 100}]), [pred(100, 100)])
        self.assertEqual((s["fp"], s["fn"]), (0, 0))
        self.assertEqual(sum(s["decisions"]["noone"].values()), 0)

    def test_unreadable_people_is_wrong_and_fails_free2(self):
        s = score(case([lab(100, 100, people=1)]), [pred(100, 100, people=None)])
        self.assertEqual(s["people_accuracy"], 0)
        self.assertEqual(s["decisions"]["free2"]["fn"], 1)

    def test_free2_boundary(self):
        self.assertTrue(M.passes("free2", 3, True))
        self.assertFalse(M.passes("free2", 4, True))

    def test_popup_counted_in_view_accuracy(self):
        self.assertEqual(score(case(view="other"), [], "map")["view_accuracy"], 0)

    def test_regression_detected_and_improvement_allowed(self):
        good = {"g": score(case([lab(1, 1)]), [pred(1, 1)])}
        bad = {"g": score(case([lab(1, 1)]), [])}
        self.assertTrue(M.regressions(bad, good))
        self.assertEqual(M.regressions(good, bad), [])

    def test_changed_labels_need_new_baseline(self):
        a = {"g": score(case([lab(1, 1)]), [pred(1, 1)])}
        b = {"g": score(case(), [])}
        self.assertIn("標註集已改變", M.regressions(b, a)[0])


if __name__ == "__main__":
    unittest.main()
