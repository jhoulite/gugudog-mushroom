#!/bin/bash
# create_avd.sh — 建立咕咕狗用的虛擬手機（只要做一次）。已經有同名的就不動它。
# 通常由根目錄的 setup.sh 呼叫，也可以單獨執行。前置：裝好 Android Studio。
# 手機的設定在 avd_config.ini。缺少的 Android 工具會從 Google 官方下載，授權條款由使用者自己同意。
set -euo pipefail
cd "$(dirname "$0")"
SDK="$HOME/Library/Android/sdk"
AVD="${PIKMIN_AVD:-GuguDog_Pixel2}"
AVD_HOME="$HOME/.android/avd"
IMAGE="system-images;android-33;google_apis_playstore;arm64-v8a"     # Android 13，有 Play 商店
TOOLS="$SDK/cmdline-tools/latest"
TOOLS_ZIP="commandlinetools-mac_arm64-17093898_latest.zip"
TOOLS_SHA1="5b48dd166df0f8c1fd468a2420f1b763df069a9c"                 # 出自 Google 的 repository2-3.xml

[ -e "$AVD_HOME/$AVD.ini" ] && { echo "✅ 虛擬手機 $AVD 已經建好了，不需要再做。"; exit 0; }

if [ -z "${JAVA_HOME:-}" ]; then
  for app in "/Applications/Android Studio.app" "$HOME/Applications/Android Studio.app"; do
    [ -d "$app/Contents/jbr/Contents/Home" ] && { export JAVA_HOME="$app/Contents/jbr/Contents/Home"; break; }
  done
fi
[ -n "${JAVA_HOME:-}" ] || { echo "❌ 找不到 Android Studio。請先安裝：https://developer.android.com/studio"; exit 1; }

if [ ! -x "$TOOLS/bin/avdmanager" ]; then
  echo "▶︎ 下載 Android 命令列工具（約 150 MB，Google 官方）…"
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  curl -fL --progress-bar -o "$tmp/$TOOLS_ZIP" "https://dl.google.com/android/repository/$TOOLS_ZIP"
  echo "$TOOLS_SHA1  $tmp/$TOOLS_ZIP" | shasum -c - > /dev/null || { echo "❌ 下載的檔案不完整，請再執行一次。"; exit 1; }
  ditto -xk "$tmp/$TOOLS_ZIP" "$tmp/out"
  mkdir -p "$SDK/cmdline-tools"
  mv "$tmp/out/cmdline-tools" "$TOOLS"
fi

find_missing(){
  need=()
  [ -x "$SDK/platform-tools/adb" ] || need+=("platform-tools")
  [ -x "$SDK/emulator/emulator" ] || need+=("emulator")
  [ -d "$SDK/system-images/android-33/google_apis_playstore/arm64-v8a" ] || need+=("$IMAGE")
}
find_missing
if [ ${#need[@]} -gt 0 ]; then
  echo "▶︎ 下載模擬器和 Android 13 系統（幾 GB，要等一陣子）。出現授權條款時，看完同意請輸入 y。"
  "$TOOLS/bin/sdkmanager" --sdk_root="$SDK" "${need[@]}" || true
  find_missing                                                        # sdkmanager 失敗也可能回報成功，所以自己確認
  [ ${#need[@]} -eq 0 ] || { echo "❌ 這些沒有裝好：${need[*]}。請確認網路正常、已同意授權條款，再執行一次。"; exit 1; }
fi
mkdir -p "$SDK/platforms"                                             # 沒有這個資料夾，模擬器會認不得 SDK

echo "▶︎ 建立虛擬手機…"
export ANDROID_AVD_HOME="$AVD_HOME"; mkdir -p "$AVD_HOME"            # 資料夾不存在時，avdmanager 會建到別的位置
"$TOOLS/bin/avdmanager" create avd -n "$AVD" -k "$IMAGE" -d pixel_2 < /dev/null > /dev/null
/usr/bin/python3 - "$AVD_HOME/$AVD.avd/config.ini" avd_config.ini "$AVD" "$(sysctl -n hw.memsize)" <<'PY'
import sys
path, ours, name, mac_bytes = sys.argv[1:]
def read(p):
    pairs = (l.split("=", 1) for l in open(p, encoding="utf-8") if "=" in l and not l.startswith("#"))
    return {k.strip(): v.strip() for k, v in pairs}
cfg = {**read(path), **read(ours), "avd.ini.displayname": name.replace("_", " ")}
if int(mac_bytes) < 12 * 2**30:
    cfg["hw.ramSize"] = "4096"                                        # 8 GB 的 Mac 給手機 6 GB 太多
open(path, "w", encoding="utf-8").write("".join(f"{k}={v}\n" for k, v in cfg.items()))
PY
echo "✅ 虛擬手機 $AVD 建好了。"
