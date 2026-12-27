"""德國座標表依城區（Stadtteil）分檔：國家 → 城市 → 城區，給 App 的三層分類用。

用法：python3 make_de_towns.py <germany_cities_road1km> <輸出資料夾>     # 例：../germany_towns
（城區邊界經 Overpass 列出、Nominatim 取多邊形，存到 $GEO_CACHE/de；需 shapely、numpy）

輸出：
  <輸出>/<城市資料夾>/<OSM 編號>_<城區>.txt   一行一組「緯度, 經度」，北→南、西→東
  <輸出>/_catalog.tsv                         App 讀這份：大地區名、時區、檔案、城區顯示名、點數
科隆的城區名前面加上所屬行政區（Stadtbezirk），例：Ehrenfeld · Neuehrenfeld。
"""
import csv, json, os, re, subprocess, sys, time
import numpy as np
import shapely
from shapely import STRtree
from shapely.geometry import Polygon, shape

CACHE = os.path.join(os.environ.get("GEO_CACHE") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "_geo_cache"), "de")
SRC, OUT = sys.argv[1], sys.argv[2]
UA = "gugudog-grid-builder/1.0"
TZ = "Europe/Berlin"
CITIES = [  # (AGS, 城市資料夾, App 顯示名, OSM relation, 城區 admin_level, 行政區 admin_level 或 None)
    ("05315000", "Koeln", "科隆 Köln（北萊茵-西發利亞）", 62578, "10", "9"),
    ("08221000", "Heidelberg", "海德堡 Heidelberg（巴登-符騰堡）", 62487, "9", None),
]


def curl(path, args):
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        for attempt in range(4):   # Overpass 忙碌時會回 429/504，等一下再試
            if subprocess.run(["curl", "-fsSL", "-m", "180", "-A", UA, "-o", path] + args).returncode == 0:
                break
            time.sleep(15 * (attempt + 1))
        else:
            sys.exit(f"下載失敗：{args[-1]}")
    return json.load(open(path, encoding="utf-8"))


def subdivisions(rel, level):
    q = (f'[out:json][timeout:90];rel({rel});map_to_area->.a;'
         f'rel(area.a)["boundary"="administrative"]["admin_level"="{level}"];out tags;')
    els = curl(os.path.join(CACHE, f"sub_{rel}_{level}.json"),
               ["--data-urlencode", f"data={q}", "https://overpass-api.de/api/interpreter"])["elements"]
    ids = sorted(e["id"] for e in els)
    feats = []
    for i in range(0, len(ids), 50):   # Nominatim lookup 一次最多 50 筆
        batch = ",".join(f"R{x}" for x in ids[i:i + 50])
        feats += curl(os.path.join(CACHE, f"geom_{rel}_{level}_{i}.geojson"),
                      [f"https://nominatim.openstreetmap.org/lookup?osm_ids={batch}&format=geojson&polygon_geojson=1"])["features"]
    return [(f["properties"]["osm_id"], f["properties"]["name"], f["geometry"]) for f in feats]


def rings_of(geom):
    polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
    return [Polygon(r) for p in polys for r in p if len(r) >= 4]


def assign(lat, lon, geoms):
    """奇偶規則判斷每點落在哪個多邊形；邊界縫隙的點歸最近的。"""
    owner = np.full(len(lat), -1)
    for k, g in enumerate(geoms):
        par = np.zeros(len(lat), bool)
        for r in rings_of(g):
            x0, y0, x1, y1 = r.bounds
            ix = np.nonzero((lon >= x0) & (lon <= x1) & (lat >= y0) & (lat <= y1))[0]
            if ix.size:
                par[ix] ^= shapely.contains_xy(r, lon[ix], lat[ix])
        owner[(owner < 0) & par] = k
    miss = np.nonzero(owner < 0)[0]
    if miss.size:
        owner[miss] = STRtree([shape(g) for g in geoms]).query_nearest(shapely.points(lon[miss], lat[miss]), all_matches=False)[1]
    return owner, miss.size


def slug(s):
    return re.sub(r"[^A-Za-z0-9]+", "_", s.replace("ä", "ae").replace("ö", "oe").replace("ü", "ue").replace("ß", "ss")
                  .replace("Ä", "Ae").replace("Ö", "Oe").replace("Ü", "Ue")).strip("_")


index = {r["code"]: r for r in csv.DictReader(open(os.path.join(SRC, "_index.tsv"), encoding="utf-8"), delimiter="\t")}
catalog = []
for code, folder, display, rel, lv_town, lv_district in CITIES:
    lines = [l.strip() for l in open(os.path.join(SRC, index[code]["file"]), encoding="utf-8") if l.strip()]
    pts = np.array([[float(v) for v in l.split(",")] for l in lines])
    lat, lon = pts[:, 0], pts[:, 1]
    towns = subdivisions(rel, lv_town)
    owner, gaps = assign(lat, lon, [t[2] for t in towns])
    names = [t[1] for t in towns]
    if lv_district:   # 城區名前加所屬行政區（以城區代表點判斷）
        districts = subdivisions(rel, lv_district)
        for k, (_, n, g) in enumerate(towns):
            p = shape(g).representative_point()
            d = next((dn for _, dn, dg in districts if shape(dg).contains(p)), None)
            names[k] = f"{d} · {n}" if d else n
    d = os.path.join(OUT, folder)
    os.makedirs(d, exist_ok=True)
    for k, (oid, _, _) in enumerate(towns):
        kept = [l for l, o in zip(lines, owner) if o == k]
        if not kept:
            continue
        fn = f"{oid}_{slug(names[k])}.txt"
        with open(os.path.join(d, fn), "w", encoding="utf-8") as fp:
            fp.writelines(l + "\n" for l in kept)
        catalog.append([folder, display, TZ, f"{folder}/{fn}", names[k], str(len(kept))])
    print(f"{display}: {len(lines)} 點 → {len(set(owner.tolist()))} 個城區（{gaps} 點在邊界縫隙，歸最近）")

with open(os.path.join(OUT, "_catalog.tsv"), "w", encoding="utf-8") as fp:
    fp.write("region_dir\tregion_name\ttz\tfile\ttown\tpoints\n")
    fp.writelines("\t".join(r) + "\n" for r in catalog)
print("total", sum(int(r[5]) for r in catalog), "點", len(catalog), "個城區")
