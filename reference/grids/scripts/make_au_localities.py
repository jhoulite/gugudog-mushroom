"""把澳洲各 LGA 的座標點分到市鎮/村落/郊區（ABS Suburbs and Localities，SAL 2021），算每個地方的點數。

用法：python3 make_au_localities.py <australia_cities> <australia_cities_road1km> <輸出.tsv> [點對照.tsv]
      第 4 參數另存每個道路 1 km 內格點屬於哪個地方（lga_code、sal_code、座標），給 make_au_selected.py 用
（ABS 資料下載到 $GEO_CACHE/au（預設 scripts/_geo_cache/au），已存在就不重抓；需 shapely、numpy）

每個點用奇偶規則判斷落在哪個 SAL；邊界簡化造成的縫隙點歸給最近的 SAL。
in_urban_area：該地方一半以上面積在所屬都會區的 SUA（Significant Urban Area）內。
"""
import csv, glob, json, os, subprocess, sys
import numpy as np
import shapely
from shapely import STRtree, make_valid
from shapely.geometry import Polygon, shape

CACHE = os.path.join(os.environ.get("GEO_CACHE") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "_geo_cache"), "au")
FULL, ROAD, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
POINTS_OUT = sys.argv[4] if len(sys.argv) > 4 else None
ABS_GIS = "https://geo.abs.gov.au/arcgis/rest/services"
ABS_API = "https://data.api.abs.gov.au/rest/data"
REGION_SUA = {"Greater Brisbane": "Brisbane", "Greater Perth": "Perth", "Greater Adelaide": "Adelaide",
              "Greater Hobart": "Hobart", "Greater Darwin": "Darwin", "Greater Sydney": "Sydney",
              "Greater Melbourne": "Melbourne", "Australian Capital Territory": "Canberra - Queanbeyan"}


def fetch(name, url, accept=None):
    path = os.path.join(CACHE, name)
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        cmd = ["curl", "-fsSL", "-m", "600", "-o", path, url]   # curl：python.org 版 Python 常缺憑證
        if accept:
            cmd[1:1] = ["-H", f"Accept: {accept}"]
        subprocess.run(cmd, check=True)
    return path


def load_pts(path):
    return np.array([[float(v) for v in l.split(",")] for l in open(path, encoding="utf-8") if l.strip()]).reshape(-1, 2)


sal_pop = {r["REGION"]: int(float(r["OBS_VALUE"])) for r in csv.DictReader(open(fetch(
    "sal_pop_2021.csv", f"{ABS_API}/C21_G01_SAL/3.P_1...?dimensionAtObservation=AllDimensions",
    "application/vnd.sdmx.data+csv"), encoding="utf-8"))}
sua = {f["properties"]["sua_name_2021"]: make_valid(shape(f["geometry"])) for f in json.load(open(fetch(
    "sua_gen.geojson", f"{ABS_GIS}/ASGS2021/SUA/MapServer/0/query?where=1%3D1&outFields=sua_code_2021,sua_name_2021"
    "&returnGeometry=true&maxAllowableOffset=0.002&outSR=4326&f=geojson"), encoding="utf-8"))["features"] if f["geometry"]}

out, point_rows = [], []
for idx in sorted(glob.glob(os.path.join(ROAD, "*", "_index.tsv"))):
    st = os.path.basename(os.path.dirname(idx))
    for row in csv.DictReader(open(idx, encoding="utf-8"), delimiter="\t"):
        full = load_pts(os.path.join(FULL, st, row["file"]))
        road = set(map(tuple, load_pts(os.path.join(ROAD, st, row["file"]))))
        lat, lon = full[:, 0], full[:, 1]
        bb = f"{lon.min() - 0.01},{lat.min() - 0.01},{lon.max() + 0.01},{lat.max() + 0.01}"
        feats = [f for f in json.load(open(fetch(
            f"sal/{row['code']}.geojson",
            f"{ABS_GIS}/ASGS2021/SAL/MapServer/0/query?geometry={bb}&geometryType=esriGeometryEnvelope&inSR=4326"
            "&spatialRel=esriSpatialRelIntersects&outFields=sal_code_2021,sal_name_2021,area_albers_sqkm"
            "&returnGeometry=true&maxAllowableOffset=0.0003&outSR=4326&f=geojson"), encoding="utf-8"))["features"]
            if f["geometry"]]
        # LGA 完整位於一州內，只比對同州的 SAL（代碼首碼 = 州碼）；州界兩側邊界各自簡化，會有重疊或縫隙
        feats = [f for f in feats if f["properties"]["sal_code_2021"][0] == row["code"][0]]
        owner = np.full(len(lat), -1)
        for k, f in enumerate(feats):
            g = f["geometry"]
            polys = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
            par = np.zeros(len(lat), bool)
            for p in polys:
                for r in p:
                    if len(r) < 4:
                        continue
                    R = Polygon(r); x0, y0, x1, y1 = R.bounds
                    ix = np.nonzero((lon >= x0) & (lon <= x1) & (lat >= y0) & (lat <= y1))[0]
                    if ix.size:
                        par[ix] ^= shapely.contains_xy(R, lon[ix], lat[ix])
            owner[(owner < 0) & par] = k
        miss = np.nonzero(owner < 0)[0]
        if miss.size:
            owner[miss] = STRtree([shape(f["geometry"]) for f in feats]).query_nearest(
                shapely.points(lon[miss], lat[miss]), all_matches=False)[1]
        cnt = {}
        for i, k in enumerate(owner):
            on_road = (lat[i], lon[i]) in road
            c = cnt.setdefault(int(k), [0, 0]); c[0] += 1; c[1] += on_road
            if POINTS_OUT and on_road:
                point_rows.append(f"{row['code']}\t{feats[k]['properties']['sal_code_2021']}\t{lat[i]:.3f}, {lon[i]:.3f}\n")
        urban_poly = sua.get(REGION_SUA.get(row["region"], row["region"]))
        for k, (nf, nr) in cnt.items():
            p = feats[k]["properties"]; g = make_valid(shape(feats[k]["geometry"]))
            urban = bool(urban_poly is not None and g.intersects(urban_poly)
                         and g.intersection(urban_poly).area / g.area >= 0.5)
            out.append([st, row["region"], row["code"], row["name"], p["sal_code_2021"], p["sal_name_2021"],
                        sal_pop.get(p["sal_code_2021"], 0), "yes" if urban else "no", nr, nf])
        print(f"{st:<4}{row['name']:<32}{len(cnt):>4} 地方 {int(row['points_after']):>6} 點" + (f"（{miss.size} 點歸最近）" if miss.size else ""))

out.sort(key=lambda r: (r[1], r[3], -r[8], r[5]))
with open(OUT, "w", encoding="utf-8") as fp:
    fp.write("state\tregion\tlga_code\tlga\tsal_code\tlocality\tpopulation_2021\tin_urban_area\tpoints_road1km\tpoints_full\n")
    fp.writelines("\t".join(map(str, r)) + "\n" for r in out)
if POINTS_OUT:
    with open(POINTS_OUT, "w", encoding="utf-8") as fp:
        fp.write("lga_code\tsal_code\tpoint\n"); fp.writelines(point_rows)
print("rows", len(out), "road1km", sum(r[8] for r in out), "full", sum(r[9] for r in out))
