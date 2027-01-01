#!/usr/bin/env python3
# calibrate.py <月份樣本資料夾> [--out <profile路徑>]
#
# 從使用者上傳的「活動菇樣本」自動學出這個月活動菇的外觀，寫成 mushroom_profile.json，
# detect.py 下次就用這份設定偵測 → 每月換菇只要重新上傳截圖、按校準，不用改程式/找 AI。
#
# 作法：樣本是「畫面置中一叢、沒人打(有實心紅點)」的活動菇截圖。
#   1) 縮到 1080 寬（和 detect 同基準）→ 2) 找最靠近畫面中心的實心紅點(紅點色是固定的，不隨活動變)
#   3) 紅點下方那塊非地形/非紅/非白的飽和色塊 = 帽子 → 取主色相峰值 ± 容差當帽色域、該色塊面積當尺寸
#   4) 合併 giant/normal 樣本 → 色域 + MIN_ORANGE(一般帽下限) + GIANT_AREA(巨大門檻)
#   5) 自我驗證：用學到的色域回頭偵測樣本，回報抓到幾塊（App 顯示信心）
# 輸出：stdout 最後一行印 "RESULT <json摘要>"（給 App 解析）；人看的訊息走 stderr。成功 exit 0。
import cv2, numpy as np, os, sys, json, glob, time

DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, DIR)
import detect

CANON_W = 1080
HUE_TOL = 11          # 帽色相容差（峰值 ± 此值）
# 一般帽面積下限 = 一般樣本實測帽面積 × 此比例。活動菇是「整叢華麗分層帽」，在圖上幾乎都露全(實測
# 現場/樣本面積比 ~0.98–1.06)；而普通菇(紅/藍傘+白點)只有奶油底座落在暖色域，面積僅樣本的 ~0.4–0.6 倍。
# 取 0.7 可把普通菇擋在門檻外、又留足餘裕容忍活動菇被遮一部分。(舊值 0.4 太鬆，會把普通菇算成活動菇。)
NORMAL_AREA_FRAC = 0.7
SLOT_FREE = ["giant_free", "normal_free"]   # 用「沒人打(實心紅點)」樣本學色/尺寸

def log(*a): print("[calibrate]", *a, file=sys.stderr)

def norm(img):
    h, w = img.shape[:2]
    if w != CANON_W:
        img = cv2.resize(img, (CANON_W, round(h*CANON_W/w)),
                         interpolation=cv2.INTER_AREA if w > CANON_W else cv2.INTER_CUBIC)
    return img

def find_slot_file(month_dir, slot):
    for f in sorted(glob.glob(os.path.join(month_dir, slot + ".*"))):
        if not f.endswith(".json"):
            return f
    return None

def cap_mask(img, dot):
    """紅點下方那塊『非地形/非紅/非白/夠飽和』的最大連通色塊 = 帽子。回傳 (mask, hsv)。"""
    H, W = img.shape[:2]; x, y, r = dot
    y0, y1 = y, min(H, int(y+7*r)); x0, x1 = max(0, int(x-4.5*r)), min(W, int(x+4.5*r))
    roi = img[y0:y1, x0:x1]
    if roi.size == 0: return None, None
    hsv = cv2.cvtColor(roi, cv2.COLOR_BGR2HSV)
    Hh, Ss, Vv = hsv[:, :, 0].astype(int), hsv[:, :, 1].astype(int), hsv[:, :, 2].astype(int)
    terrain = (((Hh >= 35) & (Hh <= 95) & (Ss >= 25) & (Ss < 190) & (Vv >= 50) & (Vv < 205))
               | ((Hh >= 96) & (Hh <= 125) & (Ss >= 35) & (Vv >= 90)))
    red = (((Hh <= 10) | (Hh >= 170)) & (Ss >= 120) & (Vv >= 120))
    white = (Ss < 40) & (Vv >= 180)
    dark = (Vv < 70)
    cand = (~terrain) & (~red) & (~white) & (~dark) & (Ss >= 60) & (Vv >= 110)
    m = cand.astype(np.uint8)*255
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(m, 8)
    if n <= 1: return None, hsv
    best = 1 + int(np.argmax([st[i, cv2.CC_STAT_AREA] for i in range(1, n)]))
    return (lab == best), hsv

def learn_sample(path):
    """回傳 (帽像素HSV, 正規化img, 中央紅點dot) 或 None。帽像素只用來學色相，面積另外量。"""
    raw = cv2.imread(path)
    if raw is None: return None
    img = norm(raw); H, W = img.shape[:2]
    dots = detect.red_dots(img)
    if not dots: return None
    cx, cy = W/2, H/2
    dot = min(dots, key=lambda d: (d[0]-cx)**2 + (d[1]-cy)**2)
    mask, hsv = cap_mask(img, dot)
    if mask is None or int(mask.sum()) < 200: return None
    return hsv[mask], img, dot

def measure_cap_area(img, dot):
    """用『目前 detect 設定的帽色域』量這顆菇的帽面積（和 detect 判尺寸同一把尺）。"""
    comps = detect.orange_comps(img)
    ci = detect.cap_for_dot(dot, comps)
    return int(comps[ci][4]) if ci >= 0 else 0

def accent_from_cap(img, dot, hlo, hhi, smin, vmin):
    """量這顆活動菇帽的『輔色/鑲邊』：帽外接矩形內，非暖色帽、非地形、非紅、非白的飽和像素。
    回 (輔色像素的色相陣列, 輔色像素數/帽面積) 或 None。11 月活動菇=藍鑲邊；純暖色普通菇≈0。"""
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    comps = detect.orange_comps(img, hsv)
    ci = detect.cap_for_dot(dot, comps)
    if ci < 0: return None
    bx, by, bw, bh, A = comps[ci]
    Hh, Ss, Vv = hsv[:, :, 0].astype(int), hsv[:, :, 1].astype(int), hsv[:, :, 2].astype(int)
    warm = (((Hh >= hlo) & (Hh <= hhi)) if hlo <= hhi else ((Hh <= hhi) | (Hh >= hlo))) & (Ss >= smin) & (Vv >= vmin)
    terrain = ((Hh >= 35) & (Hh <= 95) & (Ss >= 25) & (Ss < 190) & (Vv >= 50) & (Vv < 205))
    red = (((Hh <= 10) | (Hh >= 170)) & (Ss >= 120) & (Vv >= 120))
    white = (Ss < 45) & (Vv >= 180)
    acc = (~warm) & (~terrain) & (~red) & (~white) & (Ss >= 55) & (Vv >= 70)
    m = 10; H, W = Hh.shape
    box = np.zeros(Hh.shape, bool)
    box[max(0, by-m):min(H, by+bh+m), max(0, bx-m):min(W, bx+bw+m)] = True
    a = acc & box
    if int(a.sum()) < 30: return (np.array([], dtype=int), 0.0)
    return (Hh[a], a.sum() / max(1, A))

def learn_rim(imgs, dots):
    """學「淡色帽緣 + 帽心」。給暖色帽面積不可靠、又沒有鮮明鑲邊的活動菇用（菇柄/道路和帽子同色）。
    需要 giant_free 與 normal_free 兩張。學不到或兩種尺寸分不開就回 None，維持原本的偵測方式。"""
    if not {"giant_free", "normal_free"} <= set(dots): return None
    hsvs = {k: cv2.cvtColor(imgs[k], cv2.COLOR_BGR2HSV) for k in dots}
    def box(k, half, y0, y1):
        x, y, r = dots[k]
        return hsvs[k][y+r+y0:y+r+y1, max(0, x-half):x+half].reshape(-1, 3).astype(int)
    # 帽緣：淡、亮、不是暖色也不是地形綠/水藍
    px = np.concatenate([box("giant_free", 140, 10, 190), box("normal_free", 80, 10, 110)])
    H, S, V = px.T
    pale = (S >= 25) & (S <= 80) & (V >= 195) & (((H >= 126) & (H <= 172)))
    if pale.sum() < 400: return None
    peak = int(np.bincount(H[pale], minlength=180).argmax())
    rim = {"h": [max(126, peak-16), min(174, peak+16)], "s": [25, 80], "v_min": 195}
    # 帽心：帽子上有、菇柄上沒有的鮮豔顏色（主帽在上、菇柄在下，拿巨大菇比較最清楚）
    hist = lambda b: np.bincount(b[(b[:, 1] >= 110) & (b[:, 2] >= 200)][:, 0], minlength=180)
    cap, stem = hist(box("giant_free", 70, 20, 80)), hist(box("giant_free", 35, 115, 165))
    good = (cap >= 0.01*max(1, cap.sum())) & (cap/max(1, cap.sum()) > 2*stem/max(1, stem.sum()))
    if not good.any(): return None
    c = int(np.argmax(np.where(good, cap, 0))); lo = hi = c
    while lo > 0 and good[lo-1]: lo -= 1
    while hi < 179 and good[hi+1]: hi += 1
    core = {"h": [lo, hi], "s": [110, 255], "v_min": 200}
    return measure_sizes(imgs, hsvs, dots, {"rim": rim, "core": core})

def is_red_cap(imgs, dots):
    """帽子主要是紅色（例如 1 月華麗蘑菇）。紅色和圓點同色，一般的學色步驟會把它排除，所以要另外處理。"""
    k = "giant_free" if "giant_free" in dots else next(iter(dots))
    x, y, r = dots[k]
    b = cv2.cvtColor(imgs[k], cv2.COLOR_BGR2HSV)[y+r+8:y+r+70, max(0, x-55):x+55].reshape(-1, 3)
    H, S, V = b.astype(int).T
    red = ((H <= 9) | (H >= 174)) & (S >= 125) & (V >= 205)
    return red.sum() >= 0.45*max(1, (~((H >= 35) & (H <= 125))).sum())

def learn_red_cap(imgs, dots):
    """紅帽＋亮金色帽緣。普通紅菇、火焰菇也是紅帽，差在它們的紅偏橘，所以色相範圍要窄、從樣本學。"""
    if not {"giant_free", "normal_free"} <= set(dots): return None
    hsvs = {k: cv2.cvtColor(imgs[k], cv2.COLOR_BGR2HSV) for k in dots}
    x, y, r = dots["giant_free"]
    H, S, V = hsvs["giant_free"][y+r+8:y+r+70, max(0, x-55):x+55].reshape(-1, 3).astype(int).T
    trim = (H >= 10) & (H <= 34) & (S >= 110) & (V >= 235)
    red = ((H <= 9) | (H >= 170)) & (S >= 125) & (V >= 205)
    if trim.sum() < 300 or red.sum() < 300: return None
    gold = int(np.bincount(H[trim], minlength=180).argmax())
    cap = int(np.bincount((H[red]+90) % 180, minlength=180).argmax()) - 90      # 紅色橫跨 0，先平移再找峰值
    return measure_sizes(imgs, hsvs, dots, {
        "rim": {"h": [max(10, gold-6), min(34, gold+8)], "s": [110, 205], "v_min": 235},
        "core": {"h": [(cap-4) % 180, (cap+4) % 180], "s": [125, 215], "v_min": 205}, "near_core": 14})

def measure_sizes(imgs, hsvs, dots, out):
    """用學到的帽緣、帽心顏色量巨大和一般的大小。分不開就回 None。"""
    for k, name, half, depth in (("giant_free", "giant", 140, 190), ("normal_free", "normal", 140, 190)):
        rm, cm = detect.rim_masks(imgs[k], hsvs[k], out)
        x, y, r = dots[k]
        _, _, L, R, _, _ = detect.rim_measure(rm, cm, x, y, r, half, depth)
        h = min(L, R)                      # 取較短的一側：另一側可能連到隔壁的菇
        ys = np.where(rm[y+r:y+r+depth, max(0, x-h):x+h+1].sum(1) >= 2)[0]
        if h < 20 or not len(ys): return None
        gaps = np.where(np.diff(ys) > 25)[0]
        d = int(ys[gaps[0]] if len(gaps) else ys[-1])
        n_rim, n_core, *_ = detect.rim_measure(rm, cm, x, y, r, h, d+1)
        tops = [t for t in detect.rim_clusters(rm) if t[0] <= x <= t[0]+t[2] and y < t[1] < y+r+100]
        if not tops: return None
        t = min(tops, key=lambda t: t[1])
        out[name] = {"half": h, "depth": d, "rim": n_rim, "core": n_core, "top_w": t[2], "top_rim": t[4],
                     "top_core": int(cm[t[1]:t[1]+t[3], t[0]:t[0]+t[2]].sum())}
    g, n = out["giant"], out["normal"]
    if g["half"] < 1.3*n["half"] or g["rim"] < 1.5*n["rim"]:
        log(f"⚠️ 帽緣模式：巨大與一般分不開 {g} {n}"); return None
    return out

def circ_band(h, peak, tol):
    return np.abs(((h.astype(int) - peak + 90) % 180) - 90) <= tol

def validate(path, hlo, hhi, smin, vmin, min_area):
    """用學到的色域回頭偵測，回傳 >=min_area 的色塊數。"""
    raw = cv2.imread(path)
    if raw is None: return 0
    img = norm(raw)
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    if hlo <= hhi:
        o = cv2.inRange(hsv, (hlo, smin, vmin), (hhi, 255, 255))
    else:
        o = (cv2.inRange(hsv, (0, smin, vmin), (hhi, 255, 255))
             | cv2.inRange(hsv, (hlo, smin, vmin), (180, 255, 255)))
    o = cv2.morphologyEx(o, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    o = cv2.morphologyEx(o, cv2.MORPH_CLOSE, np.ones((11, 11), np.uint8))
    n, _, st, _ = cv2.connectedComponentsWithStats(o, 8)
    return sum(1 for i in range(1, n) if st[i, cv2.CC_STAT_AREA] >= min_area)

def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    out = DIR + "/mushroom_profile.json"
    if "--out" in sys.argv:
        out = sys.argv[sys.argv.index("--out")+1]
    if not args:
        log("用法: calibrate.py <月份樣本資料夾> [--out profile.json]"); print("RESULT " + json.dumps({"ok": False, "error": "no_dir"})); return 2
    month_dir = args[0]
    month = os.path.basename(os.path.normpath(month_dir))

    pair = [find_slot_file(month_dir, s) for s in SLOT_FREE]
    if all(pair) and open(pair[0], "rb").read() == open(pair[1], "rb").read():
        # 每張只學最靠近中央的那顆，同一張會把同一顆當成兩種大小
        log("❌ 『巨大』和『一般』是同一張截圖")
        print("RESULT " + json.dumps({"ok": False, "error": "same_image"})); return 1

    samples, imgs, dots = {}, {}, {}
    for slot in SLOT_FREE:
        f = find_slot_file(month_dir, slot)
        if not f:
            log(f"（略過 {slot}：沒有檔案）"); continue
        got = learn_sample(f)
        if got is None:
            log(f"⚠️ {slot}: 找不到中央紅點/帽子（確認是『沒人打·有實心紅點』且菇在畫面中央）"); continue
        pix, img, dot = got
        samples[slot] = pix; imgs[slot] = img; dots[slot] = dot
        log(f"{slot}: 帽像素 {len(pix)}")

    if not samples:
        log("❌ 沒有可用樣本（至少要一張有實心紅點、菇置中的截圖）")
        print("RESULT " + json.dumps({"ok": False, "error": "no_usable_sample"})); return 1

    # 色相峰值（合併所有樣本的帽像素）
    allpix = np.concatenate(list(samples.values()), axis=0)
    h = allpix[:, 0]
    peak = int(np.argmax(np.bincount(h.astype(int), minlength=180)))
    hlo, hhi = (peak-HUE_TOL) % 180, (peak+HUE_TOL) % 180
    band = allpix[circ_band(h, peak, HUE_TOL)]
    if len(band) < 150: band = allpix
    s, v = band[:, 1].astype(int), band[:, 2].astype(int)
    smin = int(np.clip(np.percentile(s, 5) - 20, 45, 200))
    vmin = int(np.clip(np.percentile(v, 5) - 30, 85, 240))

    # 用學到的色域量「帽面積」——改寫 detect 的帽色域全域變數，讓面積和 detect 判尺寸同一把尺。
    detect.CAP_H_LO, detect.CAP_H_HI = hlo, hhi
    detect.CAP_S_MIN, detect.CAP_V_MIN = smin, vmin
    areas = {}
    for slot in samples:
        a = measure_cap_area(imgs[slot], dots[slot])
        if a > 0: areas[slot] = a
        log(f"{slot}: 帽面積(detect單位) {a}")

    # 尺寸門檻
    g, nn = areas.get("giant_free"), areas.get("normal_free")
    prof = {"cap_hsv": {"h": [hlo, hhi], "s_min": smin, "v_min": vmin}}
    if g and nn:
        if g <= nn:   # 樣本大小顛倒（上傳顛倒/取景差異）→ 門檻取兩者中間偏大並警告
            log("⚠️ giant 面積不比 normal 大，GIANT_AREA 以保守值估")
            prof["giant_area"] = int(round(max(g, nn) * 1.25))
        else:
            prof["giant_area"] = int(round((g * nn) ** 0.5))
        prof["min_cap_area"] = max(800, int(round(nn * NORMAL_AREA_FRAC)))
    elif nn:
        prof["min_cap_area"] = max(800, int(round(nn * NORMAL_AREA_FRAC)))
    elif g:
        prof["min_cap_area"] = max(800, int(round(g * 0.3)))
    else:
        prof["min_cap_area"] = 700   # 量不到面積時的保守下限，至少別擋住偵測

    # 輔色/鑲邊（擋純暖色普通菇）：量各樣本中央帽的輔色色相+比例。普遍夠明顯才寫進 profile，
    # 否則不寫（偵測就不做鑲邊檢查）——這樣未來若某月活動菇沒有鑲邊，不會因硬性檢查而全漏抓。
    acc_h, acc_r = [], []
    for slot in samples:
        r = accent_from_cap(imgs[slot], dots[slot], hlo, hhi, smin, vmin)
        if r is not None:
            if len(r[0]): acc_h.append(r[0])
            acc_r.append(r[1])
    if acc_h and float(np.median(acc_r)) >= 0.12:
        allh = np.concatenate(acc_h)
        apeak = int(np.bincount(allh.clip(0, 179)).argmax())
        atol = 14
        alo, ahi = (apeak - atol) % 180, (apeak + atol) % 180
        amin = round(float(np.clip(min(x for x in acc_r if x > 0) * 0.4, 0.08, 0.20)), 3)
        prof["accent_hsv"] = {"h": [alo, ahi], "s_min": 55, "v_min": 70}
        prof["accent_min_ratio"] = amin
        log(f"   輔色(鑲邊) Hue峰={apeak} band=[{alo},{ahi}] 門檻ratio={amin}（樣本帽比例 {[round(x,2) for x in acc_r]}）")
    else:
        log(f"   （樣本帽無明顯輔色/鑲邊，比例 {[round(x,2) for x in acc_r]} → 不設 accent，偵測不做鑲邊檢查）")

    # 【整帽面積】門檻——偵測實際用來判尺寸/過下限的尺。和 detect 同一把尺(detect.full_cap_area)，
    # 需先把剛學到的帽色域+藍緣同步到 detect 全域，full_cap_area 才量得準。
    if "accent_hsv" in prof:
        detect.ACCENT_H_LO, detect.ACCENT_H_HI = prof["accent_hsv"]["h"]
        detect.ACCENT_S_MIN = prof["accent_hsv"]["s_min"]; detect.ACCENT_V_MIN = prof["accent_hsv"]["v_min"]
    else:
        detect.ACCENT_H_LO = detect.ACCENT_H_HI = None
    full = {}
    for slot in samples:
        comps = detect.orange_comps(imgs[slot])
        ci = detect.cap_for_dot(dots[slot], comps)
        if ci >= 0:
            hsv = cv2.cvtColor(imgs[slot], cv2.COLOR_BGR2HSV)
            full[slot] = int(detect.full_cap_area(hsv, comps[ci]))
            log(f"{slot}: 整帽面積 {full[slot]}")
    gf, nf = full.get("giant_free"), full.get("normal_free")
    if gf and nf:
        if gf <= nf:
            log("⚠️ giant 整帽面積不比 normal 大，giant_full_area 以保守值估")
            prof["giant_full_area"] = int(round(max(gf, nf) * 1.25))
        else:
            prof["giant_full_area"] = int(round((gf * nf) ** 0.5))
        prof["min_full_area"] = max(1500, int(round(nf * NORMAL_AREA_FRAC)))
    elif nf:
        prof["min_full_area"] = max(1500, int(round(nf * NORMAL_AREA_FRAC)))
    elif gf:
        prof["min_full_area"] = max(1500, int(round(gf * 0.3)))

    # 【紅冠】門檻——擋「一叢小菇灌大整帽面積」的假巨大。量各樣本中央帽的最大紅冠(detect.red_crown_area)。
    crown = {}
    for slot in samples:
        comps = detect.orange_comps(imgs[slot])
        ci = detect.cap_for_dot(dots[slot], comps)
        if ci >= 0:
            hsv = cv2.cvtColor(imgs[slot], cv2.COLOR_BGR2HSV)
            crown[slot] = int(detect.red_crown_area(hsv, comps[ci]))
            log(f"{slot}: 紅冠面積 {crown[slot]}")
    gc, ncc = crown.get("giant_free"), crown.get("normal_free")
    if gc and ncc and gc > ncc:
        prof["red_crown_min"] = int(round((gc * ncc) ** 0.5))   # 巨/一般紅冠的幾何平均當門檻
    elif gc:
        prof["red_crown_min"] = max(200, int(round(gc * 0.7)))  # 只有 giant 樣本→保守取 0.7×

    # 沒有鮮明鑲邊時，改試淡色帽緣；學得到就啟用帽緣模式（detect.analyze_rim），上面的面積門檻不再使用。
    # 紅帽的菇只能用帽緣模式（面積門檻會把普通黃菇、藍菇也算進來），學不到就不要寫出不可靠的設定。
    red_cap = is_red_cap(imgs, dots)
    rim = learn_red_cap(imgs, dots) if red_cap else None if "accent_hsv" in prof else learn_rim(imgs, dots)
    if rim:
        prof["rim"] = rim
        log(f"   帽緣模式啟用：{json.dumps(rim)}")
    elif red_cap:
        log("❌ 紅帽的活動菇需要『巨大』和『一般』各一張，而且大小要分得出來")
        print("RESULT " + json.dumps({"ok": False, "error": "size_unclear"})); return 1

    min_area = prof.get("min_cap_area", 2000)
    val = {}
    for slot in samples:
        f = find_slot_file(month_dir, slot)
        val[slot] = validate(f, hlo, hhi, smin, vmin, min_area)

    prof.update({
        "month": month,
        "hue_peak": peak,
        "learned_from": {k: areas[k] for k in areas},
        "learned_full": {k: full[k] for k in full},
        "learned_crown": {k: crown[k] for k in crown},
        "validation_detected": val,
        "updated": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "note": "由 calibrate.py 從活動菇樣本自動學習；偵測帽色/尺寸用。",
    })
    with open(out, "w") as fp:
        json.dump(prof, fp, ensure_ascii=False, indent=2, sort_keys=True)
    log(f"✅ 已寫入 {out}")
    log(f"   帽色相 H{hlo}~{hhi}(峰{peak}) S≥{smin} V≥{vmin}；MIN_ORANGE={prof.get('min_cap_area')} GIANT_AREA={prof.get('giant_area')}")
    log(f"   整帽門檻 min_full_area={prof.get('min_full_area')} giant_full_area={prof.get('giant_full_area')}（偵測實際用這組判尺寸/下限）")
    log(f"   紅冠門檻 red_crown_min={prof.get('red_crown_min')}（巨大需面積+紅冠都達標，擋一叢小菇假巨大）")
    log(f"   自我驗證偵測到：{val}")
    ok = any(v > 0 for v in val.values())
    print("RESULT " + json.dumps({
        "ok": ok, "month": month, "hue_peak": peak,
        "h": [hlo, hhi], "s_min": smin, "v_min": vmin,
        "min_cap_area": prof.get("min_cap_area"), "giant_area": prof.get("giant_area"),
        "min_full_area": prof.get("min_full_area"), "giant_full_area": prof.get("giant_full_area"),
        "red_crown_min": prof.get("red_crown_min"),
        "validation": val, "profile": out,
    }, ensure_ascii=False))
    return 0 if ok else 1

if __name__ == "__main__":
    sys.exit(main())
