#!/usr/bin/env python3
# prune_filter.py <image>
# 座標表剪枝判定：判斷一張俯視地圖截圖的座標「該不該從座標表刪掉」（為了掃描效率預先剔除）。
# 規則（符合任一 → 刪）：
#   1) 畫面內「萬聖節活動菇」數 == 0（沒菇，掃了白掃）。
#      ⚠️ 用活動菇數(analyze 的 mushrooms)判，不用 badge_count——badge_count 會把地圖紅色紋理
#        誤算成徽章(實測空地也回 3)，不可靠。
#   2) 活動菇數 >= 3 且 其中「滿人菇」>= 3（熱門爆滿區，幾乎沒空位可打）。
#      滿人菇 = 有人打 且 (人數 N>=5 或 N 讀不出)；「讀不出算滿人」是使用者選的積極剪枝。
# 輸出一行：
#   PRUNE empty            沒活動菇 → 刪
#   PRUNE crowded N/F      活動菇N顆、滿人F顆、達熱門門檻 → 刪
#   KEEP N/F               保留（含不確定情況：非地圖/讀取失敗一律保留，寧可多掃不要誤刪）
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cv2
import detect  # 匯入不會跑 main()
from screen_state import map_problem

MIN_MUSH_CROWDED = 3   # 規則2：活動菇數下限
MIN_FULL_CROWDED = 3   # 規則2：滿人菇數下限
FULL_N = 5             # 滿人門檻：N>=此值（免費位5，含超過5的付費位）

def verdict(path):
    # 先確認真的在地圖上：彈窗／步行畫面會被誤當成「沒有菇」而把座標刪掉
    img = cv2.imread(path)
    why = map_problem(img) if img is not None else None
    if why:
        return "KEEP", f"畫面不對（{why}）"
    a = detect.analyze(path)
    if a.get("status") != "map":
        # 非地圖(彈窗蓋住/載入中)或讀取失敗 → 不確定，保守保留
        return "KEEP", f"非地圖({a.get('status')})"
    mush = a["mushrooms"]
    n = len(mush)
    if n == 0:
        return "PRUNE", "empty"
    full = sum(1 for m in mush
               if m.get("attacked") and (m.get("people") is None or (m.get("people") or 0) >= FULL_N))
    if n >= MIN_MUSH_CROWDED and full >= MIN_FULL_CROWDED:
        return "PRUNE", f"crowded {n}/{full}"
    return "KEEP", f"{n}/{full}"

def main():
    if len(sys.argv) < 2:
        print("KEEP 參數不足"); return   # 保守
    act, info = verdict(sys.argv[1])
    print(f"{act} {info}")

if __name__ == "__main__":
    main()
