#!/usr/bin/env python3
# Pikmin Bloom 萬聖節活動菇篩選：挑出「沒人在打、且符合指定尺寸(巨大/一般)」的橘色萬聖節菇截圖
# 用法：detect.py <資料夾> --giant|--normal [--report]
import cv2, numpy as np, os, sys, shutil, glob, subprocess, re, time, tempfile
from collections import Counter

CANON_W     = 1080     # 校準基準寬度：所有面積門檻(MIN_ORANGE/GIANT_AREA/上下限)都是對 1080 寬畫面調的。
                       # 不同 BlueStacks 解析度(如 Air 的 1440x2560)先縮到此寬再偵測，面積才對得上。
MAP_GATE    = 0.45     # 綠+藍 terrain 佔比(判斷是不是地圖)
MIN_ORANGE  = 2000     # 紅點下方橘帽面積下限(確認是橘色萬聖節菇)
GIANT_AREA  = 12000    # 橘帽面積 >= 此值判為「巨大」，否則「一般」
BUBBLE_WHITE= 20       # 紅點左側綠泡泡內白字量達此值=有人在打
FREE_SLOTS  = 5        # 每顆活動菇的免費位；空位 = FREE_SLOTS - 人數N
MIN_DIM     = 300
OCR_BIN     = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ocr")  # Vision OCR(讀泡泡數字N)
EXTS=("*.png","*.jpg","*.jpeg","*.webp","*.PNG","*.JPG","*.JPEG","*.WEBP")
CLICLICK=shutil.which("cliclick") or "/opt/homebrew/bin/cliclick"

# ── 活動菇「帽子」外觀：預設=萬聖節橘色；可被 mushroom_profile.json 覆寫 ──────────────
# 每月活動菇換色/換大小時，由 calibrate.py 依使用者上傳的樣本產生 mushroom_profile.json，
# 覆寫下面的帽色域(CAP_*)與面積門檻(MIN_ORANGE/GIANT_AREA)，偵測就跟著換，不用改程式。
# 檔案不存在 → 用下面的橘色預設（向後相容，跟改這功能前一模一樣）。
CAP_H_LO, CAP_H_HI = 5, 22       # 帽 Hue 範圍；可環狀(LO>HI 代表跨色相 0，如紅)
CAP_S_MIN, CAP_V_MIN = 110, 150  # 帽 S / V 下限
# MUSHROOM_PROFILE 環境變數可指定別份設定檔（評估/試算候選設定用）；指到不存在的檔＝用內建預設。
PROFILE_PATH = os.environ.get("MUSHROOM_PROFILE") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "mushroom_profile.json")

# 帽「形狀」門檻：活動菇帽是紮實、接近方塊的色塊；米色路網/河/橋/花莖等暖色雜訊
# 經形態學合併後會是「稀疏(低填充)」或「細長(高長寬比)」或「超大」。用這三項把它們擋在帽候選之外，
# 避免把一大片路網當成巨大帽（否則面積爆表→誤判巨大）。與帽色/尺寸無關，各月通用。
CAP_FILL_MIN   = 0.25    # 色塊面積 / 外接矩形面積 的下限（路網合併後填充率僅 ~0.03–0.15）
CAP_ASPECT_MAX = 4.0     # 外接矩形長寬比上限（細長的路段/河段）
CAP_MAXDIM     = 400     # 單一帽外接矩形最大邊(px@1080)；巨大帽實測 ≤~230，更大必是地形/路網

# 活動菇「輔色/鑲邊」：由 calibrate 從樣本學到的「帽上非暖色的鮮明色」(11 月活動菇=藍色鑲邊)。
# 用途：擋掉「純暖色的普通菇」——例如整顆金黃的普通菇，暖色面積大到超過尺寸門檻、尺寸分不出(普通菇
# 暖色面積甚至比活動菇還大)，但它『沒有這圈輔色』；真活動菇帽一定有(藍鑲邊+紅心的分層帽)。
# ACCENT_MIN_RATIO=0 或 profile 沒有 accent_hsv → 不檢查(向後相容；未來活動菇若無鑲邊，calibrate 會自動不寫)。
ACCENT_H_LO = ACCENT_H_HI = None
ACCENT_S_MIN = 55
ACCENT_V_MIN = 70
ACCENT_MIN_RATIO = 0.0   # 帽外接矩形內「輔色」像素 / 帽面積 的下限

# 活動菇「尺寸」改用【整帽面積】而非【純橘環面積】。純橘環只是分層帽(紅心/橘環/白帶/藍緣)裡的一條環，
# 面積會因視角/與鄰帽重疊，同一顆巨菇從 ~2446 跳到 ~9978 → 單顆巨菇既過不了下限、又被誤判成一般(漏抓)。
# 整帽(橘∪紅心∪藍緣)在局部窗格內量，對視角/碎裂穩很多(實測巨菇 ~2.5萬、一般 ~7500，乾淨分界)。
# 由 calibrate 從樣本學 giant_full_area/min_full_area 寫進 profile；None=舊 profile → 退回純橘環門檻(向後相容)。
GIANT_FULL_AREA = None   # 整帽面積 >= 此 → 巨大(必要條件之一)
MIN_FULL_AREA   = None   # 整帽面積下限(低於此不算菇)
FULL_WIN_HALF   = 135    # 量整帽的局部窗半寬(px@1080)；巨菇帽寬實測 ~230，±135 夠含整顆又不致大量併入鄰帽

# 【紅冠】判據（2026-11-08 #2）：整帽面積會被「一叢小菇」灌大 → 單靠面積會把密集小菇叢誤判巨大(假陽性)。
# 巨菇是『一顆大帽』：中央紅頂(紅冠)很大；一叢小菇是『多顆小帽』：各自紅冠都小、且叢聚不會把紅冠併起來。
# 故巨大需 full_area 達標 **且** 最大單顆紅冠 >= RED_CROWN_MIN(兩者 AND)。None(舊 profile)→ 不檢查紅冠(只看面積)。
RED_CROWN_MIN = None

# 帽緣模式（profile 有 "rim" 才啟用）：給「菇柄、道路和帽子同色」的活動菇用，例如 12 月奇異蘑菇（金黃菇柄、米色路）。
# 改以淡色帽緣 + 帽心顏色為錨，完全不靠暖色帽面積。內容由 calibrate.learn_rim 產生。
RIM = None

def _load_profile():
    """讀 mushroom_profile.json 覆寫帽色域與面積門檻（有才覆寫；壞了就沉默用預設）。"""
    global CAP_H_LO, CAP_H_HI, CAP_S_MIN, CAP_V_MIN, MIN_ORANGE, GIANT_AREA
    global ACCENT_H_LO, ACCENT_H_HI, ACCENT_S_MIN, ACCENT_V_MIN, ACCENT_MIN_RATIO
    global GIANT_FULL_AREA, MIN_FULL_AREA, RED_CROWN_MIN, RIM
    try:
        import json
        with open(PROFILE_PATH) as f: p = json.load(f)
        c = p["cap_hsv"]
        CAP_H_LO, CAP_H_HI = int(c["h"][0]), int(c["h"][1])
        CAP_S_MIN = int(c.get("s_min", CAP_S_MIN))
        CAP_V_MIN = int(c.get("v_min", CAP_V_MIN))
        if "min_cap_area" in p: MIN_ORANGE = int(p["min_cap_area"])
        if "giant_area" in p:   GIANT_AREA = int(p["giant_area"])
        a = p.get("accent_hsv")
        if a:
            ACCENT_H_LO, ACCENT_H_HI = int(a["h"][0]), int(a["h"][1])
            ACCENT_S_MIN = int(a.get("s_min", ACCENT_S_MIN))
            ACCENT_V_MIN = int(a.get("v_min", ACCENT_V_MIN))
            ACCENT_MIN_RATIO = float(p.get("accent_min_ratio", 0.10))
        if "giant_full_area" in p: GIANT_FULL_AREA = int(p["giant_full_area"])
        if "min_full_area" in p:   MIN_FULL_AREA   = int(p["min_full_area"])
        if "red_crown_min" in p:   RED_CROWN_MIN   = int(p["red_crown_min"])
        RIM = p.get("rim")
    except Exception:
        pass

_load_profile()

def map_frac(img):
    hsv=cv2.cvtColor(img,cv2.COLOR_BGR2HSV); H,S,V=hsv[:,:,0],hsv[:,:,1],hsv[:,:,2]
    green=((H>=35)&(H<=95)&(S>=25)&(S<190)&(V>=50)&(V<205))
    blue =((H>=96)&(H<=125)&(S>=35)&(V>=90))
    return float(green.mean()+blue.mean())

def red_dots(img):
    H,W=img.shape[:2]; hsv=cv2.cvtColor(img,cv2.COLOR_BGR2HSV)
    m=cv2.inRange(hsv,(0,150,140),(8,255,255))|cv2.inRange(hsv,(172,150,140),(180,255,255))
    m=cv2.morphologyEx(m,cv2.MORPH_CLOSE,np.ones((3,3),np.uint8))
    cs,_=cv2.findContours(m,cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_SIMPLE); out=[]
    for c in cs:
        a=cv2.contourArea(c)
        if a<120: continue
        (x,y),r=cv2.minEnclosingCircle(c)
        if r<9 or r>45: continue
        fill=a/(np.pi*r*r); per=cv2.arcLength(c,True); circ=4*np.pi*a/(per*per+1e-9)
        if (x-r<=1 or y-r<=1 or x+r>=W-1 or y+r>=H-1): continue
        if fill>0.78 and circ>0.68: out.append((int(x),int(y),int(r)))
    return out

def badge_count(img):
    # 數「任何紅色徽章」：實心(可打) 或 半圓計時(有人打)。有徽章=該點有菇。
    # 比 red_dots 寬鬆(不要求實心/高圓度)，給「這點完全沒菇就刪掉」用。寧可多算(保留)也別漏(誤刪)。
    H,W=img.shape[:2]; hsv=cv2.cvtColor(img,cv2.COLOR_BGR2HSV)
    m=cv2.inRange(hsv,(0,150,140),(8,255,255))|cv2.inRange(hsv,(172,150,140),(180,255,255))
    m=cv2.morphologyEx(m,cv2.MORPH_CLOSE,np.ones((5,5),np.uint8))
    cs,_=cv2.findContours(m,cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_SIMPLE); n=0
    for c in cs:
        if cv2.contourArea(c)<60: continue
        (x,y),r=cv2.minEnclosingCircle(c)
        if r<7 or r>34: continue
        if (x-r<=1 or y-r<=1 or x+r>=W-1 or y+r>=H-1): continue   # 被畫面邊緣裁切的不算
        n+=1
    return n

def _hue_mask(hsv,hlo,hhi,smin,vmin):
    # 可環狀的色相門檻二值遮罩：hlo>hhi 代表跨色相 0（如紅），拆兩段 OR。
    if hlo<=hhi:
        return cv2.inRange(hsv,(hlo,smin,vmin),(hhi,255,255))
    return (cv2.inRange(hsv,(0,smin,vmin),(hhi,255,255))
            | cv2.inRange(hsv,(hlo,smin,vmin),(180,255,255)))

def orange_comps(img,hsv=None):
    # 「橘帽」=活動菇帽；色域取自 CAP_*（預設萬聖節橘，或 mushroom_profile.json 覆寫的當月色）。
    if hsv is None: hsv=cv2.cvtColor(img,cv2.COLOR_BGR2HSV)   # 呼叫端已算好就傳進來，省一次轉換
    o=_hue_mask(hsv,CAP_H_LO,CAP_H_HI,CAP_S_MIN,CAP_V_MIN)
    o=cv2.morphologyEx(o,cv2.MORPH_OPEN,np.ones((5,5),np.uint8))
    o=cv2.morphologyEx(o,cv2.MORPH_CLOSE,np.ones((11,11),np.uint8))
    n,lab,st,cen=cv2.connectedComponentsWithStats(o,8); out=[]
    for i in range(1,n):
        A=st[i,cv2.CC_STAT_AREA]
        if A<600: continue
        bw=int(st[i,cv2.CC_STAT_WIDTH]); bh=int(st[i,cv2.CC_STAT_HEIGHT])
        if bw<=0 or bh<=0: continue
        md=max(bw,bh); asp=md/max(1,min(bw,bh))
        # 形狀驗證：擋掉路網/河/橋等非帽暖色塊（稀疏/細長/超大）→ 才不會把一片路網當成巨大帽
        if A/(bw*bh)<CAP_FILL_MIN or asp>CAP_ASPECT_MAX or md>CAP_MAXDIM: continue
        out.append((int(st[i,cv2.CC_STAT_LEFT]),int(st[i,cv2.CC_STAT_TOP]),bw,bh,A))
    return out

def cap_area(dot,comps):
    x,y,r=dot; best=0
    for (bx,by,bw,bh,A) in comps:
        if bx-12<=x<=bx+bw+12 and (y-2*r)<=by<=(y+6*r): best=max(best,A)
    return best

def accent_ratio(hsv,comp):
    """帽外接矩形內『輔色(鑲邊)』像素 / 帽面積。profile 沒設 accent → 回 1.0（不擋）。"""
    if ACCENT_H_LO is None: return 1.0
    bx,by,bw,bh,A=comp; H,W=hsv.shape[:2]; m=10
    x0,y0=max(0,bx-m),max(0,by-m); x1,y1=min(W,bx+bw+m),min(H,by+bh+m)
    mask=_hue_mask(hsv[y0:y1,x0:x1],ACCENT_H_LO,ACCENT_H_HI,ACCENT_S_MIN,ACCENT_V_MIN)
    return int((mask>0).sum())/max(1,A)

def is_event_cap(hsv,comp):
    """這塊暖色帽是否為當月活動菇帽：需帶足夠的輔色鑲邊（擋純暖色普通菇）。無 accent 設定→一律 True。"""
    return accent_ratio(hsv,comp) >= ACCENT_MIN_RATIO

def full_cap_area(hsv,comp):
    """以橘帽 comp 為錨，在局部窗格內量【整顆帽】(橘∪紅心∪藍緣)的最大連通塊面積(px@1080)。
    純橘環只是分層帽的一條環，面積隨視角/與鄰帽重疊劇烈變動(同顆巨菇 2446↔9978)；整帽穩很多。
    無藍緣設定時只用 橘∪紅心。局部窗格(而非全圖)避免整片菇叢併成一大塊。找不到塊→回純橘環面積(不致為0)。"""
    bx,by,bw,bh,A=comp; H,W=hsv.shape[:2]
    cx=bx+bw//2
    x0,x1=max(0,cx-FULL_WIN_HALF),min(W,cx+FULL_WIN_HALF)
    y0,y1=max(0,by-55),min(H,by+170)
    sub=hsv[y0:y1,x0:x1]
    if sub.size==0: return A
    o=_hue_mask(sub,CAP_H_LO,CAP_H_HI,CAP_S_MIN,CAP_V_MIN)
    red=cv2.inRange(sub,(0,120,120),(10,255,255))|cv2.inRange(sub,(170,120,120),(180,255,255))
    m=(o>0)|(red>0)
    if ACCENT_H_LO is not None:
        m=m|(_hue_mask(sub,ACCENT_H_LO,ACCENT_H_HI,ACCENT_S_MIN,ACCENT_V_MIN)>0)
    m=m.astype(np.uint8)*255
    m=cv2.morphologyEx(m,cv2.MORPH_CLOSE,np.ones((9,9),np.uint8))
    m=cv2.morphologyEx(m,cv2.MORPH_OPEN,np.ones((3,3),np.uint8))
    n,lab,st,_=cv2.connectedComponentsWithStats(m,8)
    ccx=cx-x0; best=0
    for i in range(1,n):
        a=st[i,cv2.CC_STAT_AREA]
        if a<400: continue
        lx=st[i,cv2.CC_STAT_LEFT]; lw=st[i,cv2.CC_STAT_WIDTH]
        if lx-20<=ccx<=lx+lw+20: best=max(best,int(a))   # 必須橫跨帽中心(排掉窗內的別顆菇)
    return best if best>0 else int(A)

def red_crown_area(hsv,comp):
    """帽的『紅冠』(帽中央紅/粉頂)最大連通塊面積。徽章在帽上方、不在此框內，不計入。
    用途：區分『單顆大帽(紅冠大)』與『一叢小帽(紅冠都小)』——叢聚會灌大 full_cap_area 但不會把各帽紅冠併起來。"""
    bx,by,bw,bh,A=comp; H,W=hsv.shape[:2]; m=8
    x0,y0=max(0,bx-m),max(0,by-m); x1,y1=min(W,bx+bw+m),min(H,by+bh+m)
    sub=hsv[y0:y1,x0:x1]
    if sub.size==0: return 0
    r=cv2.inRange(sub,(0,90,110),(12,255,255))|cv2.inRange(sub,(168,90,110),(180,255,255))
    r=cv2.morphologyEx(r,cv2.MORPH_CLOSE,np.ones((5,5),np.uint8))
    n,lab,st,_=cv2.connectedComponentsWithStats(r,8)
    return max([int(st[i,cv2.CC_STAT_AREA]) for i in range(1,n)],default=0)

def _pass_min(orange_A, full_A):
    """偵測下限：有設整帽門檻(新 profile)就用整帽面積，否則退回純橘環 MIN_ORANGE(向後相容)。"""
    return full_A>=MIN_FULL_AREA if MIN_FULL_AREA is not None else orange_A>=MIN_ORANGE

def _size_label(orange_A, full_A, crown_A):
    """尺寸判定：有整帽門檻就用整帽面積分巨/一般，且(有設紅冠門檻時)需最大紅冠也達標才算巨大
    (擋『一叢小菇灌大面積』的假巨大)；否則退回純橘環 GIANT_AREA(向後相容)。"""
    if GIANT_FULL_AREA is not None:
        giant = full_A>=GIANT_FULL_AREA
        if RED_CROWN_MIN is not None:
            giant = giant and crown_A>=RED_CROWN_MIN
        return "giant" if giant else "normal"
    return "giant" if orange_A>=GIANT_AREA else "normal"

def people_white(img,x,y,r):
    # 紅點「左右兩側」找綠色人數泡泡(內含白色人形+數字)。實測泡泡在紅點右邊，
    # 舊版只看左邊，導致計時圈滿格(像實心紅點)+右側有人時被誤判成「沒人打」。
    H,W=img.shape[:2]; best=0
    for xa,xb in ((x-5.5*r,x-0.2*r),(x+0.2*r,x+5.8*r)):
        x0,x1=max(0,int(xa)),min(W,int(xb)); y0,y1=max(0,int(y-2.0*r)),min(H,int(y+1.7*r))
        if x1<=x0 or y1<=y0: continue
        hsv=cv2.cvtColor(img[y0:y1,x0:x1],cv2.COLOR_BGR2HSV)
        g=cv2.inRange(hsv,(68,110,70),(96,255,200)); g=cv2.morphologyEx(g,cv2.MORPH_OPEN,np.ones((3,3),np.uint8))
        g=cv2.morphologyEx(g,cv2.MORPH_CLOSE,np.ones((5,5),np.uint8))
        white=cv2.inRange(hsv,(0,0,195),(180,45,255))
        n,lab,st,_=cv2.connectedComponentsWithStats(g,8)
        for i in range(1,n):
            if st[i,cv2.CC_STAT_AREA]<500: continue
            best=max(best,int(((lab==i)&(white>0)).sum()))
    return best

def cap_for_dot(dot,comps):
    # 回傳紅點下方最合適的橘帽 comp 之 index（面積最大者），無則 -1。cap_area 的「回傳哪個塊」版本。
    x,y,r=dot; best=-1; bestA=0
    for i,(bx,by,bw,bh,A) in enumerate(comps):
        if bx-12<=x<=bx+bw+12 and (y-2*r)<=by<=(y+6*r):
            if A>bestA: bestA=A; best=i
    return best

# 人數泡泡＝半透明「深青綠」膠囊(內含白色人形+數字)。它和地圖草地的差別在色相更純綠、且更暗——
# ⚠️ 實測(多顆、多來源一致)：泡泡 H≈66–82 S≈140 V≈110–158；草地 H≈55–63 S≈140 V≈160–180。
#   兩者「飽和度幾乎相同」→ 舊版「泡泡要比背景更飽和」的自適應門檻在這裡整張失效、人數全漏抓(bug)。
#   改用「色相偏綠(H下限) + 比草地暗(V上限) + 膠囊內含白色人形/數字」三條件抓泡泡，各來源通用。
BUBBLE_H_LO, BUBBLE_H_HI = 70, 92     # 泡泡青綠色相(比草地更純綠；草地多在 55–63、陰影草地~62)
BUBBLE_S_MIN            = 85           # 夠飽和(排掉灰/白)
BUBBLE_V_MIN, BUBBLE_V_MAX = 80, 155  # 比草地暗：草地 V≳160，用 V 上限把草地/陰影排除，泡泡才凸出來
BUBBLE_WHITE_MIN       = 40           # 膠囊內白色(人形+數字)最少像素；人形圖示本身就 ~100+，可擋小塊同色雜訊

def _bubble_scan(hsv,x0,y0):
    Hh,Ss,Vv=hsv[:,:,0],hsv[:,:,1],hsv[:,:,2]
    pill=(((Hh>=BUBBLE_H_LO)&(Hh<=BUBBLE_H_HI)&(Ss>=BUBBLE_S_MIN)
           &(Vv>=BUBBLE_V_MIN)&(Vv<=BUBBLE_V_MAX)).astype(np.uint8))*255
    pill=cv2.morphologyEx(pill,cv2.MORPH_CLOSE,np.ones((15,15),np.uint8))  # 把膠囊內白色人形/數字包成實心
    pill=cv2.morphologyEx(pill,cv2.MORPH_OPEN,np.ones((5,5),np.uint8))
    white=cv2.inRange(hsv,(0,0,175),(180,80,255))                          # 膠囊內不透明白色(人形+數字)
    n,lab,st,_=cv2.connectedComponentsWithStats(pill,8); best=None; ba=0
    for i in range(1,n):
        A=st[i,cv2.CC_STAT_AREA]
        x,y,w,h=st[i,cv2.CC_STAT_LEFT],st[i,cv2.CC_STAT_TOP],st[i,cv2.CC_STAT_WIDTH],st[i,cv2.CC_STAT_HEIGHT]
        if A<400 or A>20000: continue
        if not (1.1<=w/max(1,h)<=4.2): continue                       # 膠囊: 橫長
        if int(((lab==i)&(white>0)).sum())<BUBBLE_WHITE_MIN: continue  # 內含白色人形+數字→ 把同色草地/陰影擋掉
        if A>ba: ba=A; best=(x0+x,y0+y,w,h)
    return best

def people_bubble(img,cap):
    # 以橘帽(cap=(bx,by,bw,bh,A))為錨，在其「上方/左上」找人數泡泡(深青綠膠囊內含白色人形+數字)。
    # 回 bbox(x,y,w,h) 或 None。以橘帽為錨(而非全圖掃)能避開地圖綠塊/底部UI綠鈕的假陽性，
    # 也天然排除「有人打的藍菇」(藍菇無橘帽)。不依賴 red_dots，
    # 所以「有人打→徽章變半圓計時圈、red_dots 抓不到」的菇也讀得到人數。搜尋框放寬到左上(泡泡常偏左上)。
    bx,by,bw,bh=cap[0],cap[1],cap[2],cap[3]; H,W=img.shape[:2]
    y0=max(0,int(by-1.45*bh)); y1=min(H,int(by+0.2*bh))
    x0=max(0,int(bx-0.55*bw)); x1=min(W,int(bx+1.35*bw))
    if y1<=y0 or x1<=x0: return None
    hsv=cv2.cvtColor(img[y0:y1,x0:x1],cv2.COLOR_BGR2HSV)
    return _bubble_scan(hsv,x0,y0)

def _ocr_nums(bgr):
    # 對一小塊彩色圖做 Vision OCR，回傳其中辨識到的數字字串清單(只取每行 \t 後的文字欄)。
    tmp=tempfile.mktemp(suffix=".png"); cv2.imwrite(tmp,bgr)
    try:
        out=subprocess.run([OCR_BIN,tmp],capture_output=True,text=True,timeout=30).stdout
    except Exception:
        out=""
    finally:
        try: os.unlink(tmp)
        except Exception: pass
    nums=[]
    for line in out.splitlines():
        txt=line.split("\t",1)[1] if "\t" in line else ""
        nums+=re.findall(r"\d+",txt)
    return nums

def _white_blobs(sub):
    # 回傳小圖內的白色連通塊 [(x,y,w,h,area)]（泡泡裡的人形與數字都是白色）。
    hsv=cv2.cvtColor(sub,cv2.COLOR_BGR2HSV)
    w=cv2.inRange(hsv,(0,0,150),(180,90,255))   # S<=90：涵蓋 screencapture 被壓得較灰的白字
    w=cv2.morphologyEx(w,cv2.MORPH_CLOSE,np.ones((3,3),np.uint8))
    n,lab,st,_=cv2.connectedComponentsWithStats(w,8)
    return [(st[i,cv2.CC_STAT_LEFT],st[i,cv2.CC_STAT_TOP],st[i,cv2.CC_STAT_WIDTH],st[i,cv2.CC_STAT_HEIGHT],st[i,cv2.CC_STAT_AREA])
            for i in range(1,n) if st[i,cv2.CC_STAT_AREA]>=8]

def read_bubble_number(img,bub):
    # 讀人數泡泡(bub=(x,y,w,h))裡的數字 N。回 int，或 None(讀不出/信心不足)。
    # 做法：把泡泡內「人形圖示」塗成背景綠(只留數字)，整塊多尺度彩色放大做 Vision OCR 投票取眾數。
    #   - 保留泡泡框+數字的上下文(方向)，比只裁數字更不會把 6/9 讀反(實測只裁數字會 6→9)。
    #   - 人形若不塗掉會被 OCR 當成「2」(5→25)。數字原始僅~20px，要放大 Vision 才讀得到。
    #   - 最高票需 >=2(多尺度一致)才採信，否則回 None：寧可讀不出(保守排除)也不輸出低信心的錯數字。
    # ⚠️ 篩選要「準」的只有 N=1~3(free>=2 才符合)；N>=4 讀成別的數字或 None 一律仍被排除，不影響篩選結果。
    bx,by,bw,bh=bub; H,W=img.shape[:2]
    px0,px1=max(0,bx+2),min(W,bx+bw-2); py0,py1=max(0,by+2),min(H,by+bh-2)
    if px1<=px0 or py1<=py0: return None
    sub=img[py0:py1,px0:px1].copy()
    blobs=_white_blobs(sub)
    if not blobs: return None
    human=max(blobs,key=lambda z:z[4]); hx,hy,hw,hh,_=human
    bg=[int(v) for v in np.median(sub.reshape(-1,3),axis=0)]    # 泡泡背景綠
    if hx < sub.shape[1]*0.5:                                   # 人形在左半 → 塗成背景、只留數字
        sub[max(0,hy-1):hy+hh+2, max(0,hx-1):hx+hw+2]=bg
    votes=[]
    for s in (6,8,10,12,14):
        big=cv2.resize(sub,None,fx=s,fy=s,interpolation=cv2.INTER_CUBIC)
        big=cv2.copyMakeBorder(big,40,40,40,40,cv2.BORDER_CONSTANT,value=bg)
        votes+=_ocr_nums(big)
    if not votes: return None
    val,cnt=Counter(votes).most_common(1)[0]
    if cnt<2: return None                                       # 信心不足(多尺度不一致) → 保守回 None
    return int(val)

def _mushroom(size,attacked,people,free,pw,A,x,y,r):
    return {"size":size,
            "attacked":bool(attacked),"people":people,"free":free,
            "people_white":int(pw),"cap_area":int(A),"x":int(x),"y":int(y),"r":int(r)}

def _band_mask(hsv,b):
    m=_hue_mask(hsv,b["h"][0],b["h"][1],b["s"][0],b["v_min"])
    return (m>0)&(hsv[:,:,1]<=b["s"][1])

def rim_masks(img,hsv,spec):
    """回 (帽緣, 帽心) 遮罩。near_core 有值時，帽緣只留帽心附近的像素（排除旁邊同色的花），
    帽心則去掉同樣是紅色的圓點徽章。"""
    rim,core=_band_mask(hsv,spec["rim"]),_band_mask(hsv,spec["core"])
    if spec.get("near_core"):
        badge=cv2.inRange(img,(83,83,245),(103,103,255))          # 徽章是單一顏色 (93,93,255)
        badge=cv2.morphologyEx(badge,cv2.MORPH_OPEN,np.ones((5,5),np.uint8))
        core=core&(cv2.dilate(badge,np.ones((7,7),np.uint8))==0)
        solid=cv2.morphologyEx(core.astype(np.uint8),cv2.MORPH_OPEN,np.ones((3,3),np.uint8))
        rim=rim&(cv2.dilate(solid,np.ones((2*spec["near_core"]+1,)*2,np.uint8))>0)
    return rim,core

def rim_measure(rim,core,x,y,r,half,depth):
    """量紅點下方窗格內的帽緣/帽心。回 (帽緣像素, 帽心像素, 左延伸, 右延伸, 左半帽緣, 右半帽緣)。"""
    H,W=rim.shape; y0,y1=min(H,y+r),min(H,y+r+depth); x0,x1=max(0,x-half),min(W,x+half+1)
    R=rim[y0:y1,x0:x1]; xs=np.where(R.sum(0)>=2)[0]
    if not len(xs): return (0,0,0,0,0,0)
    c=x-x0
    return (int(R.sum()),int(core[y0:y1,x0:x1].sum()),max(0,int(c-xs[0])),max(0,int(xs[-1]-c)),
            int(R[:,:c].sum()),int(R[:,c:].sum()))

def rim_clusters(rim):
    """把相近的帽緣像素連成群，回 [(x,y,w,h,帽緣像素)]。最上面那群就是主帽。"""
    pad=12; k=cv2.dilate(rim.astype(np.uint8)*255,np.ones((2*pad+1,2*pad+1),np.uint8))
    n,lab,st,_=cv2.connectedComponentsWithStats(k,8); H,W=rim.shape; out=[]
    for i in range(1,n):
        x,y,w,h=(int(v) for v in st[i][:4])
        x0,y0=(x+pad if x>0 else 0),(y+pad if y>0 else 0)
        x1,y1=(x+w-pad if x+w<W else W),(y+h-pad if y+h<H else H)
        out.append((x0,y0,x1-x0,y1-y0,int((rim&(lab==i)).sum())))
    return out

def _bubble_in(img,hsv,x0,y0,x1,y1):
    H,W=hsv.shape[:2]; x0,y0,x1,y1=max(0,x0),max(0,y0),min(W,x1),min(H,y1)
    return _bubble_scan(hsv[y0:y1,x0:x1],x0,y0) if x1>x0 and y1>y0 else None

def _bubble_of_badge(img,hsv,x,y,r):
    """紅點右邊的人數泡泡。位置要緊貼紅點、高度對齊，才不會把地圖文字或玩家圖示的綠圈當成泡泡。"""
    b=_bubble_in(img,hsv,x+r,y-30,x+r+120,y+30)
    return b if b is not None and b[0]-x<=45 and abs(b[1]+b[3]/2-y)<=16 else None

def analyze_rim(img,hsv):
    """帽緣模式的偵測。回和 analyze 相同格式的菇清單。"""
    n,g=RIM["normal"],RIM["giant"]
    rim,core=rim_masks(img,hsv,RIM)
    mid=lambda k:(n[k]*g[k])**0.5
    mush=[]; taken=[]
    # 1) 實心紅點：量正下方的帽緣。左右兩側都要有，才不會把旁邊那顆的帽緣算到普通菇頭上。
    for x,y,r in red_dots(img):
        R,C,L,Rt,_,_=rim_measure(rim,core,x,y,r,g["half"]+10,g["depth"]+10)
        giant=R>=mid("rim") and min(L,Rt)>=mid("half")
        R,C,_,_,hl,hr=rim_measure(rim,core,x,y,r,(g if giant else n)["half"]+8,(g if giant else n)["depth"]+8)
        t=g if giant else n
        if R<0.4*t["rim"] or C<0.4*t["core"] or min(hl,hr)<0.15*t["rim"]: continue
        taken.append((x-t["half"],y,x+t["half"],y+r+t["depth"]))
        bub=_bubble_of_badge(img,hsv,x,y,r); pw=people_white(img,x,y,r)
        N=read_bubble_number(img,bub) if bub is not None else None
        att=bub is not None or pw>=BUBBLE_WHITE
        mush.append(_mushroom("giant" if giant else "normal",att,N if att else 0,
                              (None if N is None else max(0,FREE_SLOTS-N)) if att else FREE_SLOTS,pw,R,x,y,r))
    # 2) 有人打（徽章變計時圈，red_dots 抓不到）：由主帽的帽緣群往上找人數泡泡。
    for x,y,w,h,R in rim_clusters(rim):
        C=int(core[y:y+h,x:x+w].sum())
        if R<0.4*n["top_rim"] or C<0.5*R*g["top_core"]/g["top_rim"]: continue   # 用比例：不受大小與樣本重疊影響
        cx,cy=x+w//2,y+h//2
        if any(a<=cx<=c and b<=cy<=d for a,b,c,d in taken): continue
        bub=_bubble_in(img,hsv,cx-60,y-100,cx+140,y-15)
        if bub is None: continue
        bx,by,bw,bh=(int(v) for v in bub)                       # 搜尋範圍可能切到泡泡下緣，數字會讀不出來 → 取完整的泡泡
        full=_bubble_in(img,hsv,bx-8,by-8,bx+bw+12,by+bh+12)
        N=read_bubble_number(img,bub if full is None else full)
        mush.append(_mushroom("giant" if w>=mid("top_w") else "normal",True,N,
                              None if N is None else max(0,FREE_SLOTS-N),0,R,cx,cy,h//2))
    return mush

def analyze(path):
    # 單張圖的結構化分析（與尺寸篩選無關）：供 --json 用，classify 也沿用同一套偵測，避免兩份邏輯。
    # 回傳 status: skip(讀取失敗/太小) / nomap(非地圖) / map(是地圖，mushrooms 為所有橘色萬聖節菇)
    # 每顆菇附 people(人數N，null=有人打但數字讀不出)、free(空位=5-N，null=不確定)。
    img=cv2.imread(path)
    if img is None: return {"status":"skip","reason":"讀取失敗","mushrooms":[]}
    # 正規化到校準寬度 CANON_W：面積門檻都是對這個寬度調的，不同解析度先等比例縮放才準。
    h0,w0=img.shape[:2]
    if w0!=CANON_W and w0>0:
        interp=cv2.INTER_AREA if w0>CANON_W else cv2.INTER_CUBIC
        img=cv2.resize(img,(CANON_W,round(h0*CANON_W/w0)),interpolation=interp)
    h,w=img.shape[:2]
    if min(h,w)<MIN_DIM: return {"status":"skip","reason":"太小","mushrooms":[]}
    if map_frac(img)<MAP_GATE: return {"status":"nomap","reason":"非地圖","mushrooms":[],"badges":0}
    hsv=cv2.cvtColor(img,cv2.COLOR_BGR2HSV)   # 算一次：orange_comps 與輔色(鑲邊)判斷共用
    if RIM: return {"status":"map","reason":"","mushrooms":analyze_rim(img,hsv),"badges":badge_count(img)}
    comps=orange_comps(img,hsv); mush=[]
    used=[False]*len(comps)
    # 1) 主路徑（沿用既有、已驗證）：實心紅點(可打候選) → 配下方橘帽
    #    下限/尺寸都改用【整帽面積】(見 full_cap_area)：單顆巨菇的橘環 ~2446 會卡死舊門檻，整帽 ~2.5萬才穩。
    for d in red_dots(img):
        x,y,r=d; ci=cap_for_dot(d,comps)
        if ci<0 or not is_event_cap(hsv,comps[ci]): continue        # 非當月活動菇帽(無藍緣輔色)
        c=comps[ci]; A=c[4]; fa=full_cap_area(hsv,c)
        if not _pass_min(A,fa): continue                            # 整帽太小(或舊 profile：橘環太小) → 不算菇
        used[ci]=True; size=_size_label(A,fa,red_crown_area(hsv,c))
        bub=people_bubble(img,c)
        pw=people_white(img,*d)                        # 舊判據：綠泡泡內白字量(保留當保險，不弱化既有「有人打」偵測)
        if bub is not None:
            N=read_bubble_number(img,bub)
            mush.append(_mushroom(size,True,N,(None if N is None else max(0,FREE_SLOTS-N)),pw,A,x,y,r))
        else:
            att=bool(pw>=BUBBLE_WHITE)                 # 橘帽上方沒找到泡泡 → 退回舊判據
            mush.append(_mushroom(size,att,(None if att else 0),(None if att else FREE_SLOTS),pw,A,x,y,r))
    # 2) 補路徑：橘帽上方有人數泡泡、但沒被 red_dots 配到的菇
    #    （有人打→徽章變半圓計時圈，red_dots 抓不到；但橘帽還在、泡泡還在）。雙條件(橘帽+泡泡)嚴格，假陽性低。
    for i,c in enumerate(comps):
        if used[i] or not is_event_cap(hsv,c): continue
        A=c[4]; fa=full_cap_area(hsv,c)
        if not _pass_min(A,fa): continue
        bub=people_bubble(img,c)
        if bub is None: continue                       # 沒泡泡又沒實心紅點 → 不算菇(避免把純橘色物件誤收)
        N=read_bubble_number(img,bub)
        bx,by,bw,bh,_=c; size=_size_label(A,fa,red_crown_area(hsv,c))
        mush.append(_mushroom(size,True,N,(None if N is None else max(0,FREE_SLOTS-N)),0,A,bx+bw//2,by+bh//2,bh//2))
    return {"status":"map","reason":"","mushrooms":mush,"badges":badge_count(img)}

def classify(path,want):   # want = "giant" or "normal"
    a=analyze(path)
    if a["status"]=="skip": return ("skip",a["reason"])
    if a["status"]=="nomap": return ("no","非地圖")
    keep=0; other=0; attacked=0
    for m in a["mushrooms"]:
        if m["attacked"]: attacked+=1; continue        # 有人打
        if m["size"]==want: keep+=1
        else: other+=1
    if keep>=1:
        return ("yes",f"符合{'巨大' if want=='giant' else '一般'}萬聖節菇 {keep}個(另有不符尺寸{other}、有人打{attacked})")
    bits=[]
    if other: bits.append(f"有萬聖節菇但尺寸不符({other})")
    if attacked: bits.append(f"有菇但有人打({attacked})")
    return ("no","；".join(bits) if bits else "無沒人打的萬聖節菇")

def clipboard_name():
    try:
        raw=subprocess.run(["pbpaste"],capture_output=True,timeout=5).stdout
        t=raw.decode("utf-8","replace")
    except Exception:
        return ""
    t=(t.splitlines()[0].strip() if t.strip() else "")
    t=re.sub(r"[/:\x00-\x1f]+","_",t).strip().strip(". ")
    return t[:200]

def _surroga_running():
    return subprocess.run(["pgrep","-x","Surroga"],capture_output=True).returncode==0

def stop_surroga():
    # Surroga 無腳本 API，用結束 App 來停止其執行中的腳本：先優雅結束，不行才強制
    if not _surroga_running(): return "Surroga 未在執行"
    try:
        subprocess.run(["osascript","-e",'tell application "Surroga" to quit'],capture_output=True,timeout=8)
    except Exception:
        pass
    for _ in range(6):
        if not _surroga_running(): return "已結束 Surroga"
        time.sleep(0.5)
    subprocess.run(["killall","Surroga"],capture_output=True)
    return "已強制結束 Surroga"

def _tooldir():
    return os.path.dirname(os.path.abspath(__file__))

def bluestacks_window_id():
    try:
        r=subprocess.run([os.path.join(_tooldir(),"winid")],capture_output=True,text=True,timeout=10)
        if r.returncode==0 and r.stdout.strip(): return int(r.stdout.split()[0])
    except Exception:
        pass
    return None

def grab_coord_from_bluestacks():
    # 擷取 BlueStacks 視窗 → OCR → 抓 lat,lon 座標 → 存剪貼簿 → 回傳
    import tempfile
    wid=bluestacks_window_id()
    if wid is None: return ""
    tmp=tempfile.mktemp(suffix=".png")
    subprocess.run(["screencapture","-x","-o","-l%d"%wid,tmp],capture_output=True)
    if not os.path.exists(tmp): return ""
    try:
        r=subprocess.run([os.path.join(_tooldir(),"ocr"),tmp],capture_output=True,text=True,timeout=30)
    finally:
        try: os.unlink(tmp)
        except Exception: pass
    cands=[]
    for line in r.stdout.splitlines():
        m=re.search(r"px\((\d+),(\d+)\)",line); y=int(m.group(2)) if m else 0
        for c in re.findall(r"\d{1,3}\.\d{3,}\s*,\s*\d{1,3}\.\d{3,}",line):
            cands.append((y, re.sub(r"\s+"," ",c).strip()))
    if not cands: return ""
    cands.sort()
    coord=cands[0][1]
    subprocess.run(["pbcopy"],input=coord.encode("utf-8"))
    return coord

def main():
    argv=sys.argv[1:]
    report=False; want=None; outname="gugupapa"; pos=[]; rename_clip=False; stopsur=False; grab_coord=False; json_out=False
    i=0
    while i<len(argv):
        a=argv[i]
        if a=="--report": report=True
        elif a=="--giant": want="giant"
        elif a=="--normal": want="normal"
        elif a=="--outdir":
            i+=1
            if i<len(argv): outname=argv[i]
        elif a=="--rename-clipboard": rename_clip=True
        elif a=="--stop-surroga": stopsur=True
        elif a=="--grab-coord": grab_coord=True
        elif a=="--json": json_out=True
        elif a.startswith("--"): pass
        else: pos.append(a)
        i+=1
    folder=os.path.expanduser(pos[0]) if pos else os.path.expanduser("~/Pictures/Screenshots")
    if json_out:
        # 給 Mac App 接的結構化輸出：只分析、不複製、不操作 BlueStacks/Surroga。尺寸/空位由 App 端過濾。
        import json as _json
        jfiles=[]
        for e in EXTS: jfiles+=glob.glob(os.path.join(folder,e))
        jfiles=sorted(set(jfiles))
        res=[]
        for f in jfiles:
            a=analyze(f); a["file"]=f; res.append(a)
        print(_json.dumps({"folder":folder,"results":res},ensure_ascii=False))
        return
    if want is None:
        print("請指定尺寸：--giant(巨大) 或 --normal(一般)"); sys.exit(2)
    out=os.path.join(folder,outname)
    files=[]
    for e in EXTS: files+=glob.glob(os.path.join(folder,e))
    files=sorted(set(f for f in files if os.path.dirname(f)!=out))
    label="巨大" if want=="giant" else "一般"
    print(f"掃描：{folder}")
    dest = "只報告" if report else f"符合者複製到 {outname}"
    print(f"目標：沒人打的【{label}】萬聖節活動菇   （{dest}）")
    print("-"*76); matched=[]
    for f in files:
        v,why=classify(f,want); tag={"yes":"✅符合","no":"—   ","skip":"略過 "}[v]
        print(f"  {tag} {os.path.basename(f)[:42]:44s} {why}")
        if v=="yes": matched.append(f)
    print("-"*76)
    hit=len(matched)
    # 取檔名：優先用 BlueStacks 取號(點擊→全選→複製)，否則讀現有剪貼簿
    name=""
    if hit>=1 and not report:
        if grab_coord:
            name=grab_coord_from_bluestacks()
            print(f"       ↻ BlueStacks 座標：{name!r}" if name else "⚠️ OCR 取座標失敗，沿用原檔名")
        elif rename_clip:
            name=clipboard_name()
            if not name: print("⚠️ 剪貼簿沒有有效文字，將沿用原檔名")
        for f in matched:
            os.makedirs(out,exist_ok=True); ext=os.path.splitext(f)[1]
            if name:
                nm=name if name.lower().endswith(ext.lower()) else name+ext
                dest=os.path.join(out,nm)
                if os.path.exists(dest):
                    stem=nm[:-len(ext)] if (ext and nm.lower().endswith(ext.lower())) else nm
                    k=2
                    while os.path.exists(os.path.join(out,f"{stem}_{k}{ext}")): k+=1
                    dest=os.path.join(out,f"{stem}_{k}{ext}")
            else:
                dest=os.path.join(out,os.path.basename(f))
            shutil.copy2(f,dest); print(f"       → 存成 {os.path.basename(dest)}")
    print((f"符合 {hit} 張（未複製）" if report else (f"已複製 {hit} 張到 {out}" if hit else "沒有符合條件的截圖，未複製。")))
    if hit>=1 and not report and stopsur:
        print("🛑 " + stop_surroga())

if __name__=="__main__": main()
