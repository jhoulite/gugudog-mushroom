#!/bin/bash
# prune_coords.sh <coords.txt> [選項]
# 座標表「預掃剪枝」：巡一遍座標，對每點截圖判定，把「不值得掃」的座標從表中剔除，產出精簡表。
# 剔除規則（見 prune_filter.py，符合任一就刪）：
#   1) 畫面內沒有萬聖節活動菇（掃了白掃）。
#   2) 活動菇 >=3 且 滿人菇(有人打且 N>=5 或讀不出) >=3（熱門爆滿、幾乎沒空位）。
# 保留：有可打空間的點，以及「定位/截圖失敗、非地圖」等不確定情況（寧可多留不要誤刪）。
#
# 選項：
#   --wait N      每點移動後等 N 秒讓地圖+菇載入（預設 6）
#   --out FILE    精簡後座標表輸出路徑（預設 <coords 檔名>_pruned.txt，放原檔同目錄）
#   --start N     從第 N 個座標開始（續跑用，預設 1）
#   --limit N     最多處理 N 個座標（預設全部）
#
# 定位：用 ADB cmd location（loc_move.sh），約 12-15s/點。前置同 scan_coords：
#   BlueStacks + Pikmin 開著且在俯視地圖；ADB 已開；venv(cv2)。loc_setup 會自動跑。
# ⚠️ 剪枝本身跟掃描一樣要逐點巡座標(每點~12-15s)。好處是精簡表可重複用於正式掃描。
#   「沒菇」較穩定(活動期間位置固定)；「熱門」有時效(人數會變)，精簡表別放太久。
set -uo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
ADB="${BS_ADB:-/Applications/BlueStacks.app/Contents/MacOS/hd-adb}"
DEV="${BS_ADB_DEV:-127.0.0.1:5555}"
PY="$DIR/venv/bin/python"
MAP_TAP="${PIKMIN_MAP_TAP:-}"           # Pikmin 底部「地圖(鳥瞰)」鈕的 Android 座標；留空=依實際解析度自動換算
# 擷圖和 scan_coords.sh 相同：adb screencap。舊版抓 Mac 視窗，視窗小時菇會全部漏抓 → 座標被誤刪
cap(){ "$ADB" -s "$DEV" exec-out screencap -p > "$1" 2>/dev/null && [ -s "$1" ]; }

COORDS=""; WAIT=6; OUT=""; START=1; LIMIT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --wait)  shift; WAIT="$1";;
    --out)   shift; OUT="$1";;
    --start) shift; START="$1";;
    --limit) shift; LIMIT="$1";;
    --*)     echo "未知選項 $1"; exit 2;;
    *)       COORDS="$1";;
  esac; shift
done
[ -z "$COORDS" ] && { echo "用法: prune_coords.sh <coords.txt> [--wait N] [--out FILE] [--start N] [--limit N]"; exit 2; }
[ -f "$COORDS" ] || { echo "找不到座標檔：$COORDS"; exit 2; }

if [ -z "$OUT" ]; then
  base="$(basename "$COORDS")"; base="${base%.txt}"
  OUT="$(cd "$(dirname "$COORDS")" && pwd)/${base}_pruned.txt"
fi
CUR="$(mktemp -t prunecur).png"
# 寫到暫存 .partial，整份跑完才 mv 成正式 OUT：避免 App/掃描讀到「剪枝進行中的半成品精簡表」。
PART="${OUT}.partial"
trap 'rm -f "$CUR"' EXIT

"$ADB" connect "$DEV" >/dev/null 2>&1
if [ "$("$ADB" -s "$DEV" get-state 2>/dev/null)" != "device" ]; then
  echo "❌ adb 連不上 $DEV（BlueStacks + ADB 有開？）"; exit 3
fi
"$DIR/loc_setup.sh" >/dev/null 2>&1   # 確保定位測試供應器就緒
read -r SW SH < <("$ADB" -s "$DEV" shell wm size 2>/dev/null | grep -oE '[0-9]+x[0-9]+' | head -1 | tr 'x' ' ')
: "${SW:=1080}"; : "${SH:=1920}"
[ -z "$MAP_TAP" ] && MAP_TAP="$(awk -v w="$SW" -v h="$SH" 'BEGIN{printf "%d %d", w*0.547, h*0.943}')"

LINES=()
while IFS= read -r l; do LINES+=("$l"); done < <(grep -E '[0-9]' "$COORDS")
total=${#LINES[@]}
echo "座標檔：$COORDS（$total 點）"
echo "精簡表輸出：$OUT"
echo "剔除規則：① 沒活動菇  ② 活動菇>=3 且 滿人>=3   每點等待=${WAIT}s"
echo "----------------------------------------------------------------------"

: > "$PART"
scanned=0; kept=0; pr_empty=0; pr_crowded=0; uncertain=0; end=$total
[ "$LIMIT" -gt 0 ] && end=$(( START + LIMIT - 1 )) && [ $end -gt $total ] && end=$total

for (( idx=START; idx<=end; idx++ )); do
  line="${LINES[$((idx-1))]}"
  lat="$(printf '%s' "$line" | grep -oE -- '-?[0-9]+\.[0-9]+' | sed -n 1p)"
  lon="$(printf '%s' "$line" | grep -oE -- '-?[0-9]+\.[0-9]+' | sed -n 2p)"
  [ -z "$lat" ] || [ -z "$lon" ] && continue
  scanned=$((scanned+1))
  printf "[%d/%d] %s, %s … " "$idx" "$total" "$lat" "$lon"

  if ! "$DIR/loc_move.sh" "$lat" "$lon" "$WAIT" >/dev/null 2>&1; then
    printf '%s, %s\n' "$lat" "$lon" >> "$PART"; kept=$((kept+1)); uncertain=$((uncertain+1))
    echo "⚠️ 定位失敗 → 保留"; continue
  fi
  if ! cap "$CUR"; then
    printf '%s, %s\n' "$lat" "$lon" >> "$PART"; kept=$((kept+1)); uncertain=$((uncertain+1))
    echo "⚠️ 截圖失敗 → 保留"; continue
  fi

  verdict="$("$PY" "$DIR/prune_filter.py" "$CUR" 2>/dev/null)"
  # 不在地圖（步行、首頁、彈窗）或沒置中 → 調回最小、置中的地圖再重截一次；彈窗不會亂點，下面會保留此點
  if [ "${verdict#KEEP 畫面不對}" != "$verdict" ]; then
    "$PY" "$DIR/pikmin_ready.py" --fix-map >/dev/null 2>&1
    if cap "$CUR"; then
      verdict="$("$PY" "$DIR/prune_filter.py" "$CUR" 2>/dev/null)"
      printf '(調整畫面後重試) '
    fi
  fi
  # 解析度不是 9:16 時沒有上面的判斷，沿用地形顏色：非地圖 → 點「地圖」鈕切回鳥瞰，重截一次
  if [ "${verdict#KEEP 非地圖}" != "$verdict" ]; then
    "$ADB" -s "$DEV" shell input tap $MAP_TAP >/dev/null 2>&1; sleep 3
    if cap "$CUR"; then
      verdict="$("$PY" "$DIR/prune_filter.py" "$CUR" 2>/dev/null)"
      printf '(切回鳥瞰重試) '
    fi
  fi
  case "$verdict" in
    "PRUNE empty"*)   pr_empty=$((pr_empty+1));   echo "🗑️  沒活動菇 → 刪" ;;
    "PRUNE crowded"*) pr_crowded=$((pr_crowded+1)); echo "🗑️  熱門爆滿(${verdict#PRUNE crowded }) → 刪" ;;
    "KEEP 畫面不對"*)
      printf '%s, %s\n' "$lat" "$lon" >> "$PART"; kept=$((kept+1)); uncertain=$((uncertain+1))
      echo "⚠️ ${verdict#KEEP } → 保留" ;;
    KEEP*)
      printf '%s, %s\n' "$lat" "$lon" >> "$PART"; kept=$((kept+1))
      echo "✅ 保留 ${verdict#KEEP }" ;;
    *)  # 判定異常 → 保守保留
      printf '%s, %s\n' "$lat" "$lon" >> "$PART"; kept=$((kept+1)); uncertain=$((uncertain+1))
      echo "？ 判定異常(${verdict:-空}) → 保留" ;;
  esac
done

mv -f "$PART" "$OUT"   # 整份跑完才產出正式精簡表（在此之前 App/掃描看到的是原版，不會誤用半成品）

echo "----------------------------------------------------------------------"
echo "完成：掃 $scanned 點 → 保留 $kept（含不確定保留 $uncertain）、刪除 $((pr_empty+pr_crowded))（沒菇 $pr_empty／熱門 $pr_crowded）"
out_n=$(grep -cE '[0-9]' "$OUT" 2>/dev/null); out_n=${out_n:-0}
echo "精簡表：$OUT（$out_n 點）"
