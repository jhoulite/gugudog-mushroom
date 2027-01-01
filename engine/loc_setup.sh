#!/bin/bash
# loc_setup.sh — 一次性設定（每次虛擬手機重開後跑一次）
# 給 shell mock_location 權限 + 建立 gps/network/fused 測試供應器並啟用。
# 之後用 loc_move.sh 設位，不需要 GPS飛粒菇。
#
# 重點：一定要含 fused（Pikmin 讀的是 fused），且設位時用高精度（--accuracy 1），
#       才能蓋過模擬器自己的 GPS 訊號。
set -uo pipefail
. "$(cd "$(dirname "$0")" && pwd)/device.sh"      # 設定 ADB、DEV
need_device
sh(){ "$ADB" -s "$DEV" shell "$@"; }
sh appops set com.android.shell android:mock_location allow >/dev/null 2>&1 || true
for p in gps network fused; do
  sh cmd location providers remove-test-provider "$p" >/dev/null 2>&1 || true
  sh cmd location providers add-test-provider "$p" >/dev/null 2>&1 || true
  sh cmd location providers set-test-provider-enabled "$p" true >/dev/null 2>&1 || true
done
echo "✅ 定位測試供應器就緒（gps/network/fused）。可用 loc_move.sh <lat> <lon> 設位。"
