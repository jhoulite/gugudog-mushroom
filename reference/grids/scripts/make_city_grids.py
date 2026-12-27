"""各市座標表：N03 行政邊界（niiyz/JapanCityGeoJson）+ shapely 過濾 0.008 格點。

用法：python3 -m pip install shapely numpy
      python3 make_city_grids.py <hokkaido|osaka|kyoto|tokyo> <輸出資料夾>
（邊界檔自動下載到 $GEO_CACHE（預設 scripts/_geo_cache/），已存在就不重抓）

全日本共用一套格點：與 reference/grids/hokkaido_grid_coords.txt 相同（錨點 45.523N / 139.820E，
間距 0.008）往南/西延伸，所以不同表的點彼此對齊。
逐列（緯度北→南）逐欄（經度西→東），一行一組「緯度, 經度」，3 位小數。
"""
import json, os, subprocess, sys
import numpy as np
import shapely
from shapely.geometry import Polygon

GEO = os.environ.get("GEO_CACHE") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "_geo_cache")
SRC = "https://raw.githubusercontent.com/niiyz/JapanCityGeoJson/master/geojson/"
PREF, OUT = sys.argv[1], sys.argv[2]
STEP = 0.008
LAT0, LON0 = 45.523, 139.820   # 既有北海道格點錨點（最北列、最西欄）
NOSAPPU_LON = 145.817          # 納沙布岬；以東為齒舞群島（俄方實控），根室市排除

PREFS = {  # 縣 -> [(JIS 碼, 市名, 羅馬拼音)]
    "hokkaido": [
        ("01100", "札幌市", "sapporo"), ("01202", "函館市", "hakodate"), ("01203", "小樽市", "otaru"),
        ("01204", "旭川市", "asahikawa"), ("01205", "室蘭市", "muroran"), ("01206", "釧路市", "kushiro"),
        ("01207", "帯広市", "obihiro"), ("01208", "北見市", "kitami"), ("01209", "夕張市", "yubari"),
        ("01210", "岩見沢市", "iwamizawa"), ("01211", "網走市", "abashiri"), ("01212", "留萌市", "rumoi"),
        ("01213", "苫小牧市", "tomakomai"), ("01214", "稚内市", "wakkanai"), ("01215", "美唄市", "bibai"),
        ("01216", "芦別市", "ashibetsu"), ("01217", "江別市", "ebetsu"), ("01218", "赤平市", "akabira"),
        ("01219", "紋別市", "monbetsu"), ("01220", "士別市", "shibetsu"), ("01221", "名寄市", "nayoro"),
        ("01222", "三笠市", "mikasa"), ("01223", "根室市", "nemuro"), ("01224", "千歳市", "chitose"),
        ("01225", "滝川市", "takikawa"), ("01226", "砂川市", "sunagawa"), ("01227", "歌志内市", "utashinai"),
        ("01228", "深川市", "fukagawa"), ("01229", "富良野市", "furano"), ("01230", "登別市", "noboribetsu"),
        ("01231", "恵庭市", "eniwa"), ("01233", "伊達市", "date"), ("01234", "北広島市", "kitahiroshima"),
        ("01235", "石狩市", "ishikari"), ("01236", "北斗市", "hokuto"),
    ],
    "osaka": [
        ("27100", "大阪市", "osaka"), ("27140", "堺市", "sakai"), ("27202", "岸和田市", "kishiwada"),
        ("27203", "豊中市", "toyonaka"), ("27204", "池田市", "ikeda"), ("27205", "吹田市", "suita"),
        ("27206", "泉大津市", "izumiotsu"), ("27207", "高槻市", "takatsuki"), ("27208", "貝塚市", "kaizuka"),
        ("27209", "守口市", "moriguchi"), ("27210", "枚方市", "hirakata"), ("27211", "茨木市", "ibaraki"),
        ("27212", "八尾市", "yao"), ("27213", "泉佐野市", "izumisano"), ("27214", "富田林市", "tondabayashi"),
        ("27215", "寝屋川市", "neyagawa"), ("27216", "河内長野市", "kawachinagano"), ("27217", "松原市", "matsubara"),
        ("27218", "大東市", "daito"), ("27219", "和泉市", "izumi"), ("27220", "箕面市", "minoh"),
        ("27221", "柏原市", "kashiwara"), ("27222", "羽曳野市", "habikino"), ("27223", "門真市", "kadoma"),
        ("27224", "摂津市", "settsu"), ("27225", "高石市", "takaishi"), ("27226", "藤井寺市", "fujiidera"),
        ("27227", "東大阪市", "higashiosaka"), ("27228", "泉南市", "sennan"), ("27229", "四條畷市", "shijonawate"),
        ("27230", "交野市", "katano"), ("27231", "大阪狭山市", "osakasayama"), ("27232", "阪南市", "hannan"),
    ],
    "kyoto": [
        ("26100", "京都市", "kyoto"), ("26201", "福知山市", "fukuchiyama"), ("26202", "舞鶴市", "maizuru"),
        ("26203", "綾部市", "ayabe"), ("26204", "宇治市", "uji"), ("26205", "宮津市", "miyazu"),
        ("26206", "亀岡市", "kameoka"), ("26207", "城陽市", "joyo"), ("26208", "向日市", "muko"),
        ("26209", "長岡京市", "nagaokakyo"), ("26210", "八幡市", "yawata"), ("26211", "京田辺市", "kyotanabe"),
        ("26212", "京丹後市", "kyotango"), ("26213", "南丹市", "nantan"), ("26214", "木津川市", "kizugawa"),
    ],
    "tokyo": [  # 23 區（各區一份）+ 26 市；町村（西多摩郡、島嶼部）不收
        ("13101", "千代田区", "chiyoda"), ("13102", "中央区", "chuo"), ("13103", "港区", "minato"),
        ("13104", "新宿区", "shinjuku"), ("13105", "文京区", "bunkyo"), ("13106", "台東区", "taito"),
        ("13107", "墨田区", "sumida"), ("13108", "江東区", "koto"), ("13109", "品川区", "shinagawa"),
        ("13110", "目黒区", "meguro"), ("13111", "大田区", "ota"), ("13112", "世田谷区", "setagaya"),
        ("13113", "渋谷区", "shibuya"), ("13114", "中野区", "nakano"), ("13115", "杉並区", "suginami"),
        ("13116", "豊島区", "toshima"), ("13117", "北区", "kita"), ("13118", "荒川区", "arakawa"),
        ("13119", "板橋区", "itabashi"), ("13120", "練馬区", "nerima"), ("13121", "足立区", "adachi"),
        ("13122", "葛飾区", "katsushika"), ("13123", "江戸川区", "edogawa"),
        ("13201", "八王子市", "hachioji"), ("13202", "立川市", "tachikawa"), ("13203", "武蔵野市", "musashino"),
        ("13204", "三鷹市", "mitaka"), ("13205", "青梅市", "ome"), ("13206", "府中市", "fuchu"),
        ("13207", "昭島市", "akishima"), ("13208", "調布市", "chofu"), ("13209", "町田市", "machida"),
        ("13210", "小金井市", "koganei"), ("13211", "小平市", "kodaira"), ("13212", "日野市", "hino"),
        ("13213", "東村山市", "higashimurayama"), ("13214", "国分寺市", "kokubunji"), ("13215", "国立市", "kunitachi"),
        ("13218", "福生市", "fussa"), ("13219", "狛江市", "komae"), ("13220", "東大和市", "higashiyamato"),
        ("13221", "清瀬市", "kiyose"), ("13222", "東久留米市", "higashikurume"),
        ("13223", "武蔵村山市", "musashimurayama"), ("13224", "多摩市", "tama"), ("13225", "稲城市", "inagi"),
        ("13227", "羽村市", "hamura"), ("13228", "あきる野市", "akiruno"), ("13229", "西東京市", "nishitokyo"),
    ],
}
WARDS = {  # 政令市 -> 各區 JIS 碼（N03 只有區界，市 = 各區聯集）
    "01100": [f"{c:05d}" for c in range(1101, 1111)],
    "27100": [f"{c}" for c in (27102, 27103, 27104, 27106, 27107, 27108, 27109, 27111, 27113, 27114, 27115, 27116,
                              27117, 27118, 27119, 27120, 27121, 27122, 27123, 27124, 27125, 27126, 27127, 27128)],
    "27140": [f"{c}" for c in range(27141, 27148)],
    "26100": [f"{c}" for c in range(26101, 26112)],
}


def load(code):
    """回傳該市所有環（ring）。N03 這份把島嶼都塞成同一 Polygon 的內環，故不信任 shell/hole 結構，
    改以奇偶規則判斷：點被奇數個環包住 = 在市內（島嶼、飛地、真正的湖洞都能正確處理）。"""
    groups, names = [], set()
    for c in WARDS.get(code, [code]):
        path = os.path.join(GEO, c[:2], f"{c}.json")
        if not os.path.exists(path):
            os.makedirs(os.path.dirname(path), exist_ok=True)
            # 用 curl：python.org 版 Python 常缺憑證
            subprocess.run(["curl", "-fsSL", "-o", path, f"{SRC}{c[:2]}/{c}.json"], check=True)
        fc = json.load(open(path, encoding="utf-8"))
        for ft in fc["features"]:
            p = ft["properties"]
            names.add(p["N03_003"] or p["N03_004"])
            g = ft["geometry"]
            polys = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
            groups.append([Polygon(r) for p in polys for r in p if len(r) >= 4])
    return groups, names


def inside(groups, lon, lat):
    """各 group（區/市 feature）內做奇偶計數，group 之間取聯集（政令市的各區）。"""
    m = np.zeros(len(lon), bool)
    for rings in groups:
        par = np.zeros(len(lon), bool)
        for r in rings:
            minx, miny, maxx, maxy = r.bounds
            idx = np.nonzero((lon >= minx) & (lon <= maxx) & (lat >= miny) & (lat <= maxy))[0]
            if idx.size:
                par[idx] ^= shapely.contains_xy(r, lon[idx], lat[idx])
        m |= par
    return m


def grid_in(groups):
    b = np.array([r.bounds for rings in groups for r in rings])
    minx, miny, maxx, maxy = b[:, 0].min(), b[:, 1].min(), b[:, 2].max(), b[:, 3].max()
    i0 = int(np.floor((LAT0 - maxy) / STEP)); i1 = int(np.ceil((LAT0 - miny) / STEP))
    j0 = int(np.floor((minx - LON0) / STEP)); j1 = int(np.ceil((maxx - LON0) / STEP))
    ii, jj = np.meshgrid(np.arange(i0, i1 + 1), np.arange(j0, j1 + 1), indexing="ij")
    lat = np.round(LAT0 - ii * STEP, 3).ravel()
    lon = np.round(LON0 + jj * STEP, 3).ravel()
    m = inside(groups, lon, lat)
    return lat[m], lon[m]   # 已是北→南、西→東順序


os.makedirs(OUT, exist_ok=True)
rows, total = [], 0
for code, name, roman in PREFS[PREF]:
    groups, names = load(code)
    assert names == {name}, (code, name, names)
    lat, lon = grid_in(groups)
    habomai = 0
    if code == "01223":
        keep = lon <= NOSAPPU_LON
        habomai = int((~keep).sum())
        lat, lon = lat[keep], lon[keep]
    fn = f"{code}_{name}_{roman}.txt"
    with open(os.path.join(OUT, fn), "w", encoding="utf-8") as fp:
        fp.writelines(f"{a:.3f}, {b:.3f}\n" for a, b in zip(lat, lon))
    rows.append((code, name, roman, len(lat), lat.min(), lat.max(), lon.min(), lon.max(), fn))
    total += len(lat)
    print(f"{code} {name:<5} {len(lat):>6}" + (f"  (排除齒舞 {habomai})" if habomai else ""))
print("total", total)

with open(os.path.join(OUT, "_index.tsv"), "w", encoding="utf-8") as fp:
    fp.write("code\tname\troman\tpoints\tlat_min\tlat_max\tlon_min\tlon_max\tfile\n")
    for r in rows:
        fp.write("\t".join([r[0], r[1], r[2], str(r[3])] + [f"{v:.3f}" for v in r[4:8]] + [r[8]]) + "\n")
