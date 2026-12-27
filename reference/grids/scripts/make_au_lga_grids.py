"""澳洲「首府都會區 + 主要區域城市」的 LGA（Local Government Area，市級區域）座標表。

用法：python3 -m pip install shapely numpy
      python3 make_au_lga_grids.py <輸出資料夾>      # 例：../australia_cities
（ABS 邊界/人口自動下載到 $GEO_CACHE/au（預設 scripts/_geo_cache/au），已存在就不重抓）

選區規則（資料皆來自澳洲統計局 ABS）：
  A. LGA 面積 ≥50% 落在八大首府 GCCSA（Greater Sydney…Greater Darwin、ACT）內；或
  B. 與「人口 ≥5 萬的 SUA（Significant Urban Area，2021 普查）」重疊 ≥ 該 SUA 面積 5%，且 LGA 人口（2024 ERP）≥ 1.5 萬；或
  C. LGA 面積 ≥50% 落在人口 ≥5 萬的 SUA 內（小而全是市區的 LGA，如 Queenscliffe、Noosa）
  B 的人口門檻用來排除「SUA 只碰到一角的大片內陸 LGA」（如 Wentworth：2.6 萬 km²、7 千人）。
  最後排除 EXCLUDE_REGIONS（大雪梨、大墨爾本，含 Central Coast、Blue Mountains、Mitchell 等外圍 LGA）
  和 EXCLUDE_STATES（西澳、北領地，只留東半邊）。

格點與日本各表同一套（錨點 45.523N / 139.820E，間距 0.008）往南延伸；
每州一個子資料夾，逐列（北→南）逐欄（西→東），一行一組「緯度, 經度」，3 位小數。
"""
import csv, json, math, os, re, subprocess, sys
import numpy as np
import shapely
from shapely import make_valid
from shapely.geometry import Polygon, shape

CACHE = os.path.join(os.environ.get("GEO_CACHE") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "_geo_cache"), "au")
OUT = sys.argv[1]
STEP = 0.008
LAT0, LON0 = 45.523, 139.820
SUA_MIN_POP, LGA_MIN_POP = 50000, 15000
EXCLUDE_REGIONS = {"Greater Sydney", "Greater Melbourne"}   # 熱門時段人多、很難找到菇，整區不收
EXCLUDE_STATES = {"5", "7"}   # 只留東半邊（約東經 133° 以東）：不收西澳（伯斯、班伯里）、北領地（達爾文）

ABS_GIS = "https://geo.abs.gov.au/arcgis/rest/services"
ABS_API = "https://data.api.abs.gov.au/rest/data"
STATES = {"1": "NSW", "2": "VIC", "3": "QLD", "4": "SA", "5": "WA", "6": "TAS", "7": "NT", "8": "ACT"}
CAPITALS = {"Greater Sydney", "Greater Melbourne", "Greater Brisbane", "Greater Adelaide", "Greater Perth",
            "Greater Hobart", "Greater Darwin", "Australian Capital Territory"}
SUA_TO_CAPITAL = {"Sydney": "Greater Sydney", "Melbourne": "Greater Melbourne", "Brisbane": "Greater Brisbane",
                  "Adelaide": "Greater Adelaide", "Perth": "Greater Perth", "Hobart": "Greater Hobart",
                  "Darwin": "Greater Darwin"}


def fetch(name, url, accept=None):
    path = os.path.join(CACHE, name)
    if not os.path.exists(path):
        os.makedirs(CACHE, exist_ok=True)
        cmd = ["curl", "-fsSL", "-m", "600", "-o", path, url]   # curl：python.org 版 Python 常缺憑證
        if accept:
            cmd[1:1] = ["-H", f"Accept: {accept}"]
        subprocess.run(cmd, check=True)
    return path


def gis(layer, where, fields, offset, name):
    q = (f"{ABS_GIS}/{layer}/MapServer/0/query?where={where}&outFields={fields}"
         f"&returnGeometry=true&maxAllowableOffset={offset}&outSR=4326&f=geojson")
    return json.load(open(fetch(name, q), encoding="utf-8"))["features"]


def sdmx_csv(name, flow, key):
    p = fetch(name, f"{ABS_API}/{flow}/{key}?dimensionAtObservation=AllDimensions", "application/vnd.sdmx.data+csv")
    return list(csv.DictReader(open(p, encoding="utf-8")))


# ---------- 1. 選區（用簡化邊界算重疊比例） ----------
sua_pop = {r["REGION"]: int(float(r["OBS_VALUE"])) for r in sdmx_csv("sua_pop_2021.csv", "C21_G01_SUA", "3.P_1...")}
lga_pop = {r["REGION"]: int(float(r["OBS_VALUE"])) for r in sdmx_csv("lga_pop_2024.csv", "ERP_LGA2024", "all")
           if r["REGION_TYPE"] == "LGA2024" and r["TIME_PERIOD"] == "2024"}
caps = [(f["properties"]["gccsa_name_2021"], make_valid(shape(f["geometry"])))
        for f in gis("ASGS2021/GCCSA", "1%3D1", "gccsa_name_2021", 0.005, "gccsa_gen.geojson")
        if f["properties"]["gccsa_name_2021"] in CAPITALS]
big_sua = [(f["properties"]["sua_name_2021"], make_valid(shape(f["geometry"])))
           for f in gis("ASGS2021/SUA", "1%3D1", "sua_code_2021,sua_name_2021", 0.002, "sua_gen.geojson")
           if f["geometry"] and sua_pop.get(f["properties"]["sua_code_2021"], 0) >= SUA_MIN_POP
           and not f["properties"]["sua_name_2021"].startswith("Not in")]

selected = []   # (state_code, lga_code, lga_name, region, pop)
for st in STATES:
    for f in gis("ASGS2024/LGA", f"state_code_2021%3D%27{st}%27", "lga_code_2024,lga_name_2024,area_albers_sqkm",
                 0.002, f"lga_gen_{st}.geojson"):
        if not f["geometry"]:
            continue
        p = f["properties"]; g = make_valid(shape(f["geometry"])); A = g.area
        pop = lga_pop.get(p["lga_code_2024"], 0)
        region = next((n for n, c in caps if g.intersects(c) and g.intersection(c).area / A >= 0.5), None)
        if not region:
            hits = []
            for n, s in big_sua:
                if g.intersects(s):
                    i = g.intersection(s).area
                    if (i / s.area >= 0.05 and pop >= LGA_MIN_POP) or i / A >= 0.5:
                        hits.append((i / s.area, n))
            if hits:
                n = max(hits)[1]
                region = SUA_TO_CAPITAL.get(n, n)
        if region and region not in EXCLUDE_REGIONS and st not in EXCLUDE_STATES:
            selected.append((st, p["lga_code_2024"], p["lga_name_2024"].strip(), region, pop))


# ---------- 2. 精細邊界 + 格點（奇偶規則，同 make_city_grids.py） ----------
def rings_of(geom):
    polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
    return [Polygon(r) for p in polys for r in p if len(r) >= 4]


def grid_in(rings):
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


def slug(name):
    return re.sub(r"[^A-Za-z0-9]+", "_", name).strip("_")


total, seen = 0, set()   # seen：ABS 各區邊界獨立簡化，交界偶有幾公尺重疊；落在交界的點只給第一個 LGA
for st, abbr in STATES.items():
    mine = [s for s in selected if s[0] == st]
    if not mine:
        continue
    codes = ",".join(f"%27{s[1]}%27" for s in mine)
    feats = {f["properties"]["lga_code_2024"]: f["geometry"]
             for f in gis("ASGS2024/LGA", f"lga_code_2024%20IN%20({codes})", "lga_code_2024", 0.0002, f"lga_fine_{st}.geojson")}
    d = os.path.join(OUT, abbr)
    os.makedirs(d, exist_ok=True)
    rows = []
    for _, code, name, region, pop in sorted(mine, key=lambda s: s[1]):
        lat, lon = grid_in(rings_of(feats[code]))
        new = np.array([(a, b) not in seen for a, b in zip(lat, lon)], bool)
        lat, lon = lat[new], lon[new]
        seen.update(zip(lat, lon))
        fn = f"{code}_{slug(name)}.txt"
        with open(os.path.join(d, fn), "w", encoding="utf-8") as fp:
            fp.writelines(f"{a:.3f}, {b:.3f}\n" for a, b in zip(lat, lon))
        rows.append([code, name, slug(name).lower(), str(len(lat))] +
                    [f"{v:.3f}" for v in (lat.min(), lat.max(), lon.min(), lon.max())] + [fn, region, str(pop)])
        total += len(lat)
    with open(os.path.join(d, "_index.tsv"), "w", encoding="utf-8") as fp:
        fp.write("code\tname\troman\tpoints\tlat_min\tlat_max\tlon_min\tlon_max\tfile\tregion\tpopulation_2024\n")
        fp.writelines("\t".join(r) + "\n" for r in rows)
    print(f"{abbr:<4}{len(rows):>4} LGA {sum(int(r[3]) for r in rows):>8} 點")
print("total", len(selected), "LGA", total, "點")
