"""台灣鄉鎮市區座標表：內政部鄉鎮市區界(WGS84) + 0.008 格點 + 道路 1km 過濾 → 城鎮型三層結構。

用法：
  python3 make_tw_towns.py <city.geo.json> <輸出資料夾> [roads.npz]
  - 給 roads.npz → 只留距道路 ≤1km 的點（排除道路外）；不給 → 全格點（測試/預覽用）。
  - 「排除海面」由行政區多邊形包含判斷自然達成（點只會落在陸地鄉鎮界內；外島各縣仍保留）。
輸出（給 App 三層分類：國家=台灣 → 大地區=縣市 → 小地區=鄉鎮市區）：
  <輸出>/<縣市ascii>/<TOWNCODE>_<鄉鎮市區>.txt   一行一組「緯度, 經度」，北→南、西→東、3 位小數
  <輸出>/_catalog.tsv                            region_dir region_name tz file town points
剔除（使用者指定；綁縣市因為同名區可能在多縣市）：臺北市 大安區/松山區/信義區、臺南市 中西區。
格點錨點與全專案一致：45.523N/139.820E、間距 0.008（對齊日本等既有表）。
邊界來源：kiang/taiwan_basecode city.geo.json（內政部 TOWN 界、WGS84）。道路：road_filter.py 同法。
"""
import csv, json, os, sys
import numpy as np
import shapely
from shapely import STRtree
from shapely.geometry import Polygon

GEOJSON, OUT = sys.argv[1], sys.argv[2]
ROADS = sys.argv[3] if len(sys.argv) > 3 else None
STEP = 0.008
LAT0, LON0 = 45.523, 139.820   # 全專案共用格點錨點（最北列、最西欄）
TZ = "Asia/Taipei"
DIST = 1000.0                   # 道路過濾距離（公尺）

EXCLUDE = {("臺北市", "大安區"), ("臺北市", "松山區"), ("臺北市", "信義區"), ("臺南市", "中西區")}

# 22 縣市 → (ascii 資料夾, 英文顯示)；順序 北→南、本島→離島
COUNTY = [
    ("臺北市", "Taipei", "Taipei"), ("新北市", "NewTaipei", "New Taipei"), ("基隆市", "Keelung", "Keelung"),
    ("桃園市", "Taoyuan", "Taoyuan"), ("新竹市", "HsinchuCity", "Hsinchu City"), ("新竹縣", "HsinchuCounty", "Hsinchu County"),
    ("苗栗縣", "Miaoli", "Miaoli"), ("臺中市", "Taichung", "Taichung"), ("彰化縣", "Changhua", "Changhua"),
    ("南投縣", "Nantou", "Nantou"), ("雲林縣", "Yunlin", "Yunlin"), ("嘉義市", "ChiayiCity", "Chiayi City"),
    ("嘉義縣", "ChiayiCounty", "Chiayi County"), ("臺南市", "Tainan", "Tainan"), ("高雄市", "Kaohsiung", "Kaohsiung"),
    ("屏東縣", "Pingtung", "Pingtung"), ("宜蘭縣", "Yilan", "Yilan"), ("花蓮縣", "Hualien", "Hualien"),
    ("臺東縣", "Taitung", "Taitung"), ("澎湖縣", "Penghu", "Penghu"), ("金門縣", "Kinmen", "Kinmen"),
    ("連江縣", "Lienchiang", "Lienchiang"),
]
ASCII = {c: a for c, a, _ in COUNTY}
ENG = {c: e for c, _, e in COUNTY}
ORDER = {c: i for i, (c, _, _) in enumerate(COUNTY)}

# ---- 道路過濾（與 road_filter.py 同法：等距圓柱投影 + STRtree 最近道路）----
roads = None
if ROADS:
    r = np.load(ROADS)
    xy, off, tun = r["xy"], r["off"], r["tun"]
    starts, ends = off[:-1], off[1:]
    roads = dict(
        xy=xy, starts=starts, ends=ends,
        surface=(tun != "yes"),
        wminx=np.minimum.reduceat(xy[:, 0], starts), wmaxx=np.maximum.reduceat(xy[:, 0], starts),
        wminy=np.minimum.reduceat(xy[:, 1], starts), wmaxy=np.maximum.reduceat(xy[:, 1], starts),
    )


def scale(lat0):
    p = np.radians(lat0)
    return (111412.84 * np.cos(p) - 93.5 * np.cos(3 * p),
            111132.954 - 559.822 * np.cos(2 * p) + 1.175 * np.cos(4 * p))


def road_mask(lat, lon):
    if roads is None:
        return np.ones(len(lat), bool)
    lat0, lon0 = (lat.min() + lat.max()) / 2, (lon.min() + lon.max()) / 2
    kx, ky = scale(lat0)
    px, py = DIST / kx * 1.05, DIST / ky * 1.05
    sel = roads["surface"] & (roads["wmaxx"] >= lon.min() - px) & (roads["wminx"] <= lon.max() + px) \
                           & (roads["wmaxy"] >= lat.min() - py) & (roads["wminy"] <= lat.max() + py)
    ids = np.nonzero(sel)[0]
    if ids.size == 0:
        return np.zeros(len(lat), bool)
    pieces = [roads["xy"][roads["starts"][i]:roads["ends"][i]] for i in ids]
    coords = np.concatenate(pieces)
    pxy = np.column_stack([(coords[:, 0] - lon0) * kx, (coords[:, 1] - lat0) * ky])
    lines = shapely.linestrings(pxy, indices=np.repeat(np.arange(len(pieces)), [len(p) for p in pieces]))
    pts = shapely.points((lon - lon0) * kx, (lat - lat0) * ky)
    hit = STRtree(lines).query_nearest(pts, max_distance=DIST, return_distance=False, all_matches=False)[0]
    m = np.zeros(len(lat), bool)
    m[hit] = True
    return m


# ---- 格點（多邊形內；奇偶規則，處理島嶼/飛地/內環湖洞）----
def rings_of(geom):
    polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
    return [Polygon(r) for p in polys for r in p if len(r) >= 4]


def grid_inside(rings):
    b = np.array([r.bounds for r in rings])
    minx, miny, maxx, maxy = b[:, 0].min(), b[:, 1].min(), b[:, 2].max(), b[:, 3].max()
    i0 = int(np.floor((LAT0 - maxy) / STEP)); i1 = int(np.ceil((LAT0 - miny) / STEP))
    j0 = int(np.floor((minx - LON0) / STEP)); j1 = int(np.ceil((maxx - LON0) / STEP))
    ii, jj = np.meshgrid(np.arange(i0, i1 + 1), np.arange(j0, j1 + 1), indexing="ij")
    lat = np.round(LAT0 - ii * STEP, 3).ravel()
    lon = np.round(LON0 + jj * STEP, 3).ravel()
    par = np.zeros(len(lat), bool)
    for r in rings:
        x0, y0, x1, y1 = r.bounds
        ix = np.nonzero((lon >= x0) & (lon <= x1) & (lat >= y0) & (lat <= y1))[0]
        if ix.size:
            par[ix] ^= shapely.contains_xy(r, lon[ix], lat[ix])
    return lat[par], lon[par]   # 已是北→南、西→東順序


fc = json.load(open(GEOJSON, encoding="utf-8"))
byc = {}
for f in fc["features"]:
    byc.setdefault(f["properties"]["COUNTYNAME"], []).append(f)

os.makedirs(OUT, exist_ok=True)
catalog, excluded_hit, unknown = [], [], []
for county in sorted(byc, key=lambda c: ORDER.get(c, 99)):
    folder = ASCII.get(county)
    if folder is None:
        unknown.append(county); continue
    display = f"{county} {ENG[county]}"
    made, pts = 0, 0
    for f in sorted(byc[county], key=lambda f: f["properties"]["TOWNCODE"]):
        p = f["properties"]; town, code = p["TOWNNAME"], p["TOWNCODE"]
        if (county, town) in EXCLUDE:
            excluded_hit.append((county, town)); continue
        rings = rings_of(f["geometry"])
        if not rings:
            continue
        lat, lon = grid_inside(rings)
        if len(lat):
            m = road_mask(lat, lon)
            lat, lon = lat[m], lon[m]
        if len(lat) == 0:
            continue
        d = os.path.join(OUT, folder); os.makedirs(d, exist_ok=True)
        fn = f"{code}_{town}.txt"
        with open(os.path.join(d, fn), "w", encoding="utf-8") as fp:
            fp.writelines(f"{a:.3f}, {b:.3f}\n" for a, b in zip(lat, lon))
        catalog.append([folder, display, TZ, f"{folder}/{fn}", town, str(len(lat))])
        made += 1; pts += len(lat)
    print(f"{display:<24} {made:>3} 鄉鎮市區 {pts:>6} 點")

with open(os.path.join(OUT, "_catalog.tsv"), "w", encoding="utf-8") as fp:
    fp.write("region_dir\tregion_name\ttz\tfile\ttown\tpoints\n")
    fp.writelines("\t".join(r) + "\n" for r in catalog)

print("\n剔除命中：", excluded_hit)
if unknown:
    print("⚠️ 未知縣市（未輸出）：", unknown)
print("模式：", "道路1km" if roads is not None else "全格點(未過濾道路)")
print("total", len({r[0] for r in catalog}), "縣市", len(catalog), "鄉鎮市區",
      sum(int(r[5]) for r in catalog), "點")
