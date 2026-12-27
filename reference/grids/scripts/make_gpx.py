#!/usr/bin/env python3
# make_gpx.py <輸出.gpx> <輸入目錄或.txt檔...>
# 把輸入的座標（一行一組 "緯度, 經度"）合成單一 waypoint GPX（<wpt>）。
# - 輸入可以是目錄（取其下所有 *.txt，跳過 _ 開頭）或個別 .txt 檔，可混用、可多個。
# - 只讀不改原始 .txt（原表保留）。
# - 每個 wpt 的 name = 來源檔的市名 + 序號（方便在工具裡辨識）；去重重複座標。
import sys, os, glob, re, html

def iter_files(args):
    for a in args:
        if os.path.isdir(a):
            for f in sorted(glob.glob(os.path.join(a, "*.txt"))):
                if not os.path.basename(f).startswith("_"):
                    yield f
        elif os.path.isfile(a):
            yield a

def city_label(path):
    # 檔名例 "27100_大阪市_osaka.txt" → "大阪市"；取不到就用檔名
    stem = os.path.splitext(os.path.basename(path))[0]
    parts = stem.split("_")
    return parts[1] if len(parts) >= 2 else stem

def main():
    if len(sys.argv) < 3:
        print("用法: make_gpx.py <輸出.gpx> <輸入目錄或.txt檔...>"); sys.exit(2)
    out = sys.argv[1]
    files = list(iter_files(sys.argv[2:]))
    if not files:
        print("找不到任何輸入 .txt"); sys.exit(2)

    seen = set(); wpts = []; n_city = 0
    for f in files:
        label = city_label(f); n_city += 1; i = 0
        with open(f, encoding="utf-8") as fh:
            for line in fh:
                m = re.findall(r"-?\d+\.\d+", line)
                if len(m) < 2:
                    continue
                lat, lon = m[0], m[1]
                key = (lat, lon)
                if key in seen:
                    continue
                seen.add(key); i += 1
                name = html.escape(f"{label} {i}")
                wpts.append(f'  <wpt lat="{lat}" lon="{lon}"><name>{name}</name></wpt>')

    with open(out, "w", encoding="utf-8") as o:
        o.write('<?xml version="1.0" encoding="UTF-8"?>\n')
        o.write('<gpx version="1.1" creator="guguDog findMushroom" '
                'xmlns="http://www.topografix.com/GPX/1/1">\n')
        o.write("\n".join(wpts))
        o.write("\n</gpx>\n")
    print(f"來源 {n_city} 個檔 → 寫出 {len(wpts)} 個 waypoint（去重後）→ {out}")

if __name__ == "__main__":
    main()
