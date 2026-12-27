#!/bin/bash
# loc_setup.sh — 一次性設定（每次 BlueStacks 重開後跑一次）
# 給 shell mock_location 權限 + 建立 gps/network/fused 測試供應器並啟用。
# 之後用 loc_move.sh 設位，不需要 GPS飛粒菇。
#
# 重點：一定要含 fused（Pikmin 讀的是 fused），且設位時用高精度（--accuracy 1），
#       才能蓋過 BlueStacks 自己注入的真 GPS 訊號。
set -uo pipefail
ADB="${BS_ADB:-/Applications/BlueStacks.app/Contents/MacOS/hd-adb}"
DEV="${BS_ADB_DEV:-127.0.0.1:5555}"
"$ADB" connect "$DEV" >/dev/null 2>&1
if [ "$("$ADB" -s "$DEV" get-state 2>/dev/null)" != "device" ]; then
  echo "❌ adb 連不上 $DEV（BlueStacks + ADB 有開？）"; exit 3
fi
sh(){ "$ADB" -s "$DEV" shell "$@"; }
sh am force-stop com.r793030.gpsverygood >/dev/null 2>&1 || true   # 關飛粒菇避免打架
sh appops set com.android.shell android:mock_location allow >/dev/null 2>&1 || true
for p in gps network fused; do
  sh cmd location providers remove-test-provider "$p" >/dev/null 2>&1 || true
  sh cmd location providers add-test-provider "$p" >/dev/null 2>&1 || true
  sh cmd location providers set-test-provider-enabled "$p" true >/dev/null 2>&1 || true
done
echo "✅ 定位測試供應器就緒（gps/network/fused）。可用 loc_move.sh <lat> <lon> 設位。"
