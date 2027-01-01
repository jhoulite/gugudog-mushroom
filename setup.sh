#!/bin/bash
# setup.sh — 一次裝好咕咕狗：Python 環境、文字辨識工具、虛擬手機、App。可以重複執行，做過的會跳過。
#   ./setup.sh              全部安裝
#   ./setup.sh --no-phone   不裝虛擬手機（只看 App、跑測試與評估）
set -euo pipefail
cd "$(dirname "$0")"
PHONE=1; [ "${1:-}" = "--no-phone" ] && PHONE=0

# 1) 先把缺的東西一次列完
missing=()
[ "$(uname -s)-$(uname -m)" = "Darwin-arm64" ] || missing+=("Apple 晶片的 Mac（這台不是）")
xcode-select -p > /dev/null 2>&1 || missing+=("Xcode Command Line Tools：執行 xcode-select --install")
PY=""
for p in python3 python3.14 python3.13 python3.12; do
  command -v "$p" > /dev/null && "$p" -c 'import sys; sys.exit(sys.version_info < (3, 12))' 2> /dev/null && { PY="$p"; break; }
done
[ -n "$PY" ] || missing+=("Python 3.12 以上：https://www.python.org/downloads/")
if [ $PHONE = 1 ] && [ ! -d "/Applications/Android Studio.app" ] && [ ! -d "$HOME/Applications/Android Studio.app" ]; then
  missing+=("Android Studio：https://developer.android.com/studio（不需要掃描的話，可以改用 ./setup.sh --no-phone）")
fi
if [ ${#missing[@]} -gt 0 ]; then
  echo "❌ 請先準備好這些，再執行一次："; printf '   - %s\n' "${missing[@]}"; exit 1
fi

echo "【1/4】Python 環境"
if ! engine/venv/bin/python -c 'import cv2, numpy' 2> /dev/null; then
  "$PY" -m venv --clear engine/venv
  engine/venv/bin/pip install -q --disable-pip-version-check -r engine/requirements.txt
fi
echo "【2/4】文字辨識工具"
[ engine/ocr -nt engine/ocr.swift ] || swiftc engine/ocr.swift -o engine/ocr
echo "【3/4】虛擬手機"
if [ $PHONE = 1 ]; then engine/create_avd.sh; else echo "（略過）"; fi
echo "【4/4】咕咕狗 App"
app/build_app.sh

open app/GuguDogMushroom.app
echo
echo "🎉 裝好了，咕咕狗已經打開。"
if [ $PHONE = 1 ]; then
  echo "第一次使用：按視窗上方的「開啟虛擬手機和皮克敏」，在手機裡登入 Google、安裝 Pikmin Bloom，"
  echo "再登入遊戲並允許定位，最後按「重新檢查」。"
fi
