"""德國城市座標表：OpenStreetMap 行政邊界（經 Nominatim 取得）+ 0.008 格點。

用法：python3 -m pip install shapely numpy
      python3 make_de_city_grids.py <輸出資料夾>      # 例：../germany_cities
（邊界自動下載到 $GEO_CACHE/de（預設 scripts/_geo_cache/de），已存在就不重抓）

格點與日本、澳洲各表同一套（錨點 45.523N / 139.820E，間距 0.008）延伸過來，
逐列（緯度北→南）逐欄（經度西→東），一行一組「緯度, 經度」，3 位小數。
"""
import json, os, subprocess, sys
import numpy as np
import shapely
from shapely.geometry import Polygon

CACHE = os.path.join(os.environ.get("GEO_CACHE") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "_geo_cache"), "de")
OUT = sys.argv[1]
STEP = 0.008
LAT0, LON0 = 45.523, 139.820

CITIES = [  # (AGS 官方代碼, 名稱, 羅馬拼音, OSM relation id)
    ("08221000", "Heidelberg", "heidelberg", 62487),
    ("05315000", "Köln", "koeln", 62578),
]


def boundary(rel):
    path = os.path.join(CACHE, f"R{rel}.geojson")
    if not os.path.exists(path):
        os.makedirs(CACHE, exist_ok=True)
        subprocess.run(["curl", "-fsSL", "-m", "120", "-A", "gugudog-grid-builder/1.0", "-o", path,
                        f"https://nominatim.openstreetmap.org/lookup?osm_ids=R{rel}&format=geojson&polygon_geojson=1"],
                       check=True)   # curl：python.org 版 Python 常缺憑證
    feats = json.load(open(path, encoding="utf-8"))["features"]
    assert len(feats) == 1, (rel, len(feats))
    return feats[0]["geometry"]


def grid_in(geom):
    """奇偶規則：點被奇數個環包住 = 在市內（外環、內洞、飛地都能正確處理）。"""
    polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
    rings = [Polygon(r) for p in polys for r in p if len(r) >= 4]
    b = np.array([r.bounds for r in rings])
    minx, miny, maxx, maxy = b[:, 0].min(), b[:, 1].min(), b[:, 2].max(), b[:, 3].max()
    i0 = int(np.floor((LAT0 - maxy) / STEP)); i1 = int(np.ceil((LAT0 - miny) / STEP))
    j0 = int(np.floor((minx - LON0) / STEP)); j1 = int(np.ceil((maxx - LON0) / STEP))
    ii, jj = np.meshgrid(np.arange(i0, i1 + 1), np.arange(j0, j1 + 1), indexing="ij")
    lat = np.round(LAT0 - ii * STEP, 3).ravel()
    lon = np.round(LON0 + jj * STEP, 3).ravel()
    par = np.zeros(len(lat), bool)
    for r in rings:
        rx0, ry0, rx1, ry1 = r.bounds
        idx = np.nonzero((lon >= rx0) & (lon <= rx1) & (lat >= ry0) & (lat <= ry1))[0]
        if idx.size:
            par[idx] ^= shapely.contains_xy(r, lon[idx], lat[idx])
    return lat[par], lon[par]


os.makedirs(OUT, exist_ok=True)
rows = []
for code, name, roman, rel in CITIES:
    lat, lon = grid_in(boundary(rel))
    fn = f"{code}_{name}_{roman}.txt"
    with open(os.path.join(OUT, fn), "w", encoding="utf-8") as fp:
        fp.writelines(f"{a:.3f}, {b:.3f}\n" for a, b in zip(lat, lon))
    rows.append([code, name, roman, str(len(lat))] + [f"{v:.3f}" for v in (lat.min(), lat.max(), lon.min(), lon.max())] + [fn])
    print(f"{code} {name:<12}{len(lat):>6}")
with open(os.path.join(OUT, "_index.tsv"), "w", encoding="utf-8") as fp:
    fp.write("code\tname\troman\tpoints\tlat_min\tlat_max\tlon_min\tlon_max\tfile\n")
    fp.writelines("\t".join(r) + "\n" for r in rows)
