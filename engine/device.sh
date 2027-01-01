# device.sh — 找到咕咕狗用的虛擬手機，設定 ADB 和 DEV。給其他腳本 source，不要直接執行。
# 可用環境變數覆寫：PIKMIN_ADB（adb 路徑）、PIKMIN_AVD（虛擬手機名稱）、PIKMIN_ADB_DEV（裝置，設了就不找）。
ADB="${PIKMIN_ADB:-$HOME/Library/Android/sdk/platform-tools/adb}"
AVD="${PIKMIN_AVD:-GuguDog_Pixel2}"
DEV="${PIKMIN_ADB_DEV:-}"
if [ -z "$DEV" ]; then
  # 可能同時開著別台虛擬手機，所以認名稱，不認編號
  for d in $("$ADB" devices 2>/dev/null | awk '$2=="device" && $1 ~ /^emulator-/{print $1}'); do
    if [ "$("$ADB" -s "$d" emu avd name 2>/dev/null | head -1 | tr -d '\r')" = "$AVD" ]; then DEV="$d"; break; fi
  done
  [ -n "$DEV" ] && export PIKMIN_ADB_DEV="$DEV"     # 子腳本沿用，不用每一點都重找
fi
DEV="${DEV:-not-running}"                            # 找不到時讓後面的指令明確失敗，不會誤用別台
need_device(){
  [ "$("$ADB" -s "$DEV" get-state 2>/dev/null)" = "device" ] && return
  echo "❌ 找不到虛擬手機 $AVD（有開嗎？可以用咕咕狗上方的「開啟」按鈕，或執行 pikmin_ready.py --open）"; exit 3
}
