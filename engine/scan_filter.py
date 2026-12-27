#!/usr/bin/env python3
# scan_filter.py <image> <want_giant:0/1> <want_normal:0/1> <slot:noone|free2|any>
# 用 detect.analyze 判斷一張截圖是否有「符合尺寸+空位」的活動菇。
# 輸出一行： "MATCH <描述>" 或 "NO <原因>"。給 scan_coords.sh 用。
#   slot=noone 只要完全沒人打(N=0)；free2 還有 >=2 個空位(N<=3，含沒人打)；any 有菇即可。
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cv2
import detect  # 匯入不會跑 main()
from screen_state import map_problem

def main():
    if len(sys.argv) < 5:
        print("NO 參數不足"); return
    path = sys.argv[1]
    want_g = sys.argv[2] == "1"
    want_n = sys.argv[3] == "1"
    slot = sys.argv[4]  # noone | free2 | any

    # 先確認真的在地圖上：彈窗／步行畫面會被誤當成「沒有菇」而把座標刪掉
    img = cv2.imread(path)
    why = map_problem(img) if img is not None else None
    if why:
        print(f"NO 畫面不對（{why}）"); return

    a = detect.analyze(path)
    if a["status"] != "map":
        print("NO " + ("非地圖" if a["status"] == "nomap" else a.get("reason", "略過")))
        return

    # 這點俯視地圖上完全沒有任何菇徽章 → 回報 EMPTY（給 scan_coords 刪點用）
    if a.get("badges", 0) == 0:
        print("EMPTY 無任何菇")
        return

    matched = []
    for m in a["mushrooms"]:
        size_ok = (m["size"] == "giant" and want_g) or (m["size"] == "normal" and want_n)
        if not size_ok:
            continue
        if slot == "noone" and m["attacked"]:
            continue
        if slot == "free2":
            free = m.get("free")
            if free is None or free < 2:   # 空位讀不出(保守排除) 或 不足 2
                continue
        matched.append(m)

    if matched:
        sizes = sorted(set(("巨大" if m["size"] == "giant" else "一般") for m in matched))
        # 附帶空位資訊(讀得到才顯示)，供人工參考；App 解析尺寸/數量不受影響。
        frees = sorted({m["free"] for m in matched if m.get("free") is not None})
        tail = (" 空位" + "/".join(str(f) for f in frees)) if frees else ""
        print(f"MATCH {'+'.join(sizes)} x{len(matched)}{tail}")
    else:
        total = len(a["mushrooms"])
        print(f"NO 有活動菇{total}但不符(尺寸/空位)" if total else "NO 無活動菇")

if __name__ == "__main__":
    main()
