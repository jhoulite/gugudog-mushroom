"""從一張 Android 截圖判斷皮克敏目前在哪個畫面。純函式，不碰裝置。

判斷方式是比對固定位置的按鈕圖案（ui_templates/），不看地圖顏色：
步行畫面和彈窗的顏色都可能很像地圖，顏色分不開。
"""
from pathlib import Path

import cv2
import numpy as np

W, H = 1440, 2560                 # 所有座標以此為準；其他解析度先縮放
MATCH_MIN = 0.80                  # 按鈕圖案相似度門檻
SEARCH = 40                       # 容許按鈕位置偏移(px)

# 按鈕中心（也是要按的位置）
HOME_COMPASS = (719, 2420)        # 首頁 → 步行畫面
WALK_BUTTON = (650, 2414)
MAP_BUTTON = (790, 2414)          # 步行 → 地圖(鳥瞰)
RECENTER = (1300, 2419)           # 準心：只有沒置中時才出現
NORTH = (1300, 168)               # 指北針大約的位置：按了轉正朝北

_DIR = Path(__file__).resolve().parent / "ui_templates"
_TEMPLATES = {n: cv2.imread(str(_DIR / f"{n}.png"))
              for n in ("map_selected", "walk_selected", "recenter", "home_compass")}
_ORB = cv2.ORB_create(3000)


def _normalize(img):
    return img if img.shape[:2] == (H, W) else cv2.resize(img, (W, H), interpolation=cv2.INTER_AREA)


def _score(img, name, at):
    t = _TEMPLATES[name]
    n = t.shape[0] // 2 + SEARCH
    x, y = at
    win = img[max(0, y - n):min(H, y + n), max(0, x - n):min(W, x + n)]
    return float(cv2.matchTemplate(win, t, cv2.TM_CCOEFF_NORMED).max())


def _compass(img):
    """指北針的 (中心, 偏離正北幾度，順時針為正)。看不到指針回 (NORTH, 0)。

    狀態列高度每台裝置不同，指北針會跟著上下移，所以先找出紅白指針最完整的位置。
    """
    x, y0 = NORTH
    top = max(0, y0 - 70)
    c = img[top:y0 + 150, x - 48:x + 48].astype(int)
    b, g, r = c[:, :, 0], c[:, :, 1], c[:, :, 2]
    reds, whites = (r > 150) & (g < 110) & (b < 110), (r > 185) & (g > 185) & (b > 185)
    yy, xx = np.mgrid[0:c.shape[0], -48:48]

    def needle(cy):
        disc = xx ** 2 + (yy - cy) ** 2 < 46 ** 2
        return disc & reds, disc & whites

    cy = max(range(48, c.shape[0] - 48, 3), key=lambda v: min(m.sum() for m in needle(v)))
    red, white = needle(cy)
    if red.sum() < 100 or white.sum() < 100:
        return NORTH, 0.0
    cy = round((yy[red].mean() + yy[white].mean()) / 2)          # 紅白各半，中點就是軸心
    red, white = needle(cy)
    if red.sum() < 100 or white.sum() < 100:
        return NORTH, 0.0
    dx, dy = xx[red].mean() - xx[white].mean(), yy[red].mean() - yy[white].mean()
    return (x, top + cy), float(np.degrees(np.arctan2(dx, -dy)))


def read_screen(img):
    """{"screen": "home"|"walk"|"map"|"other", "recenter": bool, "tilt": 度, "north": 指北針位置}"""
    img = _normalize(img)
    scores = {"map": _score(img, "map_selected", MAP_BUTTON),
              "walk": _score(img, "walk_selected", WALK_BUTTON),
              "home": _score(img, "home_compass", HOME_COMPASS)}
    screen = max(scores, key=scores.get)
    if scores[screen] < MATCH_MIN:
        screen = "other"
    on_map = screen == "map"
    north, tilt = _compass(img) if on_map else (NORTH, 0.0)
    return {"screen": screen,
            "recenter": on_map and _score(img, "recenter", RECENTER) >= MATCH_MIN,
            "tilt": tilt, "north": north}


def map_problem(img):
    """掃描／剪枝用：這張截圖為什麼不能拿來找菇。可以用回 None。

    只適用 Android 原始截圖（adb screencap）。按鈕位置只在 9:16 驗證過，其他比例不判斷。
    """
    h, w = img.shape[:2]
    if abs(w / h - W / H) > 0.01:
        return None
    s = read_screen(img)
    if s["screen"] == "map":
        return "地圖沒置中" if s["recenter"] else None      # 沒置中時地圖不會跟著座標走
    return {"walk": "在步行畫面", "home": "在首頁"}.get(s["screen"], "被彈窗擋住或認不得")


def same_view(a, b):
    """兩張地圖是不是同一個範圍："same" | "different" | "unknown"（特徵太少，例：整片海面）。

    比對特徵點有沒有留在原位。花瓣、海浪會動，所以看比例，不要求完全相同。
    """
    # 去掉狀態列、指北針與底部按鈕：它們固定不動，會讓不同的地圖看起來相同
    ga, gb = (cv2.cvtColor(cv2.resize(_normalize(i), (W // 2, H // 2), interpolation=cv2.INTER_AREA),
                           cv2.COLOR_BGR2GRAY)[130:1130] for i in (a, b))
    ka, da = _ORB.detectAndCompute(ga, None)
    kb, db = _ORB.detectAndCompute(gb, None)
    if da is None or db is None or min(len(ka), len(kb)) < 150:
        return "unknown"
    m = cv2.BFMatcher(cv2.NORM_HAMMING, crossCheck=True).match(da, db)
    if len(m) < 100:
        return "different"
    moved = np.array([np.hypot(ka[x.queryIdx].pt[0] - kb[x.trainIdx].pt[0],
                               ka[x.queryIdx].pt[1] - kb[x.trainIdx].pt[1]) for x in m])
    return "same" if (moved < 3).mean() >= 0.6 else "different"
