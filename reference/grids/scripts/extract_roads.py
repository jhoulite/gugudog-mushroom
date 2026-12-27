"""用法：curl -fsSL -o hokkaido.osm.pbf https://download.geofabrik.de/asia/japan/hokkaido-latest.osm.pbf
      （大阪/京都用 kansai-latest.osm.pbf，東京用 kanto-latest.osm.pbf，
        澳洲用 https://download.geofabrik.de/australia-oceania/australia-latest.osm.pbf）
      python3 -m pip install osmium numpy；python3 extract_roads.py hokkaido.osm.pbf roads.npz [範圍]
      第 3 參數可只留碰到該範圍的道路（大區域用，省記憶體）：
        minlon,minlat,maxlon,maxlat           單一範圍（例：東京）
        <座標表資料夾>                         該資料夾（含子資料夾）所有 _index.tsv 的外框各外擴 0.05°（例：澳洲）

從 .osm.pbf 抽出所有 highway=* 的 way，存成 roads.npz（座標、每條 way 的起點、等級、隧道旗標）。"""
import csv, glob, math, os, sys
from array import array
import numpy as np
import osmium

pbf, out = sys.argv[1], sys.argv[2]
CELL = 0.1   # 範圍先換成 0.1° 方格集合，way 只要有一個節點落在集合內就保留
cells = None
if len(sys.argv) > 3:
    arg = sys.argv[3]
    if os.path.isdir(arg):
        boxes, pad = [], 0.05
        for idx in glob.glob(os.path.join(arg, "**", "_index.tsv"), recursive=True):
            for r in csv.DictReader(open(idx, encoding="utf-8"), delimiter="\t"):
                boxes.append((float(r["lon_min"]) - pad, float(r["lat_min"]) - pad,
                              float(r["lon_max"]) + pad, float(r["lat_max"]) + pad))
    else:
        boxes = [tuple(float(v) for v in arg.split(","))]
    cells = {(i, j) for x0, y0, x1, y1 in boxes
             for i in range(math.floor(x0 / CELL), math.floor(x1 / CELL) + 1)
             for j in range(math.floor(y0 / CELL), math.floor(y1 / CELL) + 1)}


class H(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.x, self.y, self.off, self.cls, self.tun = array("d"), array("d"), [0], [], []

    def way(self, w):
        hw = w.tags.get("highway")
        if not hw:
            return
        try:
            pts = [(n.lon, n.lat) for n in w.nodes]
        except osmium.InvalidLocationError:
            pts = [(n.lon, n.lat) for n in w.nodes if n.location.valid()]
        if len(pts) < 2:
            return
        if cells is not None and not any((math.floor(x / CELL), math.floor(y / CELL)) in cells for x, y in pts):
            return
        for x, y in pts:
            self.x.append(x); self.y.append(y)
        self.off.append(len(self.x))
        self.cls.append(hw)
        self.tun.append(w.tags.get("tunnel", "no"))  # yes=地下隧道；avalanche_protector(覆道)/building_passage 在地面


h = H()
h.apply_file(pbf, locations=True)
xy = np.column_stack([np.frombuffer(h.x, np.float64), np.frombuffer(h.y, np.float64)])
np.savez_compressed(out, xy=xy, off=np.array(h.off, np.int64), cls=np.array(h.cls), tun=np.array(h.tun))
from collections import Counter
c = Counter(h.cls)
print("ways", len(h.cls), "tunnel", Counter(h.tun).most_common(6))
for k, v in c.most_common(30):
    print(f"{k:<16}{v}")
