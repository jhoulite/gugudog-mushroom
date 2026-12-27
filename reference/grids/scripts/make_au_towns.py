"""澳洲最終座標表：依城市 → 城鎮（ABS SAL 市鎮/村落/郊區）分檔，給 App 的三層分類用。

用法：python3 make_au_towns.py <australia_cities_road1km> <australia_localities.tsv> <點對照.tsv> <輸出資料夾>
（點對照.tsv 由 make_au_localities.py 第 4 參數產生）

保留條件（每個城鎮）：
  - 點數 ≤ MAX_POINTS：太大的多為農地、國家公園
  - 2021 普查人口 ≥ MIN_POP
輸出：
  <輸出>/<州>_<城市>/<SAL 代碼>_<城鎮>.txt   一行一組「緯度, 經度」，北→南、西→東
  <輸出>/_catalog.tsv                         App 讀這份：大地區名、時區、檔案、城鎮顯示名、點數
同一城鎮跨兩個 LGA 但屬同一城市時合成一份。
"""
import csv, os, re, sys
from collections import defaultdict

ROAD, LOC, POINTS, OUT = sys.argv[1:5]
MAX_POINTS, MIN_POP = 200, 100

STATE_ORDER = ["QLD", "NSW", "ACT", "VIC", "TAS", "SA"]
STATE_TZ = {"QLD": "Australia/Brisbane", "NSW": "Australia/Sydney", "ACT": "Australia/Sydney",
            "VIC": "Australia/Melbourne", "TAS": "Australia/Hobart", "SA": "Australia/Adelaide"}
CAPITALS = {"Greater Brisbane", "Greater Adelaide", "Greater Hobart", "Australian Capital Territory"}
ZH = {"Greater Brisbane": "布里斯本", "Greater Adelaide": "阿德雷德", "Greater Hobart": "荷巴特",
      "Australian Capital Territory": "坎培拉", "Gold Coast - Tweed Heads": "黃金海岸–特威德岬",
      "Newcastle - Maitland": "紐卡斯爾–梅特蘭", "Sunshine Coast": "陽光海岸", "Wollongong": "臥龍崗",
      "Geelong": "吉朗", "Townsville": "湯斯維爾", "Cairns": "凱恩斯", "Toowoomba": "圖文巴", "Ballarat": "巴拉瑞特",
      "Bendigo": "本迪戈", "Albury - Wodonga": "奧爾伯里–沃東加", "Launceston": "朗塞斯頓", "Mackay": "麥凱",
      "Rockhampton": "洛坎普頓", "Coffs Harbour": "科夫斯港", "Bundaberg": "班達伯格", "Hervey Bay": "赫維灣",
      "Wagga Wagga": "沃加沃加", "Shepparton - Mooroopna": "謝珀頓–穆魯普納", "Mildura - Buronga": "米爾杜拉",
      "Port Macquarie": "麥覺理港", "Canberra - Queanbeyan": "昆比恩（坎培拉旁）"}
EN = {"Greater Brisbane": "Brisbane", "Greater Adelaide": "Adelaide", "Greater Hobart": "Hobart",
      "Australian Capital Territory": "Canberra", "Canberra - Queanbeyan": "Queanbeyan"}


def slug(s):
    return re.sub(r"[^A-Za-z0-9]+", "_", s).strip("_")


loc = list(csv.DictReader(open(LOC, encoding="utf-8"), delimiter="\t"))
keep = {(r["lga_code"], r["sal_code"]) for r in loc
        if 0 < int(r["points_road1km"]) <= MAX_POINTS and int(r["population_2021"]) >= MIN_POP}
sal_name = {r["sal_code"]: r["locality"] for r in loc}
point_sal = {(r["lga_code"], r["point"]): r["sal_code"]
             for r in csv.DictReader(open(POINTS, encoding="utf-8"), delimiter="\t")}

# 城市 → 州（取第一個出現的州）、城鎮 → 點
region_state, towns = {}, defaultdict(lambda: defaultdict(list))
for st in STATE_ORDER:
    idx = os.path.join(ROAD, st, "_index.tsv")
    if not os.path.exists(idx):
        continue
    for row in csv.DictReader(open(idx, encoding="utf-8"), delimiter="\t"):
        for l in open(os.path.join(ROAD, st, row["file"]), encoding="utf-8"):
            l = l.strip()
            if not l:
                continue
            sal = point_sal[(row["code"], l)]
            if (row["code"], sal) in keep:
                region_state.setdefault(row["region"], st)
                towns[row["region"]][sal].append(l)

order = sorted(towns, key=lambda g: (STATE_ORDER.index(region_state[g]), g not in CAPITALS,
                                     -sum(len(v) for v in towns[g].values())))
catalog = []
for g in order:
    st = region_state[g]
    folder = f"{st}_{slug(EN.get(g, g))}"
    display = f"{ZH[g]} {EN.get(g, g)}（{st}）"
    os.makedirs(os.path.join(OUT, folder), exist_ok=True)
    for sal, pts in sorted(towns[g].items(), key=lambda kv: sal_name[kv[0]]):
        pts = sorted(set(pts), key=lambda p: (-float(p.split(",")[0]), float(p.split(",")[1])))
        fn = f"{sal}_{slug(sal_name[sal])}.txt"
        with open(os.path.join(OUT, folder, fn), "w", encoding="utf-8") as fp:
            fp.writelines(p + "\n" for p in pts)
        catalog.append([folder, display, STATE_TZ[st], f"{folder}/{fn}", sal_name[sal], str(len(pts))])
    print(f"{display:<36}{len(towns[g]):>5} 城鎮 {sum(len(v) for v in towns[g].values()):>7} 點")

with open(os.path.join(OUT, "_catalog.tsv"), "w", encoding="utf-8") as fp:
    fp.write("region_dir\tregion_name\ttz\tfile\ttown\tpoints\n")
    fp.writelines("\t".join(r) + "\n" for r in catalog)
print("total", len(order), "城市", len(catalog), "城鎮", sum(int(r[5]) for r in catalog), "點")
