"""剪枝後變成 0 點的地方：從 App 清單和專案資料夾移除（檔案移到垃圾桶，萬一刪錯可以救回）。

用法：python3 remove_empty_pruned.py <reference/grids> [--dry-run]
  --dry-run  只列出會移除哪些，不動檔案

處理對象（精簡表裡沒有任何座標 = 0 點）：
  城鎮型：<國家>_towns_pruned/<城市>/<檔>.txt
          → 精簡表 + 原始表 <國家>_towns/<城市>/<檔>.txt 移到垃圾桶，並從 <國家>_towns/_catalog.tsv 刪掉該列
  日本各市：<前綴>_cities_road1km_pruned/<檔>.txt
          → 精簡表 + 原始表 <前綴>_cities_road1km/<檔>.txt 移到垃圾桶
還有 prune_coords.sh 在跑（剪枝進行中）時不動任何檔案；之前中斷留下的舊 .partial 只列出、不處理。
環境變數 TRASH_DIR 可改放別處（測試用），預設 ~/.Trash。
注意：之後重跑 make_*_towns.py / make_city_grids.py 會把移除的地方再產生回來。
"""
import glob, os, shutil, subprocess, sys, time

GRIDS = os.path.abspath(sys.argv[1])
DRY = "--dry-run" in sys.argv


def coord_count(path):
    """跟 App 的 RegionCatalog.countLines 同規則：含數字的行才算座標。"""
    with open(path, encoding="utf-8") as fp:
        return sum(1 for l in fp if any(c.isdigit() for c in l))


partials = glob.glob(os.path.join(GRIDS, "*_pruned", "**", "*.partial"), recursive=True)
targets = []   # (精簡表, 原始表, 目錄檔或 None, 目錄裡的 file 欄位)
for pdir in sorted(glob.glob(os.path.join(GRIDS, "*_pruned"))):
    src_dir = pdir[: -len("_pruned")]
    catalog = os.path.join(src_dir, "_catalog.tsv")
    for p in sorted(glob.glob(os.path.join(pdir, "**", "*.txt"), recursive=True)):
        if coord_count(p) > 0:
            continue
        rel = os.path.relpath(p, pdir)
        targets.append((p, os.path.join(src_dir, rel), catalog if os.path.exists(catalog) else None, rel))

for p, orig, cat, rel in targets:
    print(f"{os.path.relpath(p, GRIDS)}  （原始表 {coord_count(orig) if os.path.exists(orig) else '不存在'} 點）")
print(f"共 {len(targets)} 個 0 點的地方")
# 只看寫到這個 grids 資料夾的剪枝程式（prune_coords.sh 的 --out 指向這裡）
ps = subprocess.run(["ps", "-axo", "command"], capture_output=True, text=True).stdout.splitlines()
running = any("prune_coords.sh" in c and GRIDS + os.sep in c for c in ps)
if partials:
    print(("剪枝中的半成品：" if running else "之前中斷留下的半成品（不處理）：")
          + "、".join(os.path.relpath(x, GRIDS) for x in partials))
if DRY or not targets:
    sys.exit(0)
if running:
    sys.exit("剪枝進行中，先不動檔案；等剪完再跑一次。")

trash = os.path.join(os.environ.get("TRASH_DIR") or os.path.expanduser("~/.Trash"),
                     time.strftime("gugudog_0點地方_%Y%m%d_%H%M%S"))
drop_rows = {}
for p, orig, cat, rel in targets:
    for f in (p, orig):
        if os.path.exists(f):
            dest = os.path.join(trash, os.path.relpath(f, GRIDS))
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            shutil.move(f, dest)
    if cat:
        drop_rows.setdefault(cat, set()).add(rel)

for cat, rels in drop_rows.items():
    with open(cat, encoding="utf-8") as fp:   # 純文字逐行處理（App 也是直接用 tab 切，不認引號）
        rows = [l.rstrip("\n").split("\t") for l in fp if l.strip()]
    kept = [rows[0]] + [r for r in rows[1:] if r[3] not in rels]
    with open(cat, "w", encoding="utf-8") as fp:
        fp.writelines("\t".join(r) + "\n" for r in kept)
    print(f"{os.path.relpath(cat, GRIDS)}：刪掉 {len(rows) - len(kept)} 列")

# 移完後空掉的城市子資料夾一併清掉
for pdir in glob.glob(os.path.join(GRIDS, "*_pruned")):
    for d, subs, files in sorted(os.walk(pdir), reverse=True):
        if d != pdir and not subs and not files:
            os.rmdir(d)
print(f"已移到垃圾桶：{trash}")
