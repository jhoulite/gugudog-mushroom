#!/usr/bin/env python3
"""啟動檢查：BlueStacks 有裝、ADB 有開、皮克敏在地圖上（縮到最小、置中、朝北；不對就調好）。

用法：venv/bin/python pikmin_ready.py [--open | --fix-map]
  --open     BlueStacks 或皮克敏沒開時，直接打開並等它開好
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
APP = "/Applications/BlueStacks.app"
CONF = "/Users/Shared/Library/Application Support/BlueStacks/bluestacks.conf"
TOUCH_NAME = "BlueStacks Virtual Touch"
ABS_MAX = 32767
TILT_OK = 3.0          # 指北針量測本身約有 1.5 度誤差
MAX_PINCH = 4

HINT_ADB = "請到 BlueStacks 的「設定 → 進階」打開「Android Debug Bridge (ADB)」，再按「重新檢查」。"
HINT_POPUP = "可能有通知或彈窗擋住。請先關掉，回到首頁或地圖，再按「重新檢查」。"
HINT_LOST = "請確認 BlueStacks 還開著，再按「重新檢查」。"


class DeviceError(Exception):
    """和 BlueStacks 的連線出問題。"""


class Busy(Exception):
    """掃描、剪枝或移動正在使用 BlueStacks。"""


def parse_adb_enabled(conf):
    m = re.search(r'^bst\.enable_adb_access="(\d)"', conf, re.M)
    return None if m is None else m.group(1) == "1"


def pinch_events(r0=560, r1=90, steps=7):
    """兩指往中心縮的觸控事件 [(type, code, value)]。兩指必須在同一直線上，否則地圖會被轉歪。"""
    ev, (dx, dy) = [], (0.75, -0.66)
    for k in range(steps + 1):
        r = r0 + (r1 - r0) * k / steps
        for slot, sign in ((0, -1), (1, 1)):
            ev.append((3, 47, slot))
            if k == 0:
                ev.append((3, 57, 100 + slot))
            ev.append((3, 53, round((SS.W / 2 + sign * r * dx) / SS.W * ABS_MAX)))
            ev.append((3, 54, round((SS.H / 2 + sign * r * dy) / SS.H * ABS_MAX)))
        if k == 0:
            ev.append((1, 330, 1))
        ev.append((0, 0, 0))
    for slot in (0, 1):
        ev += [(3, 47, slot), (3, 57, 4294967295)]      # 兩指都要放開
    return ev + [(1, 330, 0), (0, 0, 0)]


class Device:
    def __init__(self):
        self.adb = os.environ.get("BS_ADB", APP + "/Contents/MacOS/hd-adb")
        self.dev = os.environ.get("BS_ADB_DEV", "127.0.0.1:5555")
        self._size = self._touch = None

    sleep = staticmethod(time.sleep)
    now = staticmethod(time.monotonic)

    def _run(self, args, timeout=15, binary=False):
        try:
            r = subprocess.run([self.adb, *args], stdin=subprocess.DEVNULL, capture_output=True, timeout=timeout)
        except (subprocess.TimeoutExpired, OSError) as e:
            raise DeviceError(str(e))
        return r.stdout if binary else r.stdout.decode("utf-8", "replace")

    def _shell(self, cmd, timeout=15):
        return self._run(["-s", self.dev, "shell", cmd], timeout)

    # --- 環境 ---
    def installed(self): return os.path.exists(self.adb)

    def adb_enabled(self):
        try:
            with open(CONF, encoding="utf-8", errors="replace") as f:
                return parse_adb_enabled(f.read())
        except OSError:
            return None

    def bluestacks_running(self):
        return subprocess.run(["pgrep", "-x", "BlueStacks"], capture_output=True).returncode == 0

    def connect(self):
        try:
            self._run(["connect", self.dev], 8)
            return (self._run(["-s", self.dev, "get-state"], 8).strip() == "device"
                    and self._shell("getprop sys.boot_completed", 8).strip() == "1")
        except DeviceError:
            return False

    def busy(self):
        pat = r"^[^ ]*bash .*(scan_coords|prune_coords|loc_move|set_gps)\.sh"
        return subprocess.run(["pgrep", "-f", pat], capture_output=True).returncode == 0

    def open_bluestacks(self): subprocess.run(["open", "-a", APP], capture_output=True, timeout=15)

    # --- 皮克敏 ---
    def foreground(self):
        m = re.search(r"topResumedActivity=.*? ([\w.]+)/", self._shell("dumpsys activity activities"))
        return m.group(1) if m else ""

    def open_pikmin(self):
        self._shell(f"monkey -p {PIKMIN} -c android.intent.category.LAUNCHER 1")

    def screenshot(self):
        data = self._run(["-s", self.dev, "exec-out", "screencap", "-p"], 15, binary=True)
        img = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR) if data else None
        if img is None:
            raise DeviceError("截圖失敗")
        self._size = img.shape[1], img.shape[0]
        return img

    def tap(self, at):
        w, h = self._size or (SS.W, SS.H)
        self._shell(f"input tap {round(at[0] * w / SS.W)} {round(at[1] * h / SS.H)}")

    def pinch(self):
        if self._touch is None:
            m = re.search(r"add device \d+: (\S+)\s+name:\s+\"" + TOUCH_NAME, self._shell("getevent -pl"))
            if not m:
                raise DeviceError("找不到 BlueStacks 的觸控裝置")
            self._touch = m.group(1)
        self._shell("\n".join(f"sendevent {self._touch} {t} {c} {v}" for t, c, v in pinch_events()), 20)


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
            _touch(dev, dev.tap, SS.NORTH)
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
        return "problem", "和 BlueStacks 的連線中斷"


def run(dev, open_apps, say):
    items = {"bluestacks": ("skipped", "BlueStacks"), "adb": ("skipped", "ADB"), "pikmin": ("skipped", "皮克敏畫面")}

    def result(hint=None, open_label=None):
        return {"event": "result", "ready": all(v[0] == "ok" for v in items.values()),
                "items": [{"id": k, "state": v[0], "text": v[1]} for k, v in items.items()],
                "hint": hint, "open_label": open_label}

    say("正在檢查 BlueStacks…")
    if not dev.installed():
        items["bluestacks"] = "problem", "沒有安裝 BlueStacks"
        return result("請先安裝 BlueStacks Air，再按「重新檢查」。")
    items["bluestacks"] = "ok", "BlueStacks 已安裝"

    running, connected = dev.bluestacks_running(), False
    if running:
        connected = dev.connect()
    if not connected and dev.adb_enabled() is False:
        items["adb"] = "problem", "ADB 沒開"
        return result(HINT_ADB)
    if not running:
        if dev.adb_enabled():
            items["adb"] = "ok", "ADB 已開"
        else:
            items["adb"] = "unknown", "還無法確認 ADB"
        if not open_apps:
            items["pikmin"] = "problem", "BlueStacks 沒開"
            return result(open_label="開啟 BlueStacks 和皮克敏")
        say("正在開啟 BlueStacks…")
        dev.open_bluestacks()
    if not connected:
        end = dev.now() + (120 if open_apps else 15)      # 剛開機時要等一下才連得上
        while not (connected := dev.connect()) and dev.now() < end:
            dev.sleep(2)
    if not connected:
        items["adb"] = "problem", "連不上 BlueStacks"
        return result("BlueStacks 可能還在開機，請等它開好再按「重新檢查」。還是不行的話，把 BlueStacks 關掉重開。")
    items["adb"] = "ok", "ADB 已開"

    if dev.busy():
        items["pikmin"] = "skipped", "掃描或移動進行中，先不檢查畫面"
        return result()
    try:
        load_timeout = 4
        if dev.foreground() != PIKMIN:
            if not open_apps:
                items["pikmin"] = "problem", "皮克敏沒開"
                return result(open_label="開啟皮克敏")
            say("正在開啟皮克敏…")
            dev.open_pikmin()
            load_timeout = 90
        state, text, hint = prepare_map(dev, say, load_timeout)
        items["pikmin"] = state, text
        return result(hint)
    except Busy:
        items["pikmin"] = "skipped", "掃描或移動進行中，先不檢查畫面"
        return result()
    except DeviceError:
        items["pikmin"] = "problem", "和 BlueStacks 的連線中斷"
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
