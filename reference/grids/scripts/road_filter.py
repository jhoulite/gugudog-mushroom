"""只保留距道路 ≤ DIST 公尺的座標點。

用法：python3 road_filter.py roads.npz ../hokkaido_cities [輸出資料夾]
（不給輸出資料夾 = 只印各道路定義的保留比例；需 shapely、numpy）

輸入：<縣>_cities/*.txt（make_city_grids.py 產生）+ roads.npz（extract_roads.py 由 OSM 抽出）
距離：每市以市中心緯度做等距圓柱投影（公尺），STRtree 找最近道路。
"""
import csv, os, sys
import numpy as np
import shapely
from shapely import STRtree

ROADS, SRC, OUT = sys.argv[1], sys.argv[2], (sys.argv[3] if len(sys.argv) > 3 else None)
DIST = 1000.0

MAIN = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential",
        "living_street", "pedestrian", "motorway_link", "trunk_link", "primary_link",
        "secondary_link", "tertiary_link"}
VARIANTS = {   # 名稱 -> 算「道路」的等級
    "main": MAIN,                                        # 一般道路
    "+service": MAIN | {"service"},                      # + 停車場/私道/設施內道路
    "+track": MAIN | {"service", "track"},               # + 農道/林道
    "all": None,                                         # 所有 highway（含步道、山徑）（預設輸出）
}
DEFAULT = "all"

r = np.load(ROADS)
xy, off, cls, tun = r["xy"], r["off"], r["cls"], r["tun"]
starts, ends = off[:-1], off[1:]
surface = tun != "yes"          # 地下隧道不算（山裡隧道上方沒人）
# 每條 way 的外框，方便按市裁切
wminx = np.minimum.reduceat(xy[:, 0], starts); wmaxx = np.maximum.reduceat(xy[:, 0], starts)
wminy = np.minimum.reduceat(xy[:, 1], starts); wmaxy = np.maximum.reduceat(xy[:, 1], starts)


def scale(lat0):
    p = np.radians(lat0)
    return (111412.84 * np.cos(p) - 93.5 * np.cos(3 * p),
            111132.954 - 559.822 * np.cos(2 * p) + 1.175 * np.cos(4 * p))


def near_mask(lat, lon, allowed):
    lat0, lon0 = (lat.min() + lat.max()) / 2, (lon.min() + lon.max()) / 2
    kx, ky = scale(lat0)
    pad_x, pad_y = DIST / kx * 1.05, DIST / ky * 1.05
    sel = surface & (wmaxx >= lon.min() - pad_x) & (wminx <= lon.max() + pad_x) \
                  & (wmaxy >= lat.min() - pad_y) & (wminy <= lat.max() + pad_y)
    if allowed is not None:
        sel &= np.isin(cls, list(allowed))
    ids = np.nonzero(sel)[0]
    if ids.size == 0:
        return np.zeros(len(lat), bool)
    pieces = [xy[starts[i]:ends[i]] for i in ids]
    coords = np.concatenate(pieces)
    pxy = np.column_stack([(coords[:, 0] - lon0) * kx, (coords[:, 1] - lat0) * ky])
    lines = shapely.linestrings(pxy, indices=np.repeat(np.arange(len(pieces)), [len(p) for p in pieces]))
    pts = shapely.points((lon - lon0) * kx, (lat - lat0) * ky)
    hit = STRtree(lines).query_nearest(pts, max_distance=DIST, return_distance=False, all_matches=False)[0]
    m = np.zeros(len(lat), bool)
    m[hit] = True
    return m


rows = list(csv.DictReader(open(os.path.join(SRC, "_index.tsv"), encoding="utf-8"), delimiter="\t"))
if OUT:
    os.makedirs(OUT, exist_ok=True)
tot = {k: 0 for k in VARIANTS}; tot_in = 0; out_rows = []
print(f"{'市':<6}{'原':>6}" + "".join(f"{k:>10}" for k in VARIANTS))
for row in rows:
    lines_txt = open(os.path.join(SRC, row["file"]), encoding="utf-8").read().splitlines()
    a = np.array([[float(v) for v in l.split(",")] for l in lines_txt])
    lat, lon = a[:, 0], a[:, 1]
    res = {k: near_mask(lat, lon, v) for k, v in VARIANTS.items()}
    tot_in += len(lat)
    for k in VARIANTS:
        tot[k] += int(res[k].sum())
    print(f"{row['name']:<6}{len(lat):>6}" + "".join(f"{res[k].sum():>6} {res[k].mean():>3.0%}" for k in VARIANTS))
    if OUT:
        keep = res[DEFAULT]
        kept = [l for l, k in zip(lines_txt, keep) if k]
        with open(os.path.join(OUT, row["file"]), "w", encoding="utf-8") as fp:
            fp.writelines(l + "\n" for l in kept)
        out_rows.append([row["code"], row["name"], row["roman"], str(len(lat)), str(len(kept)), row["file"]]
                        + ([row["region"]] if "region" in row else []))   # 澳洲表多一欄所屬都會區
print(f"{'合計':<6}{tot_in:>6}" + "".join(f"{tot[k]:>6} {tot[k]/tot_in:>3.0%}" for k in VARIANTS))
if OUT:
    with open(os.path.join(OUT, "_index.tsv"), "w", encoding="utf-8") as fp:
        fp.write("code\tname\troman\tpoints_before\tpoints_after\tfile" + ("\tregion" if "region" in rows[0] else "") + "\n")
        fp.writelines("\t".join(r) + "\n" for r in out_rows)
