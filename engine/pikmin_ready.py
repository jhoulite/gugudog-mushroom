#!/usr/bin/env python3
"""啟動檢查：Android 模擬器有裝、虛擬手機有開、皮克敏在地圖上（縮到最小、置中、朝北；不對就調好）。

用法：venv/bin/python pikmin_ready.py [--open | --fix-map]
  --open     虛擬手機或皮克敏沒開時，直接打開並等它開好
  --fix-map  給掃描／剪枝腳本用：只調地圖，印一行結果

輸出每行一個 JSON：
  {"event":"progress","text":...}
  {"event":"result","ready":bool,"items":[{"id","state","text"}],"hint":str|null,"open_label":str|null}
state：ok 通過｜problem 要處理｜unknown 無法確認｜skipped 沒檢查

設計見 docs/STARTUP_CHECK.md。彈窗或認不得的畫面一律不點；只有看到按鈕才按那個位置。
"""
import json
import os
import re
import subprocess
import sys
import time

import cv2
import numpy as np

import screen_state as SS
from screen_state import read_screen, same_view

PIKMIN = "com.nianticlabs.pikmin"
SDK = os.path.expanduser("~/Library/Android/sdk")
AVD = os.environ.get("PIKMIN_AVD", "GuguDog_Pixel2")
PINCH_JAR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pinch", "pinch.jar")
PHONE_JAR = "/data/local/tmp/pinch.jar"
TILT_OK = 3.0          # 指北針量測本身約有 1.5 度誤差
MAX_PINCH = 4

HINT_INSTALL = "請先安裝 Android Studio，再按「重新檢查」。"
HINT_CREATE = "請在終端機執行專案裡的 setup.sh 建立虛擬手機，再按「重新檢查」。"
HINT_GET = "請在虛擬手機的 Play 商店登入 Google、安裝 Pikmin Bloom，再登入遊戲並允許定位。完成後按「重新檢查」。"
HINT_TAP = "請在虛擬手機裡點一下皮克敏的圖示，打開後再按「重新檢查」。"
HINT_POPUP = "可能有通知或彈窗擋住。請先關掉，回到首頁或地圖，再按「重新檢查」。"
HINT_LOST = "請確認虛擬手機還開著，再按「重新檢查」。"


class DeviceError(Exception):
    """和虛擬手機的連線出問題。"""


class Busy(Exception):
    """掃描、剪枝或移動正在使用虛擬手機。"""


class Device:
    def __init__(self):
        self.adb = os.environ.get("PIKMIN_ADB", SDK + "/platform-tools/adb")
        self.emulator = SDK + "/emulator/emulator"
        self.dev = os.environ.get("PIKMIN_ADB_DEV")
        self._size = None
        self._pinch_ready = False

    sleep = staticmethod(time.sleep)
    now = staticmethod(time.monotonic)

    def _run(self, args, timeout=15, binary=False):
        try:
            r = subprocess.run([self.adb, *args], stdin=subprocess.DEVNULL, capture_output=True, timeout=timeout)
        except (subprocess.TimeoutExpired, OSError) as e:
            raise DeviceError(str(e))
        return r.stdout if binary else r.stdout.decode("utf-8", "replace")

    def _shell(self, cmd, timeout=15):
        return self._run(["-s", self.dev or "not-running", "shell", cmd], timeout)

    # --- 環境 ---
    def installed(self): return os.path.exists(self.adb) and os.path.exists(self.emulator)

    def created(self): return os.path.exists(os.path.expanduser(f"~/.android/avd/{AVD}.ini"))

    def running(self):
        return subprocess.run(["pgrep", "-f", f"qemu-system.*-avd {AVD}( |$)"], capture_output=True).returncode == 0

    def _find(self):
        """可能同時開著別台虛擬手機，所以認名稱，不認編號。"""
        for d in re.findall(r"^(emulator-\d+)\s+device$", self._run(["devices"], 8), re.M):
            if self._run(["-s", d, "emu", "avd", "name"], 8).split("\n")[0].strip() == AVD:
                return d
        return None

    def connect(self):
        try:
            self.dev = self.dev or self._find()
            return self.dev is not None and self._shell("getprop sys.boot_completed", 8).strip() == "1"
        except DeviceError:
            return False

    def use_fast_network(self):
        """模擬的 Wi-Fi 很慢、常查不到網址；關掉就會走模擬行動網路（一樣是用 Mac 的網路）。"""
        if self._shell("settings get global wifi_on").strip() == "1":
            self._shell("svc wifi disable")

    def busy(self):
        pat = r"^[^ ]*bash .*(scan_coords|prune_coords|loc_move|set_gps)\.sh"
        return subprocess.run(["pgrep", "-f", pat], capture_output=True).returncode == 0

    def open_phone(self):
        # 不存快照：完整開機只要約 15 秒，關機存快照反而要更久
        subprocess.Popen([self.emulator, "-avd", AVD, "-no-snapshot"], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)

    # --- 皮克敏 ---
    def foreground(self):
        m = re.search(r"topResumedActivity=.*? ([\w.]+)/", self._shell("dumpsys activity activities"))
        return m.group(1) if m else ""

    def has_pikmin(self): return "package:" in self._shell(f"pm path {PIKMIN}")

    def open_store(self):
        self._shell(f"am start -a android.intent.action.VIEW -d 'market://details?id={PIKMIN}'")

    def open_pikmin(self):
        # 不能用 monkey：這台虛擬手機沒有實體按鍵，monkey 會直接失敗
        self._shell(f'am start -n "$(cmd package resolve-activity --brief -c android.intent.category.LAUNCHER '
                    f'{PIKMIN} | tail -1)"')

    def screenshot(self):
        data = self._run(["-s", self.dev or "not-running", "exec-out", "screencap", "-p"], 15, binary=True)
        img = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR) if data else None
        if img is None:
            raise DeviceError("截圖失敗")
        self._size = img.shape[1], img.shape[0]
        return img

    def tap(self, at):
        w, h = self._size or (SS.W, SS.H)
        self._shell(f"input tap {round(at[0] * w / SS.W)} {round(at[1] * h / SS.H)}")

    def pinch(self):
        """兩指往中心縮（地圖縮小）。Android 內建指令只有單指，所以用 pinch/Pinch.java。"""
        if not self._pinch_ready:
            self._run(["-s", self.dev, "push", PINCH_JAR, PHONE_JAR])
            self._pinch_ready = True
        w, h = self._size or (SS.W, SS.H)
        k = w / SS.W
        out = self._shell(f"CLASSPATH={PHONE_JAR} app_process / Pinch "
                          f"{w / 2:.0f} {h / 2:.0f} {560 * k:.0f} {90 * k:.0f} 250", 20)
        if "OK" not in out:
            raise DeviceError("縮放手勢沒有送達")


# --- 流程 ---

def _wait_until(dev, ok, timeout, every=1.0):
    """重複截圖直到 ok(狀態)，回傳最後的 (截圖, 狀態)。"""
    end = dev.now() + timeout
    while True:
        img = dev.screenshot()
        s = read_screen(img)
        if ok(s) or dev.now() >= end:
            return img, s
        dev.sleep(every)


def _touch(dev, action, *args):
    if dev.busy():
        raise Busy()
    action(*args)
    dev.sleep(1.2)


def prepare_map(dev, say, load_timeout=4):
    """把皮克敏帶到地圖並調好。回傳 (state, text, hint)。"""
    img, s = _wait_until(dev, lambda s: s["screen"] != "other", load_timeout)
    for start, button in (("home", SS.HOME_COMPASS), ("walk", SS.MAP_BUTTON)):
        if s["screen"] == start:
            say("正在切到地圖…")
            _touch(dev, dev.tap, button)
            img, s = _wait_until(dev, lambda s: s["screen"] not in (start, "other"), 10)
    if s["screen"] != "map":
        return "problem", "皮克敏不在地圖畫面", HINT_POPUP

    say("正在把地圖縮到最小、置中…")

    def settle():
        nonlocal img, s
        if abs(s["tilt"]) > TILT_OK:
            _touch(dev, dev.tap, s["north"])
            img, s = _wait_until(dev, lambda s: abs(s["tilt"]) <= TILT_OK, 3)
        if s["recenter"]:
            _touch(dev, dev.tap, SS.RECENTER)
            img, s = _wait_until(dev, lambda s: not s["recenter"], 4)

    settle()
    zoom = "unknown"
    if s["screen"] == "map" and not s["recenter"]:
        # 先置中，準心鈕才會消失；縮放後它重新出現，才證明手勢真的有送到遊戲
        for n in range(MAX_PINCH):
            before = img
            _touch(dev, dev.pinch)
            img, s = _wait_until(dev, lambda s: s["recenter"], 3)
            if not s["recenter"]:
                break
            zoom = same_view(before, img)
            if zoom == "same" or (zoom == "unknown" and n):
                break
        if s["screen"] == "map":
            settle()

    if s["screen"] != "map":
        return "problem", "皮克敏不在地圖畫面", HINT_POPUP
    if s["recenter"] or abs(s["tilt"]) > TILT_OK:
        return "unknown", "無法確認地圖是否置中", "請看一下皮克敏的畫面，再按「重新檢查」。"
    if zoom != "same":
        return "unknown", "無法確認是否縮到最小", "畫面上可比對的東西太少，或手勢沒有反應。請自己看一下地圖是否已縮到最小。"
    return "ok", "地圖已縮到最小並置中", None


def fix_map(dev):
    """掃描途中畫面跑掉時調回地圖。呼叫者就是掃描腳本，所以不檢查 busy。回傳 (state, text)。"""
    dev.busy = lambda: False
    try:
        return prepare_map(dev, lambda _t: None)[:2]
    except DeviceError:
        return "problem", "和虛擬手機的連線中斷"


def run(dev, open_apps, say):
    items = {"emulator": ("skipped", "Android 模擬器"), "phone": ("skipped", "虛擬手機"),
             "pikmin": ("skipped", "皮克敏畫面")}

    def result(hint=None, open_label=None):
        return {"event": "result", "ready": all(v[0] == "ok" for v in items.values()),
                "items": [{"id": k, "state": v[0], "text": v[1]} for k, v in items.items()],
                "hint": hint, "open_label": open_label}

    say("正在檢查虛擬手機…")
    if not dev.installed():
        items["emulator"] = "problem", "沒有安裝 Android 模擬器"
        return result(HINT_INSTALL)
    if not dev.created():
        items["emulator"] = "problem", "還沒建立虛擬手機"
        return result(HINT_CREATE)
    items["emulator"] = "ok", "模擬器已安裝"

    connected = False
    if dev.running():
        connected = dev.connect()
    elif not open_apps:
        items["phone"] = "problem", "虛擬手機沒開"
        return result(open_label="開啟虛擬手機和皮克敏")
    else:
        say("正在開啟虛擬手機…")
        dev.open_phone()
    if not connected:
        end = dev.now() + (120 if open_apps else 15)      # 剛開機時要等一下才連得上
        while not (connected := dev.connect()) and dev.now() < end:
            dev.sleep(2)
    if not connected:
        items["phone"] = "problem", "連不上虛擬手機"
        return result("虛擬手機可能還在開機，請等它開好再按「重新檢查」。還是不行的話，把虛擬手機關掉重開。")
    items["phone"] = "ok", "虛擬手機已開"

    if dev.busy():
        items["pikmin"] = "skipped", "掃描或移動進行中，先不檢查畫面"
        return result()
    try:
        dev.use_fast_network()
        load_timeout = 4
        if not dev.has_pikmin():
            if open_apps:
                dev.open_store()
            items["pikmin"] = "problem", "還沒安裝皮克敏"
            return result(HINT_GET, "到 Play 商店安裝皮克敏")
        if dev.foreground() != PIKMIN:
            if not open_apps:
                items["pikmin"] = "problem", "皮克敏沒開"
                return result(open_label="開啟皮克敏")
            say("正在開啟皮克敏…（遊戲跳出安全提醒時，請按「確定」）")
            end = dev.now() + 30
            dev.open_pikmin()
            while dev.foreground() != PIKMIN and dev.now() < end:
                dev.sleep(3)
                if dev.foreground() != PIKMIN:
                    dev.open_pikmin()
            if dev.foreground() != PIKMIN:
                items["pikmin"] = "problem", "皮克敏打不開"
                return result(HINT_TAP, "再試一次")
            load_timeout = 90
        state, text, hint = prepare_map(dev, say, load_timeout)
        items["pikmin"] = state, text
        return result(hint)
    except Busy:
        items["pikmin"] = "skipped", "掃描或移動進行中，先不檢查畫面"
        return result()
    except DeviceError:
        items["pikmin"] = "problem", "和虛擬手機的連線中斷"
        return result(HINT_LOST)


def _emit(obj):
    try:
        print(json.dumps(obj, ensure_ascii=False), flush=True)
    except BrokenPipeError:
        pass        # App 已關閉；仍把手上的調整做完，不要停在一半


if __name__ == "__main__":
    if "--fix-map" in sys.argv[1:]:
        print(" ".join(fix_map(Device())))
        sys.exit()
    _emit(run(Device(), "--open" in sys.argv[1:], lambda t: _emit({"event": "progress", "text": t})))
