#!/usr/bin/env python3
"""跑偵測評估集。只用標準函式庫；影像處理交給 engine/venv。

  python3 eval/run_eval.py                         印出報告，和 baseline.json 比，退步則 exit 1
  python3 eval/run_eval.py --update-baseline       接受目前結果為新基準，並重寫 REPORT.md
  python3 eval/run_eval.py --profile 某設定.json    用這份設定評估它所屬月份的圖（不和基準比）
  python3 eval/run_eval.py --widths 552,1440       另外測縮放到這些寬度時結果是否一致
  加 --json 改印 JSON
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import metrics

PY = HERE.parent / "engine/venv/bin/python"
WORKERS = int(os.environ.get("EVAL_WORKERS") or min(4, max(1, (os.cpu_count() or 2) // 2)))   # 留一半核心給別人
RESIZE = ("import cv2,sys,json\n"
          "for s,d,w in json.load(sys.stdin):\n"
          " i=cv2.imread(s); h=round(i.shape[0]*w/i.shape[1])\n"
          " assert cv2.imwrite(d,cv2.resize(i,(w,h),interpolation=cv2.INTER_AREA if w<i.shape[1] else cv2.INTER_CUBIC))\n")


def _run(args, payload, env=None):
    r = subprocess.run([str(PY), *args], input=json.dumps(payload), capture_output=True, text=True, env=env)
    if r.returncode:
        raise RuntimeError(f"偵測引擎失敗：{r.stderr.strip()[-800:]}")
    return r.stdout


def predict(paths, profile):
    # profile=None → 指到不存在的檔，detect.py 會用內建預設（10 月萬聖節橘帽）
    env = {**os.environ, "MUSHROOM_PROFILE": str(profile or HERE / "profiles/none.json")}
    paths = [str(p) for p in paths]
    chunks = [c for c in (paths[i::WORKERS] for i in range(WORKERS)) if c]
    out = {}
    with ThreadPoolExecutor(WORKERS) as pool:   # 每張圖互不相依；一批一個行程
        for r in pool.map(lambda c: json.loads(_run([str(HERE / "predict.py")], c, env)), chunks):
            out.update(r)
    return out


def evaluate(profile_override=None, widths=()):
    data = json.loads((HERE / "labels.json").read_text())
    events = {k: (HERE / v["profile"] if v["profile"] else None) for k, v in data["events"].items()}
    if profile_override:
        month = json.loads(Path(profile_override).read_text()).get("month")
        if month not in events:
            raise ValueError(f"標註集沒有 {month} 的圖，無法評估這份設定。可評估的月份：{', '.join(events)}")
        events = {month: Path(profile_override)}
    groups, robust = {}, {}
    for event, profile in events.items():
        cases = [c for c in data["cases"] if c["event"] == event]
        by_path = predict([HERE / c["image"] for c in cases], profile)
        res = {c["id"]: by_path[str(HERE / c["image"])] for c in cases}
        for origin in sorted({c["origin"] for c in cases}):
            sub = [c for c in cases if c["origin"] == origin]
            groups[f"{event}/{origin}"] = metrics.score(sub, res)
        for w in widths:
            with tempfile.TemporaryDirectory() as tmp:
                dst = {c["id"]: str(Path(tmp) / f"{c['id']}.png") for c in cases}
                _run(["-c", RESIZE], [[str(HERE / c["image"]), dst[c["id"]], w] for c in cases])
                p = predict(dst.values(), profile)
                s = metrics.score(cases, {k: p[v] for k, v in dst.items()})
                robust[f"{event}@{w}px"] = {k: s[k] for k in ("tp", "fp", "fn", "size_accuracy", "people_accuracy")}
    return {"groups": groups, "robustness": robust}


def markdown(out):
    pct = lambda v: "—" if v is None else f"{v:.0%}"
    L = ["| 組別 | 圖 | 活動菇 | 抓到 | 漏抓 | 誤報 | 精確率 | 召回率 | 尺寸 | 人數 | 畫面判斷 |",
         "|---|---|---|---|---|---|---|---|---|---|---|"]
    for g, s in out["groups"].items():
        L.append(f"| {g} | {s['images']} | {s['labelled_mushrooms']} | {s['tp']} | {s['fn']} | {s['fp']} | "
                 f"{pct(s['precision'])} | {pct(s['recall'])} | {pct(s['size_accuracy'])} | "
                 f"{pct(s['people_accuracy'])} | {pct(s['view_accuracy'])} |")
    L += ["", "整張圖是否該回報（tp 正確回報／fp 不該報卻報／fn 該報沒報／tn 正確略過）：", ""]
    for g, s in out["groups"].items():
        for slot, d in s["decisions"].items():
            L.append(f"- {g}，{'沒人打' if slot == 'noone' else '≥2 空位'}：" + "、".join(f"{k} {v}" for k, v in d.items()))
    if out["robustness"]:
        L += ["", "不同解析度（同一批圖縮放後重跑）：", ""]
        L += [f"- {k}：抓到 {v['tp']}、漏抓 {v['fn']}、誤報 {v['fp']}" for k, v in out["robustness"].items()]
    L += ["", "失敗案例：", ""] + ([f"- {f}" for s in out["groups"].values() for f in s["failures"]] or ["- 無"])
    return "\n".join(L)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--profile"); ap.add_argument("--widths", default="")
    ap.add_argument("--update-baseline", action="store_true"); ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    if a.profile and a.update_baseline:
        ap.error("--profile 不能和 --update-baseline 一起用")
    try:
        out = evaluate(a.profile, [int(w) for w in a.widths.split(",") if w])
    except (ValueError, OSError, RuntimeError) as e:
        print(f"評估失敗：{e}", file=sys.stderr); return 2
    base = HERE / "baseline.json"
    if a.update_baseline:
        base.write_text(json.dumps(out["groups"], ensure_ascii=False, indent=1) + "\n")
        (HERE / "REPORT.md").write_text("# 偵測評估報告\n\n由 `run_eval.py --update-baseline` 產生，請勿手改。"
                                        "樣本限制見 [README](README.md)。\n\n" + markdown(out) + "\n")
    out["regressions"] = (metrics.regressions(out["groups"], json.loads(base.read_text()))
                          if base.exists() and not a.profile else [])
    if a.json:
        print(json.dumps(out, ensure_ascii=False))
    else:
        print(markdown(out))
        if out["regressions"]:
            print("\n⚠️ 比基準退步：\n" + "\n".join(f"- {r}" for r in out["regressions"]))
    return 1 if out["regressions"] else 0


if __name__ == "__main__":
    sys.exit(main())
