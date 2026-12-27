"""評估指標（純函式，不碰影像、不碰檔案，方便單元測試）。"""
from __future__ import annotations

from collections import Counter

FREE_SLOTS = 5
MATCH_RADIUS = 130   # px@1080 寬。偵測點可能是徽章或帽中心，兩者相距約 70px


def _dist(a, b):
    return ((a["x"] - b["x"]) ** 2 + (a["y"] - b["y"]) ** 2) ** 0.5


def match(labels, preds, ignore=(), radius=MATCH_RADIUS):
    """一對一配對：先求配到最多，再求總距離最短。回 (pairs, missed, extra)；落在 ignore 區的多餘偵測不計。"""
    owner = {}      # 偵測索引 → 標註索引

    def augment(i, seen):
        for d, j in sorted((_dist(labels[i], p), j) for j, p in enumerate(preds)):
            if d <= radius and j not in seen:
                seen.add(j)
                if j not in owner or augment(owner[j], seen):
                    owner[j] = i
                    return True
        return False

    for i in range(len(labels)):
        augment(i, set())
    improved = True
    while improved:         # 兩兩互換能縮短總距離就換
        improved = False
        for a in owner:
            for b in owner:
                la, lb = labels[owner[a]], labels[owner[b]]
                if (max(_dist(lb, preds[a]), _dist(la, preds[b])) <= radius
                        and _dist(lb, preds[a]) + _dist(la, preds[b]) + 1e-9 < _dist(la, preds[a]) + _dist(lb, preds[b])):
                    owner[a], owner[b] = owner[b], owner[a]
                    improved = True
    pairs = [(labels[i], preds[j]) for j, i in owner.items()]
    missed = [l for i, l in enumerate(labels) if i not in owner.values()]
    extra = [p for j, p in enumerate(preds) if j not in owner
             and not any(_dist(z, p) <= radius for z in ignore)]
    return pairs, missed, extra


def passes(slot, people, attacked):
    """和 engine/scan_filter.py 相同的篩選語意。"""
    if slot == "noone":
        return not attacked
    return people is not None and FREE_SLOTS - people >= 2


def decision(case, preds, slot):
    """整張圖該不該回報。回 (expected, predicted)，答案取決於 ignore 區時回 None。"""
    want = any(passes(slot, m["people"], m["people"] > 0) for m in case["mushrooms"])
    if not want and case["ignore"]:
        return None
    return want, any(passes(slot, p["people"], p["attacked"]) for p in preds)


def ratio(a, b):
    return round(a / b, 3) if b else None


def score(cases, results):
    """cases：標註；results：{case id: detect.analyze 的輸出}。"""
    n = Counter(); failures = []
    dec = {s: Counter() for s in ("noone", "free2")}
    for c in cases:
        r = results[c["id"]]
        preds = r["mushrooms"] if r["status"] == "map" else []
        n["images"] += 1
        n["view_ok"] += (r["status"] == "map") == (c["view"] == "map")
        if (r["status"] == "map") != (c["view"] == "map"):
            failures.append(f"{c['id']}: 畫面判斷錯，應為 {c['view']}，偵測為 {r['status']}")
        pairs, missed, extra = match(c["mushrooms"], preds, c["ignore"])
        n["tp"] += len(pairs); n["fn"] += len(missed); n["fp"] += len(extra)
        for l in missed:
            failures.append(f"{c['id']}: 漏抓 {l['size']} 人數{l['people']} @({l['x']},{l['y']})")
        for p in extra:
            failures.append(f"{c['id']}: 誤報 {p['size']} @({p['x']},{p['y']})")
        for l, p in pairs:
            n["size_ok"] += l["size"] == p["size"]
            n["people_ok"] += l["people"] == p["people"]
            if l["size"] != p["size"]:
                failures.append(f"{c['id']}: 尺寸錯，應為 {l['size']}，偵測為 {p['size']} @({l['x']},{l['y']})")
            if l["people"] != p["people"]:
                failures.append(f"{c['id']}: 人數錯，應為 {l['people']}，偵測為 {p['people']} @({l['x']},{l['y']})")
        for s, k in dec.items():
            d = decision(c, preds, s)
            if d:
                k["tp" if all(d) else "fn" if d[0] else "fp" if d[1] else "tn"] += 1
    return {
        "images": n["images"], "labelled_mushrooms": n["tp"] + n["fn"],
        "tp": n["tp"], "fp": n["fp"], "fn": n["fn"],
        "precision": ratio(n["tp"], n["tp"] + n["fp"]), "recall": ratio(n["tp"], n["tp"] + n["fn"]),
        "view_accuracy": ratio(n["view_ok"], n["images"]),
        "size_accuracy": ratio(n["size_ok"], n["tp"]), "people_accuracy": ratio(n["people_ok"], n["tp"]),
        "decisions": {s: {x: k[x] for x in ("tp", "fp", "fn", "tn")} for s, k in dec.items()},
        "failures": failures,
    }


def regressions(current, baseline):
    """和基準比，回傳變差的項目。漏抓/誤報變多，或任一正確率下降，都算退步。"""
    bad = []
    for group, base in baseline.items():
        cur = current.get(group)
        if cur is None:
            bad.append(f"{group}: 這次沒有評估到"); continue
        if cur["images"] != base["images"] or cur["labelled_mushrooms"] != base["labelled_mushrooms"]:
            bad.append(f"{group}: 標註集已改變，請用 --update-baseline 重建基準"); continue
        for k in ("fp", "fn"):
            if cur[k] > base[k]:
                bad.append(f"{group}: {k} {base[k]} → {cur[k]}")
        for k in ("view_accuracy", "size_accuracy", "people_accuracy"):
            if base[k] is not None and (cur[k] is None or cur[k] < base[k]):
                bad.append(f"{group}: {k} {base[k]} → {cur[k]}")
    return bad
