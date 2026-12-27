#!/bin/bash
# scan_coords.sh <coords.txt> [選項]
# 完整巡座標迴圈：對每個座標 設定位(loc_move) → 截圖 → 辨識 → 符合就存檔、沒菇就刪點。
#
# 選項：
#   --giant | --normal | --both     尺寸篩選（預設 --both）
#   --slot noone|free2|any           空位（noone=完全沒人打，預設；free2=還有>=2空位(N<=3)；any=有菇即可）
#   --wait N                         每點移動後等 N 秒讓 Pikmin 更新定位+地圖+菇載入（預設 11；純等待版下限 10）
#   --outdir DIR                     符合的截圖存這裡（預設 App 結果庫 ~/Pictures/咕咕狗撿菇/scan_<時間>）
#   --start N                        從第 N 個座標開始（續掃用，預設 1）
#   --limit N                        最多掃 N 個座標（預設全部）
#
# 定位方式：用 ADB 的 cmd location 測試供應器（loc_move.sh，純等待版，不回桌面不切背景），約 14s/點。
# 前置（重要）：
#   - BlueStacks + Pikmin Bloom 開著，地圖縮到最小、置中（可先跑 `pikmin_ready.py --open` 自動調好）。
#   - `loc_setup.sh` 會自動跑，不用自己先跑。
#   - ADB 已開、venv(cv2)。（擷圖改用 adb screencap，不再需要 macOS 螢幕錄製權限或 cliclick/winid。）
set -uo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
ADB="${BS_ADB:-/Applications/BlueStacks.app/Contents/MacOS/hd-adb}"
DEV="${BS_ADB_DEV:-127.0.0.1:5555}"
PY="$DIR/venv/bin/python"
MAP_TAP="${PIKMIN_MAP_TAP:-}"           # Pikmin 底部「地圖(鳥瞰)」鈕的 Android 座標；留空=依實際解析度自動換算
# 擷圖：用 adb 原生 screencap（Android 畫面，無 BlueStacks 外框、解析度無關、不需 macOS 螢幕錄製權限）
# ⚠️ 舊版用 `screencapture -l<winid>` 抓 Mac 視窗——BlueStacks Air 視窗變小(552px)時菇體像素 < detect 門檻會全部漏抓。
cap(){ "$ADB" -s "$DEV" exec-out screencap -p > "$1" 2>/dev/null && [ -s "$1" ]; }

COORDS=""; WANT_G=1; WANT_N=1; SLOT="noone"; WAIT=11; OUTDIR=""; START=1; LIMIT=0
size_set=0
while [ $# -gt 0 ]; do
  case "$1" in
    --giant)  WANT_G=1; WANT_N=0; size_set=1;;
    --normal) WANT_G=0; WANT_N=1; size_set=1;;
    --both)   WANT_G=1; WANT_N=1; size_set=1;;
    --slot)   shift; SLOT="$1";;
    --wait)   shift; WAIT="$1";;
    --outdir) shift; OUTDIR="$1";;
    --start)  shift; START="$1";;
    --limit)  shift; LIMIT="$1";;
    --*)      echo "未知選項 $1"; exit 2;;
    *)        COORDS="$1";;
  esac; shift
done
[ -z "$COORDS" ] && { echo "用法: scan_coords.sh <coords.txt> [--giant|--normal|--both] [--slot noone|free2|any] [--wait N] [--outdir DIR] [--start N] [--limit N]"; exit 2; }
[ -f "$COORDS" ] || { echo "找不到座標檔：$COORDS"; exit 2; }

OUTDIR="${OUTDIR:-$HOME/Pictures/咕咕狗撿菇/scan_$(date +%Y%m%d_%H%M%S)}"
mkdir -p "$OUTDIR"
CUR="$(mktemp -t scancur).png"   # 暫存截圖（adb screencap 寫入）
trap 'rm -f "$CUR"' EXIT

"$ADB" connect "$DEV" >/dev/null 2>&1
if [ "$("$ADB" -s "$DEV" get-state 2>/dev/null)" != "device" ]; then
  echo "❌ adb 連不上 $DEV（BlueStacks + ADB 有開？）"; exit 3
fi
"$DIR/loc_setup.sh" >/dev/null 2>&1   # 確保定位測試供應器就緒（gps/network/fused）

# Android 原生解析度（換 BlueStacks/改解析度都自動適應）→ 地圖鈕座標依此比例換算
read -r SW SH < <("$ADB" -s "$DEV" shell wm size 2>/dev/null | grep -oE '[0-9]+x[0-9]+' | head -1 | tr 'x' ' ')
: "${SW:=1080}"; : "${SH:=1920}"
[ -z "$MAP_TAP" ] && MAP_TAP="$(awk -v w="$SW" -v h="$SH" 'BEGIN{printf "%d %d", w*0.547, h*0.943}')"  # 比例校準自 1080x1920 的 591,1810

# 讀座標（一行一組 "lat, lon"；跳過空行/無數字行）bash 3.2 無 mapfile
LINES=()
while IFS= read -r l; do LINES+=("$l"); done < <(grep -E '[0-9]' "$COORDS")
total=${#LINES[@]}
if [ "$WANT_G" = 1 ] && [ "$WANT_N" = 1 ]; then label_size="巨大/一般"
elif [ "$WANT_G" = 1 ]; then label_size="巨大"; else label_size="一般"; fi
echo "座標檔：$COORDS（$total 點）"
case "$SLOT" in noone) label_slot="沒人打";; free2) label_slot="≥2空位";; *) label_slot="有菇即可";; esac
echo "篩選：尺寸=$label_size  空位=$label_slot  每點等待=${WAIT}s"
echo "符合存到：$OUTDIR"
echo "----------------------------------------------------------------------"

found=0; scanned=0; pruned=0; wrong=0; end=$total
KEPT="$OUTDIR/kept_coords.txt"; : > "$KEPT"   # 有菇(值得保留)的點；完全沒菇的會被刪(不寫入)
[ "$LIMIT" -gt 0 ] && end=$(( START + LIMIT - 1 )) && [ $end -gt $total ] && end=$total

for (( idx=START; idx<=end; idx++ )); do
  line="${LINES[$((idx-1))]}"
  lat="$(printf '%s' "$line" | grep -oE -- '-?[0-9]+\.[0-9]+' | sed -n 1p)"
  lon="$(printf '%s' "$line" | grep -oE -- '-?[0-9]+\.[0-9]+' | sed -n 2p)"
  [ -z "$lat" ] || [ -z "$lon" ] && continue
  scanned=$((scanned+1))
  printf "[%d/%d] %s, %s … " "$idx" "$total" "$lat" "$lon"

  if ! "$DIR/loc_move.sh" "$lat" "$lon" "$WAIT" >/dev/null 2>&1; then
    printf '%s, %s\n' "$lat" "$lon" >> "$KEPT"   # 不確定→保留
    echo "⚠️ 定位失敗，保留此點"; continue
  fi

  if ! cap "$CUR"; then
    printf '%s, %s\n' "$lat" "$lon" >> "$KEPT"   # 不確定→保留
    echo "⚠️ 截圖失敗，保留此點"; continue
  fi

  verdict="$("$PY" "$DIR/scan_filter.py" "$CUR" "$WANT_G" "$WANT_N" "$SLOT" 2>/dev/null)"
  # 不在地圖（步行、首頁、彈窗）或沒置中 → 調回最小、置中的地圖再重截一次；彈窗不會亂點，下面會保留此點
  if [ "${verdict#NO 畫面不對}" != "$verdict" ]; then
    "$PY" "$DIR/pikmin_ready.py" --fix-map >/dev/null 2>&1
    if cap "$CUR"; then
      verdict="$("$PY" "$DIR/scan_filter.py" "$CUR" "$WANT_G" "$WANT_N" "$SLOT" 2>/dev/null)"
      printf '(調整畫面後重試) '
    fi
  fi
  # 解析度不是 9:16 時沒有上面的判斷，沿用地形顏色：非地圖 → 點底部「地圖」鈕切回鳥瞰，重截一次
  if [ "${verdict#NO 非地圖}" != "$verdict" ]; then
    "$ADB" -s "$DEV" shell input tap $MAP_TAP >/dev/null 2>&1; sleep 3
    if cap "$CUR"; then
      verdict="$("$PY" "$DIR/scan_filter.py" "$CUR" "$WANT_G" "$WANT_N" "$SLOT" 2>/dev/null)"
      printf '(切回鳥瞰重試) '
    fi
  fi
  case "$verdict" in
    MATCH*)
      found=$((found+1)); cp "$CUR" "$OUTDIR/${lat}_${lon}.png"
      printf '%s, %s\n' "$lat" "$lon" >> "$KEPT"
      echo "✅ ${verdict#MATCH } → 存 ${lat}_${lon}.png" ;;
    "NO 畫面不對"*)
      wrong=$((wrong+1)); printf '%s, %s\n' "$lat" "$lon" >> "$KEPT"
      echo "⚠️ ${verdict#NO } → 沒掃到，保留此點" ;;
    EMPTY*)
      pruned=$((pruned+1)); echo "🗑️  無任何菇 → 刪點" ;;   # 不寫入 KEPT = 刪掉
    *)
      printf '%s, %s\n' "$lat" "$lon" >> "$KEPT"
      echo "${verdict:-?}" ;;
  esac
done

kept_n=$(grep -cE '[0-9]' "$KEPT" 2>/dev/null || echo 0)
echo "----------------------------------------------------------------------"
echo "完成：掃 $scanned 點，符合 $found 點，刪除(無菇) $pruned 點，保留 $kept_n 點。"
[ "$wrong" -gt 0 ] && echo "⚠️ 有 $wrong 點因為畫面不對沒掃到（已保留）。請看一下皮克敏是不是有彈窗。"
echo "符合截圖 + 保留清單(kept_coords.txt) 在 $OUTDIR"
