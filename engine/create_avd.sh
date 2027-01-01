#!/bin/bash
# create_avd.sh — 建立咕咕狗用的虛擬手機（只要做一次）。已經有同名的就不動它。
# 前置：Android Studio 裝好，並在 Settings → Languages & Frameworks → Android SDK → SDK Tools
#       勾選安裝「Android SDK Command-line Tools」。
# 建好後：打開虛擬手機 → 在 Play 商店登入並安裝 Pikmin Bloom → 登入遊戲、允許定位。
set -euo pipefail
SDK="$HOME/Library/Android/sdk"
AVD="${PIKMIN_AVD:-GuguDog_Pixel2}"
IMAGE="system-images;android-33;google_apis_playstore;arm64-v8a"     # Android 13，有 Play 商店
TOOLS="$SDK/cmdline-tools/latest/bin"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"

[ -x "$TOOLS/avdmanager" ] || { echo "❌ 找不到 Command-line Tools，請先照這個檔案開頭的說明安裝。"; exit 1; }
[ -e "$HOME/.android/avd/$AVD.ini" ] && { echo "✅ 虛擬手機 $AVD 已經建好了，不需要再做。"; exit 0; }
[ -d "$SDK/system-images/android-33/google_apis_playstore/arm64-v8a" ] || "$TOOLS/sdkmanager" --sdk_root="$SDK" "$IMAGE"
"$TOOLS/avdmanager" create avd -n "$AVD" -k "$IMAGE" -d pixel_2 < /dev/null > /dev/null   # Pixel 2＝1080×1920（9:16）

/usr/bin/python3 - "$HOME/.android/avd/$AVD.avd/config.ini" "$AVD" <<'PY'
import sys
path, name = sys.argv[1:]
cfg = dict(l.rstrip("\n").split("=", 1) for l in open(path) if "=" in l)
cfg = {k.strip(): v.strip() for k, v in cfg.items()}
cfg.update({
    "avd.ini.displayname": name.replace("_", " "),
    "hw.ramSize": "6144", "hw.cpu.ncore": "4", "disk.dataPartition.size": "10G",
    "hw.gpu.enabled": "yes", "hw.gpu.mode": "host",
    "hw.keyboard": "no",        # 開著的話，遊戲以為有實體鍵盤，會把螢幕鍵盤收掉
    "hw.mainKeys": "yes",       # 不顯示導覽列；顯示的話遊戲按鈕會往上移，認不到
    "fastboot.forceColdBoot": "yes", "fastboot.forceFastBoot": "no",
    "showDeviceFrame": "no",
})
open(path, "w").write("".join(f"{k}={v}\n" for k, v in cfg.items()))
PY
echo "✅ 建好了：$AVD。執行 engine/venv/bin/python engine/pikmin_ready.py --open 就會打開。"
