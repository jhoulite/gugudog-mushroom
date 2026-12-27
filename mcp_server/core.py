"""MCP 工具背後的邏輯（不依賴 MCP SDK）。影像處理都交給 engine/venv 的行程。"""
from __future__ import annotations

import base64
import json
import os
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(ROOT / "eval"), str(ROOT / "engine")]
import event_mushroom
import metrics
import run_eval

ENGINE = ROOT / "engine"
PROFILE = ENGINE / "mushroom_profile.json"
CANDIDATE = ENGINE / "mushroom_profile.candidate.json"
SAMPLES = ROOT / "reference/event_samples"
LIBRARY = Path.home() / "Pictures/咕咕狗撿菇"
IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp"}
MAX_IMAGES = 50


class UserError(Exception):
    """使用者（或模型）可以自己修正的錯誤，訊息會原樣回傳。"""


def allowed_roots():
    """可讀圖的資料夾。個人截圖資料夾預設不開放，要用 MUSHROOM_MCP_ROOTS（冒號分隔）明確加入。"""
    extra = [Path(p).expanduser() for p in os.environ.get("MUSHROOM_MCP_ROOTS", "").split(":") if p]
    return [p.resolve() for p in (ROOT / "reference", ROOT / "eval/images", LIBRARY, *extra)]


def safe_path(raw, want_dir=False):
    p = Path(raw).expanduser()
    p = (p if p.is_absolute() else ROOT / p).resolve()   # resolve 會展開 .. 與符號連結
    if not any(p.is_relative_to(r) for r in allowed_roots()):
        raise UserError("這個路徑不在允許的資料夾內。可讀：" + "、".join(map(str, allowed_roots()))
                        + "。要開放其他資料夾，請使用者設定 MUSHROOM_MCP_ROOTS。")
    if want_dir:
        if not p.is_dir():
            raise UserError(f"找不到資料夾：{p}")
    elif not p.is_file() or p.suffix.lower() not in IMAGE_EXTS:
        raise UserError(f"找不到圖片：{p}")
    return p


def _simplify(r):
    keep = ("size", "attacked", "people", "free", "x", "y")
    return {"status": r["status"], "reason": r["reason"],
            "mushrooms": [{k: m[k] for k in keep} for m in r["mushrooms"]]}


def analyze(path):
    p = safe_path(path)
    return {"image": str(p), **_simplify(run_eval.predict([p], PROFILE)[str(p)])}


def _wanted(m, size, slot):
    if size != "any" and m["size"] != size:
        return False
    return slot == "any" or metrics.passes(slot, m["people"], m["attacked"])


def scan_folder(folder, size="any", slot="any", limit=20):
    d = safe_path(folder, want_dir=True)
    limit = max(1, min(limit, MAX_IMAGES))
    # 逐檔再驗一次：資料夾裡可能有指到外面的符號連結
    files = [f for f in sorted(d.iterdir()) if f.suffix.lower() in IMAGE_EXTS and f.is_file()
             and any(f.resolve().is_relative_to(r) for r in allowed_roots())]
    res = run_eval.predict(files[:limit], PROFILE) if files else {}
    hits = []
    for f in files[:limit]:
        ms = [m for m in _simplify(res[str(f)])["mushrooms"] if _wanted(m, size, slot)]
        if ms:
            hits.append({"image": str(f), "mushrooms": ms})
    return {"folder": str(d), "analyzed": min(len(files), limit), "not_analyzed": max(0, len(files) - limit),
            "not_a_map": sum(r["status"] != "map" for r in res.values()), "matches": hits}


ANNOTATE = """
import base64, cv2, json, sys
p, ms = json.load(sys.stdin)
i = cv2.imread(p); i = cv2.resize(i, (1080, round(i.shape[0]*1080/i.shape[1])))
for n, m in enumerate(ms, 1):
    c = (0, 140, 255) if m["attacked"] else (0, 200, 0)
    cv2.circle(i, (m["x"], m["y"]), 95, c, 5)
    cv2.putText(i, f"{n} {m['size']} N={m['people'] if m['people'] is not None else '?'}", (max(5, m["x"]-95), max(30, m["y"]-105)), 0, 1.1, c, 3)
i = cv2.resize(i, None, fx=.7, fy=.7, interpolation=cv2.INTER_AREA)
sys.stdout.write(base64.b64encode(cv2.imencode(".jpg", i, [1, 80])[1]).decode())
"""


def annotate(path):
    r = analyze(path)
    return base64.b64decode(run_eval._run(["-c", ANNOTATE], [r["image"], r["mushrooms"]])), r


def load_history():
    f = LIBRARY / "history.json"
    if not f.exists():
        raise UserError(f"還沒有歷史紀錄：{f}")
    try:
        d = json.loads(f.read_text())
    except json.JSONDecodeError as e:
        raise UserError(f"歷史紀錄檔格式損壞：{e}")
    return d if isinstance(d, list) else d.get("records", [])


def search_history(size="any", min_free=0, source="", since="", limit=20):
    if since and not re.fullmatch(r"\d{4}-\d{2}(-\d{2})?", since):
        raise UserError("since 請用 YYYY-MM 或 YYYY-MM-DD。")
    recs = load_history()
    hit = [r for r in recs
           if (size == "any" or size in r["sizes"])
           and (min_free <= 0 or (r.get("free") is not None and r["free"] >= min_free))
           and source.lower() in r["source"].lower() and r["foundAt"] >= since]
    hit.sort(key=lambda r: r["foundAt"], reverse=True)
    keys = ("coord", "sizes", "count", "attacked", "free", "source", "mode", "foundAt")
    return {"total_records": len(recs), "matched": len(hit),
            "by_month": dict(sorted(Counter(r["foundAt"][:7] for r in hit).items())),
            "by_size": dict(Counter(s for r in hit for s in r["sizes"])),
            "records": [{**{k: r.get(k) for k in keys}, "image_exists": Path(r["imagePath"]).exists()}
                        for r in hit[:max(1, min(limit, 100))]],
            "note": "紀錄是當時的狀態；人數與空位會隨時間改變。"}


def profile_info():
    read = lambda p: json.loads(p.read_text()) if p.exists() else None
    months = sorted(p.name for p in SAMPLES.iterdir() if p.is_dir()) if SAMPLES.is_dir() else []
    return {"current": read(PROFILE), "candidate": read(CANDIDATE), "sample_months": months}


def calibrate(month):
    if not re.fullmatch(r"\d{4}-(0[1-9]|1[0-2])", month):
        raise UserError("month 請用 YYYY-MM。")
    d = SAMPLES / month
    if not d.is_dir():
        raise UserError(f"沒有 {month} 的樣本。現有：{'、'.join(profile_info()['sample_months']) or '無'}")
    tmp = CANDIDATE.with_suffix(".tmp")
    r = subprocess.run([str(run_eval.PY), str(ENGINE / "calibrate.py"), str(d), "--out", str(tmp)],
                       capture_output=True, text=True, timeout=120)
    lines = [l for l in r.stdout.splitlines() if l.startswith("RESULT ")]
    res = json.loads(lines[-1][7:]) if lines else {}
    if r.returncode or not res.get("ok"):
        tmp.unlink(missing_ok=True)
        raise UserError(f"校準失敗：{res.get('error') or r.stderr.strip()[-500:]}")
    os.replace(tmp, CANDIDATE)      # 成功才換掉舊候選
    new, old = json.loads(CANDIDATE.read_text()), profile_info()["current"] or {}
    skip = {"updated", "note"}
    diff = {k: {"current": old.get(k), "candidate": new.get(k)}
            for k in sorted((set(new) | set(old)) - skip) if old.get(k) != new.get(k)}
    return {"month": month, "candidate": str(CANDIDATE), "changes_vs_current": diff,
            "applied": False, "next": "用 run_evaluation(profile='candidate') 檢查，再請使用者決定是否套用。"}


def evaluate(profile="frozen"):
    path = {"frozen": None, "current": PROFILE, "candidate": CANDIDATE}[profile]
    if path and not path.exists():
        raise UserError(f"沒有 {profile} 設定檔。" + ("請先執行 calibrate。" if profile == "candidate" else ""))
    try:
        out = run_eval.evaluate(path)
    except ValueError as e:
        raise UserError(str(e))
    base = json.loads((ROOT / "eval/baseline.json").read_text())
    base = {k: v for k, v in base.items() if k in out["groups"]} if path else base
    return {"profile": profile, "groups": out["groups"],
            "regressions": metrics.regressions(out["groups"], base),
            "caveat": "樣本很少；calibration 與 reference 組的圖曾用來調參數，不能代表實際表現。"}


def apply_candidate():
    if not CANDIDATE.exists():
        raise UserError("沒有候選設定。請先執行 calibrate。")
    backup = event_mushroom.backup(PROFILE)
    saved = event_mushroom.archive(CANDIDATE)
    os.replace(CANDIDATE, PROFILE)
    return {"applied": True, "profile": str(PROFILE), "backup": backup, "catalog": saved}


def list_events():
    return {"events": event_mushroom.catalog()}


def switch_event(name):
    try:
        return event_mushroom.switch(name)
    except ValueError as e:
        raise UserError(str(e))
