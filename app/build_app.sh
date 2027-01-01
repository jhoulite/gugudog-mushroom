#!/bin/bash
# 編譯並打包成 GuguDogMushroom.app（可直接 open）
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-release}"          # release（預設）或 debug
echo "▶︎ swift build -c $CONFIG …"
swift build -c "$CONFIG"

BIN=".build/$CONFIG/GuguDogMushroom"
APP="GuguDogMushroom.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GuguDogMushroom"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # 換圖示見 icon/make_icon.swift
printf 'APPL????' > "$APP/Contents/PkgInfo"

# 用「穩定的簽章身分」簽章 → macOS 的權限（螢幕錄製/定位）會跨重建記住，不用每次重新授權。
# 預設自動挑一個可用身分（Apple Development / Developer ID / 自簽 GuguDog Dev）；
# 可用環境變數覆寫： CODESIGN_ID="身分名稱或 SHA-1" ./build_app.sh
# 沒有任何身分時可自建自簽憑證：Keychain Access → 憑證小幫手 → 建立憑證
#   （名稱 GuguDog Dev、身分類型 自我簽署根、憑證類型 Code Signing）。
SIGN_ID="${CODESIGN_ID:-}"
if [ -z "$SIGN_ID" ]; then
  SIGN_ID=$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -E '"(Apple Development|Developer ID Application|GuguDog Dev)' \
    | head -1 | awk '{print $2}' || true)      # 沒有簽章身分時 grep 會失敗，不能讓腳本就此中斷
fi
if [ -n "$SIGN_ID" ]; then
  echo "▶︎ codesign 簽章（$SIGN_ID）…"
  codesign --force --sign "$SIGN_ID" "$APP" \
    && echo "   已簽章：權限跨重建會記住（同一身分簽的就不會再被當成新 App）。" \
    || echo "   ⚠️ 簽章失敗（可能 Keychain 需按『總是允許』）。請在自己的終端機跑一次本腳本授權金鑰。"
else
  codesign --force --sign - "$APP" 2> /dev/null                 # 本機簽章：不用憑證也能在自己的 Mac 開啟
  echo "ℹ️ 沒有開發者簽章，改用本機簽章，可以正常使用。之後重新打包，macOS 可能會再問一次權限。"
fi

echo "✅ 已建立 $PWD/$APP"
echo "   執行： open \"$PWD/$APP\""
