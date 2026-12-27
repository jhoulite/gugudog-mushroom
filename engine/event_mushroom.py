#!/usr/bin/env python3
"""活動菇圖鑑：用名稱切換偵測設定。只用標準函式庫。

  event_mushroom.py                 列出圖鑑
  event_mushroom.py 奇異蘑菇         切換（也可用「12」或「12月」）；會先備份目前設定
"""
import json
import os
import re
import shutil
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROFILE = HERE / "mushroom_profile.json"
CATALOG = HERE / "event_mushrooms.json"
STORE = HERE / "event_profiles"


def _slot(month):
    return STORE / f"{int(month):02d}.json"


def catalog():
    d = json.loads(CATALOG.read_text())["months"]
    active = None
    if PROFILE.exists():
        active = (json.loads(PROFILE.read_text()).get("month") or "")[-2:]
    return [{"month": int(m), "name": v["name"], "look": v["look"],
             "calibrated": _slot(m).exists(), "active": m == active} for m, v in sorted(d.items())]


def find(name):
    items, key = catalog(), name.strip()
    n = re.fullmatch(r"(\d{1,2})\s*月?", key)
    hit = [i for i in items if (n and i["month"] == int(n[1])) or (i["name"] and i["name"] == key)]
    if not hit:
        known = "、".join(i["name"] or f"{i['month']}月（名稱未填）" for i in items)
        raise ValueError(f"圖鑑裡沒有「{name}」。目前有：{known}")
    return hit[0]


def backup(path):
    if not path.exists():
        return None
    b = path.with_name(f"{path.name}.bak-{time.strftime('%Y%m%d-%H%M%S')}-{time.time_ns() % 1000000:06d}")
    shutil.copy2(path, b)
    return str(b)


def _install(src, dst):
    tmp = dst.with_name(dst.name + ".tmp")
    shutil.copyfile(src, tmp)
    os.replace(tmp, dst)          # 換檔是原子的，掃描中讀到的一定是完整設定


def archive(src):
    """把校準好的設定收進圖鑑（依 month 欄位），明年同月可直接用名稱切換。"""
    month = json.loads(Path(src).read_text())["month"][-2:]
    STORE.mkdir(exist_ok=True)
    old = backup(_slot(month))
    _install(src, _slot(month))
    return {"month": int(month), "replaced_backup": old}


def switch(name):
    item = find(name)
    label = item["name"] or f"{item['month']}月活動菇"
    if not item["calibrated"]:
        raise ValueError(f"「{label}」還沒校準過，不能切換。需要「巨大」與「一般」且沒人打的截圖各一張。")
    old = backup(PROFILE)
    _install(_slot(item["month"]), PROFILE)
    return {"switched_to": label, "month": item["month"], "backup": old}


def main():
    try:
        if len(sys.argv) > 1:
            r = switch(sys.argv[1]); print(f"✅ 已切換成「{r['switched_to']}」。備份：{r['backup'] or '無'}")
        else:
            for i in catalog():
                print(f"{i['month']:>2}月  {i['name'] or '（名稱未填）'}  {'已校準' if i['calibrated'] else '待校準'}"
                      f"{'  ←使用中' if i['active'] else ''}  {i['look']}")
    except ValueError as e:
        print(f"❌ {e}", file=sys.stderr); return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
