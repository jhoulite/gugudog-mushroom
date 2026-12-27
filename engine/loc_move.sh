#!/bin/bash
# loc_move.sh <lat> <lon> [等待秒數]
# 把 Pikmin 的位置移到指定座標（不用飛粒菇、不用剪貼簿）。需先跑過 loc_setup.sh。
#
# 純等待版（2026-10-13）：只透過 ADB 設座標，然後「留在 Pikmin 內」等它自己把定位更新過去，
# **完全不回 BlueStacks 桌面、不背景→前景 toggle、不 open -a BlueStacks**（都不搶 macOS 焦點）。
#   1) 三個供應器 set-test-provider-location gps/network/fused --accuracy 1（蓋過 BlueStacks 真 GPS）
#   2) 等 <等待秒數>，期間每 2 秒重送一次座標：Pikmin 前景時約每 5~8 秒自己輪詢系統定位、地圖自動跳過去+recenter
# ⚠️ 收斂時間實測：t=6s 還會「延遲一拍」（畫面停在上一個點）→ 連續掃描會漏點；**t≥9s 才穩定正確**。
#    故等待秒數下限鎖 10s（預設 11s 留餘裕）。要再快只能改回 toggle 版（備份見 PHASE2.md / scratchpad）。
# 驗證：5 連點純等待在 t≥9s 全部對上 toggle 版 ground truth（53.180/53.170/53.160 有菇、53.165/53.175 無菇）。
# 介面不變：成功印 "OK <lat> <lon>" exit 0；失敗 "FAIL ..." exit≠0（App 會據此重跑 loc_setup 重試）。
set -uo pipefail
LAT="${1:-}"; LON="${2:-}"; WAIT="${3:-11}"
if [ -z "$LAT" ] || [ -z "$LON" ]; then echo "用法: loc_move.sh <lat> <lon> [等待秒數]"; exit 2; fi
MINWAIT="${LOC_MOVE_MINWAIT:-10}"       # 純等待收斂下限；低於此 Pikmin 常還沒更新→漏點
case "$WAIT" in ''|*[!0-9]*) WAIT=11;; esac
[ "$WAIT" -lt "$MINWAIT" ] && WAIT="$MINWAIT"
ADB="${BS_ADB:-/Applications/BlueStacks.app/Contents/MacOS/hd-adb}"
DEV="${BS_ADB_DEV:-127.0.0.1:5555}"
sh(){ "$ADB" -s "$DEV" shell "$@"; }

setloc(){ for p in gps network fused; do
  sh cmd location providers set-test-provider-location "$p" --location "$LAT","$LON" --accuracy 1 >/dev/null 2>&1
done; }

fused_ok(){
  local ml; ml="$(sh dumpsys location 2>/dev/null | grep -i 'last location' | grep fused | head -1 | grep -oE -- '-?[0-9]{1,3}\.[0-9]+,-?[0-9]{1,3}\.[0-9]+' | head -1)"
  [ -n "$ml" ] || return 1
  local a b; a="${ml%%,*}"; b="${ml##*,}"
  awk -v a="$a" -v b="$LAT" 'BEGIN{exit !(sprintf("%.3f",a)==sprintf("%.3f",b))}' \
  && awk -v a="$b" -v b="$LON" 'BEGIN{exit !(sprintf("%.3f",a)==sprintf("%.3f",b))}'
}

# 1) 設位（若 fused 沒蓋過 → BlueStacks 收回了 gps 供應器 → 重新搶一次）
setloc
if ! fused_ok; then
  for p in gps network fused; do
    sh cmd location providers add-test-provider "$p" >/dev/null 2>&1 || true
    sh cmd location providers set-test-provider-enabled "$p" true >/dev/null 2>&1 || true
  done
  setloc
fi
fused_ok || { echo "FAIL 無法設定 fused 位置"; exit 1; }

# 2) 留在 Pikmin 內純等待它自己更新（不回桌面、不切背景、不搶焦點）
# 等待期間每 2 秒重送一次：loc_setup 剛重建供應器時，遊戲會漏接第一次設位，只送一次的話等 60 秒也不會動
#（2026-12-26 實測）→ 每次掃描的第一點會拿到上一個地點的畫面。
end=$((SECONDS + WAIT))
while [ "$SECONDS" -lt "$end" ]; do sleep 2; setloc; done
echo "OK $LAT $LON"
