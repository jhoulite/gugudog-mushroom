#!/bin/bash
# ⚠️ 舊版，只適用 BlueStacks＋GPS飛粒菇，2027-01 起已停用。改定位請用 loc_move.sh。
# set_gps.sh <lat> <lon>
# 用「GPS飛粒菇」把 BlueStacks 的模擬定位設到指定座標，並「真的停在固定定位中」。
# 階段 2 的底層積木。流程/坑見 ../PHASE2.md。
#
# 驗證方式（重要）：
#   - 真實狀態看畫面「停止」鈕在不在（粉紅膠囊=固定定位中；待機時沒有）。
#     ⚠️ 不能只信 adb「last mock location」——它停了也會留著舊值（會假陽性）。
#   - 座標正確性再用 adb dumpsys 比對（到小數第 3 位）。
#
# 需求：BlueStacks 執行中、ADB 已開、cliclick、venv(cv2)、螢幕錄製+輔助使用權限。
# 輸出：成功印 "OK <lat> <lon>" exit 0；失敗 "FAIL ..." exit≠0。進度走 stderr。
set -uo pipefail

LAT="${1:-}"; LON="${2:-}"
if [ -z "$LAT" ] || [ -z "$LON" ]; then echo "用法: set_gps.sh <lat> <lon>"; exit 2; fi

DIR="$(cd "$(dirname "$0")" && pwd)"
ADB="${BS_ADB:-/Applications/BlueStacks.app/Contents/MacOS/hd-adb}"
DEV="${BS_ADB_DEV:-127.0.0.1:5555}"
CLICLICK="$(command -v cliclick || echo /opt/homebrew/bin/cliclick)"
PY="$DIR/venv/bin/python"
GPS_ACT="com.r793030.gpsverygood/.MainActivity"

# 視窗相對點（校準於 528x914 視窗；縮放改變需重新校準，見 PHASE2.md）
STOP_RX=421;  STOP_RY=857
PASTE_RX=425; PASTE_RY=663
START_RX=248; START_RY=814
OK_RX=406;    OK_RY=552

TMP="$(mktemp -t setgps).png"; trap 'rm -f "$TMP"' EXIT
log(){ echo "[set_gps] $*" >&2; }

# --- adb 連線 ---
"$ADB" connect "$DEV" >/dev/null 2>&1
if [ "$("$ADB" -s "$DEV" get-state 2>/dev/null)" != "device" ]; then
  log "❌ adb 連不上 $DEV（BlueStacks 有開？ADB 有開？）"; exit 3
fi

# --- 視窗座標（動態取）---
if ! read -r X Y W H < <("$DIR/winbounds" 2>/dev/null); then
  log "❌ 找不到 BlueStacks 視窗"; exit 4
fi
click(){ "$CLICLICK" c:$((X+$1)),$((Y+$2)) >/dev/null; }

# --- 真實狀態：固定定位中？（停止鈕粉紅膠囊在不在）---
is_fixed(){
  local wid; wid=$("$DIR/winid" 2>/dev/null) || return 1
  screencapture -x -o -l"$wid" "$TMP" 2>/dev/null || return 1
  "$PY" - "$TMP" <<'PY'
import cv2, sys
img = cv2.imread(sys.argv[1])
if img is None: sys.exit(2)
roi = img[1686:1746, 790:900]                 # 停止鈕區域(px，2x 視窗)
b, g, r = [float(roi[:, :, i].mean()) for i in range(3)]
sys.exit(0 if (r > 200 and r - b > 15) else 1)  # 粉紅=固定定位中；白=待機
PY
}

# --- adb mock 座標（"lat lon" 或空）與比對 ---
mock_latlon(){ "$ADB" -s "$DEV" shell dumpsys location 2>/dev/null \
  | grep -i 'last mock location' | head -1 \
  | grep -oE -- '-?[0-9]{1,3}\.[0-9]+,-?[0-9]{1,3}\.[0-9]+' | head -1 | tr ',' ' '; }
coord_ok(){
  local ml; ml="$(mock_latlon)"; [ -n "$ml" ] || return 1
  local a b; read -r a b <<<"$ml"
  awk -v a="$a" -v b="$LAT" 'BEGIN{exit !(sprintf("%.3f",a)==sprintf("%.3f",b))}' \
  && awk -v a="$b" -v b="$LON" 'BEGIN{exit !(sprintf("%.3f",a)==sprintf("%.3f",b))}'
}

# --- Mac→Android 剪貼簿同步（BlueStacks 要真的失焦再得焦）---
sync_clipboard(){
  printf '%s, %s' "$LAT" "$LON" | pbcopy
  osascript -e 'tell application "Finder" to activate' >/dev/null 2>&1; sleep 2
  open -a BlueStacks; sleep 2.5
}

# --- 按開始直到「固定定位中」（處理每次都可能跳的權限彈窗）---
reach_fixed(){
  local i
  for i in 1 2 3 4; do
    if is_fixed; then return 0; fi
    click "$START_RX" "$START_RY"; sleep 1.6
    if is_fixed; then return 0; fi
    click "$OK_RX" "$OK_RY"; sleep 1     # 沒固定成功→多半是彈窗→知道了，下輪再按開始
  done
  is_fixed
}

log "目標 $LAT, $LON ；視窗 ($X,$Y ${W}x${H})"
"$ADB" -s "$DEV" shell am start -n "$GPS_ACT" >/dev/null 2>&1
open -a BlueStacks; sleep 1.5

for attempt in 1 2 3; do
  click "$STOP_RX" "$STOP_RY"; sleep 1       # 停止（重置；待機時無害）
  sync_clipboard                             # 設剪貼簿 + 焦點循環
  click "$PASTE_RX" "$PASTE_RY"; sleep 1.2   # 貼上（停止後才貼）
  if reach_fixed; then
    if coord_ok; then
      ml="$(mock_latlon)"; log "✅ 固定定位中且座標正確：mock=$ml（第 $attempt 輪）"
      echo "OK $ml"; exit 0
    fi
    log "⚠️ 已固定但座標不符（mock=$(mock_latlon)），重試…"
  else
    log "⚠️ 第 $attempt 輪沒進入固定定位中，重試…"
  fi
done

log "❌ 失敗：mock=$(mock_latlon)"
echo "FAIL $(mock_latlon)"; exit 1
