"""只留落在陸地上的座標（排除海上）。純標準庫，不需 shapely / numpy。

用法：
    python3 land_filter.py <land.geojson>  < coords.txt  > kept.txt
    python3 land_filter.py <land.geojson> <in.txt> <out.txt>   # App 走檔案（避免 pipe 死鎖）
輸入：stdin 或 <in.txt>，每行一組「緯度, 經度」（支援負數；含數字才算座標）。
輸出：stdout 或 <out.txt>，保留在陸地上的行，**順序不變**（＝掃描順序）。統計走 stderr。

原理：用 Natural Earth 陸地多邊形做「點在多邊形內」(even-odd ray casting)，
每個多邊形先用外框快篩，再判外環、扣內環(湖/洞)。陸地 = 在某外環內且不在其洞內。
"""
import json
import sys


def parse_polys(path):
    """展開 GeoJSON 成 [(minlon,minlat,maxlon,maxlat, outer, holes), ...]（每個多邊形一筆）。"""
    gj = json.load(open(path, encoding="utf-8"))
    polys = []

    def add(rings):
        if not rings:
            return
        conv = [[(float(p[0]), float(p[1])) for p in ring] for ring in rings]
        outer = conv[0]
        holes = conv[1:]
        xs = [p[0] for p in outer]
        ys = [p[1] for p in outer]
        polys.append((min(xs), min(ys), max(xs), max(ys), outer, holes))

    for f in gj.get("features", []):
        g = f.get("geometry") or {}
        t = g.get("type")
        c = g.get("coordinates")
        if t == "Polygon":
            add(c)
        elif t == "MultiPolygon":
            for poly in c:
                add(poly)
    return polys


def in_ring(x, y, ring):
    """even-odd ray casting；x=經度, y=緯度。"""
    inside = False
    n = len(ring)
    j = n - 1
    for i in range(n):
        xi, yi = ring[i]
        xj, yj = ring[j]
        if (yi > y) != (yj > y):
            xcross = (xj - xi) * (y - yi) / (yj - yi) + xi
            if x < xcross:
                inside = not inside
        j = i
    return inside


def on_land(lon, lat, polys):
    for minx, miny, maxx, maxy, outer, holes in polys:
        if lon < minx or lon > maxx or lat < miny or lat > maxy:
            continue
        if in_ring(lon, lat, outer):
            if any(in_ring(lon, lat, h) for h in holes):
                continue        # 在洞(湖/內海)裡 → 不算陸地
            return True
    return False


def coord_of(line):
    """取一行的前兩個數字當 (lat, lon)；非座標回 None。"""
    nums = []
    for tok in line.split(","):
        tok = tok.strip()
        try:
            nums.append(float(tok))
        except ValueError:
            pass
    if len(nums) < 2:
        return None
    return nums[0], nums[1]


def main():
    if len(sys.argv) < 2:
        sys.stderr.write("用法：python3 land_filter.py <land.geojson> [in.txt] [out.txt]\n")
        return 2
    polys = parse_polys(sys.argv[1])
    src = open(sys.argv[2], encoding="utf-8") if len(sys.argv) > 2 else sys.stdin
    dst = open(sys.argv[3], "w", encoding="utf-8") if len(sys.argv) > 3 else sys.stdout
    total = kept = 0
    try:
        for line in src:
            raw = line.rstrip("\n")
            c = coord_of(raw)
            if c is None:
                continue
            total += 1
            lat, lon = c
            if on_land(lon, lat, polys):
                kept += 1
                dst.write(raw + "\n")
    finally:
        if src is not sys.stdin:
            src.close()
        if dst is not sys.stdout:
            dst.close()
    sys.stderr.write(f"land_filter: 保留 {kept} / 原 {total} 點（排除海上 {total - kept}）\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
