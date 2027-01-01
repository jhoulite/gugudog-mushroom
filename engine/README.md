# engine/ — 偵測與自動化引擎

Mac App 底層呼叫這裡的程式。先看專案根目錄的 `HANDOFF.md`。

## 檔案
- `detect.py` — 主程式（OpenCV 偵測 + 擷取/OCR/停 Surroga 的編排）。**需要 Python venv**。
- `create_avd.sh` — 建立咕咕狗用的虛擬手機（Pixel 2、Android 13、1080×1920），只要做一次；缺的 Android 工具會自動下載。通常由根目錄的 `setup.sh` 呼叫。
- `avd_config.ini` — 虛擬手機的硬體設定與原因。
- `device.sh` — 找到虛擬手機，設定 `ADB`、`DEV`，給其他腳本 source。認名稱 `GuguDog_Pixel2`，不會誤用別台。可用 `PIKMIN_ADB`、`PIKMIN_AVD`、`PIKMIN_ADB_DEV` 覆寫。
- `pinch/` — 兩指縮放的小工具（`Pinch.java` 原始碼、編譯好的 `pinch.jar`）。重編：`javac --release 11 -cp <SDK>/platforms/<版本>/android.jar Pinch.java`，再用 `build-tools/<版本>/d8 --min-api 29 --output pinch.jar Pinch.class`。
- `loc_setup.sh` — **階段 2 定位：一次性設定**（每次虛擬手機重開後跑；掃描會自動跑）：建 gps/network/fused 測試供應器。
- `loc_move.sh` — **階段 2 設定位（現用）**：ADB cmd location 把位置設到 `<lat> <lon>` 並讓 Pikmin 移動。不用飛粒菇。
- `scan_coords.sh` / `scan_filter.py` — 完整巡座標迴圈 / 單張篩選。
- `prune_coords.sh` / `prune_filter.py` — 座標表剪枝迴圈 / 單張判定。擷圖同樣用 adb screencap。
- `pikmin_ready.py [--open | --fix-map]` / `screen_state.py` — **App 啟動檢查**：確認模擬器、虛擬手機，並把皮克敏地圖調成縮到最小、置中、朝北。
  按鈕樣板在 `ui_templates/`，測試在 `tests/`（`venv/bin/python -m unittest discover -s tests`）。設計見 `../docs/STARTUP_CHECK.md`。
  `scan_filter.py`／`prune_filter.py` 也用它先確認畫面是置中的地圖，不是就回「畫面不對」，由腳本跑 `pikmin_ready.py --fix-map` 後重試。
- `calibrate.py` — **每月活動菇自動校準**：讀 `../reference/event_samples/<月份>/` 的樣本(沒人打、菇置中)，
  學出帽色域(主色相峰值)+尺寸門檻+**輔色鑲邊** → 寫 `mushroom_profile.json`（`--out <檔案>` 可改寫到別處）。App「活動菇樣本」的校準鈕就是跑這支。
  學不到鮮明鑲邊的月份會改學**帽緣模式**（`learn_rim`，寫入 `rim`）：以淡色帽緣＋帽心為錨找菇，12 月奇異蘑菇就是這種。
  **尺寸門檻用「整帽面積」**(`min_full_area`/`giant_full_area`，見下)：巨大門檻＝`√(giant樣本×normal樣本)`、
  一般下限＝normal樣本整帽面積 × `NORMAL_AREA_FRAC`(=0.7)。
  另學**輔色/鑲邊**(`accent_hsv`+`accent_min_ratio`)：帽上非暖色的鮮明色(11 月活動菇=藍鑲邊)。
  用來擋「純暖色普通菇」——如整顆金黃的普通菇，暖色面積甚至比活動菇還大、尺寸分不出，但它沒有這圈輔色。
  **樣本帽普遍沒有明顯鑲邊的月份就不寫 accent**(偵測便不做鑲邊檢查，未來無鑲邊活動菇不會被誤擋)。
- `mushroom_profile.json` — calibrate 產生、detect 載入的「當月活動菇外觀」設定（帽 HSV + 尺寸門檻 + 可選 accent_hsv）。
  **沒有此檔→detect 用萬聖節橘色預設、且不做鑲邊檢查**（向後相容）。每月換菇重新上傳樣本+校準即可，不用改 detect.py。環境變數 `MUSHROOM_PROFILE` 可指定別份設定檔。
  設定檔有 `rim` 時走 `detect.analyze_rim`，下面的整帽面積、紅冠、輔色檢查都不會用到。
  detect 另有兩道與色/尺寸無關的通用防誤判：① `orange_comps` 的「帽形狀驗證」(填充率/長寬比/最大邊，
  `CAP_FILL_MIN/ASPECT_MAX/MAXDIM`)擋米色路網/河/橋被合併成「巨大帽」；② `is_event_cap` 的「輔色鑲邊檢查」擋純暖色普通菇。
- **尺寸量法＝整帽面積 `full_cap_area` + 紅冠關卡 `red_crown_area`**（2026-11-08）：活動菇帽是分層的(紅心/橘環/白帶/藍緣)，
  「純橘環面積」只是中間一條環，會因視角/鄰帽重疊讓**同一顆巨菇**從 ~2446 跳到 ~9978 → 單顆巨菇既過不了下限又被誤判一般(漏抓)。
  改以橘帽為錨、在**局部窗格內**量 橘∪紅心∪藍緣 的最大連通塊，對視角穩很多。profile 用 `min_full_area`(下限)/`giant_full_area`(巨大)。
  但整帽面積會被**一叢小菇**灌大 → 加**紅冠判據**：`red_crown_area`＝帽中央紅頂最大連通塊(對叢聚免疫，各小帽紅冠不會併起來)，
  **巨大需 `full≥giant_full_area` AND `紅冠≥red_crown_min`**(擋「一叢小菇假巨大」)。舊 profile 缺這些鍵→`_pass_min`/`_size_label`
  自動退回純橘環 `min_cap_area`/`giant_area`、且不檢查紅冠(行為不變)。
  ⚠️ **菇數量由紅點決定，面積/紅冠只決定尺寸與是否達下限** → 改量法不會改變回報幾顆菇。
- 人數泡泡偵測（`people_bubble`/`_bubble_scan`）：泡泡是半透明深青綠膠囊，**飽和度和草地幾乎相同**→不能靠飽和度分。
  改用「色相更純綠(`BUBBLE_H_LO`=70)＋比草地暗(`BUBBLE_V_MAX`=155)＋膠囊內含白色人形+數字」三條件，各截圖來源通用。
- `event_mushroom.py` — **活動菇圖鑑**：不加參數列出，加名稱或月份就切換（例：`event_mushroom.py 奇異蘑菇`），切換前會備份。
  名稱在 `event_mushrooms.json`，各月設定在 `event_profiles/<月>.json`（目前有 10、11、12 月）。
- `land_filter.py` — 框選時排除海上的點。純標準庫；資料在 `../reference/geo/ne_10m_land.geojson`。
- （已停用，只適用 BlueStacks）`set_gps.sh` — 舊「GPS飛粒菇」設定位法（已被 loc_move 取代，保留備援）。見 `../PHASE2.md`。
- `winid.swift` / `winid` — 取 BlueStacks 視窗的 CGWindowID（輸出一個數字）。只有 `detect.py --grab-coord` 和 `set_gps.sh` 會用。
- `winbounds.swift` / `winbounds` — 取 BlueStacks 視窗的 `X Y W H`（點，左上原點；給 set_gps.sh 算點擊座標）。
- `ocr.swift` / `ocr` — macOS Vision 文字辨識；輸出每行 `px(x,y) w<寬>\t<文字>`。
- `winid` / `winbounds` / `ocr` 是編譯出來的執行檔，**不放進 git**；剛下載專案時要先編譯 `ocr`（見下），另外兩個只有舊工具用得到。

## 建立 Python venv（detect.py 需要）
```bash
cd engine
python3 -m venv venv
./venv/bin/python -m pip install --upgrade pip
./venv/bin/python -m pip install -r requirements.txt
# 驗證
./venv/bin/python -c "import cv2, numpy; print(cv2.__version__)"
```
> 注意：venv 的 `pip` 腳本 shebang 會綁死建立時的絕對路徑，資料夾搬動後 `pip` 會壞；
> 一律用 `./venv/bin/python -m pip ...` 就不受影響。`./venv/bin/python` 本體搬動後仍可用。
> 產生座標表的程式另外需要 shapely、osmium，裝在 `../reference/grids/scripts/.geovenv`，和這裡分開。

## 編譯 Swift 小工具（剛下載專案時，或改了 .swift）
```bash
cd engine
swiftc winid.swift     -o winid
swiftc winbounds.swift -o winbounds
swiftc ocr.swift       -o ocr
```
需要 Xcode Command Line Tools（有 `swiftc`、Vision/AppKit framework）。

## 階段 2：設定位與完整巡座標迴圈
```bash
# 前置：打開虛擬手機和皮克敏，並把地圖調好
engine/venv/bin/python engine/pikmin_ready.py --open

# 建立定位測試供應器（單獨用 loc_move 前才要跑；scan/prune 會自動跑）
engine/loc_setup.sh

# 單點設定位（底層積木，用 ADB cmd location，不用飛粒菇）
engine/loc_move.sh <lat> <lon> [載入秒數]      # 例：engine/loc_move.sh 25.058 121.523

# 完整巡座標迴圈
engine/scan_coords.sh <coords.txt> [--giant|--normal|--both] [--slot noone|free2|any] \
                      [--wait N] [--outdir DIR] [--start N] [--limit N]
# 例（先小批測）：engine/scan_coords.sh ../reference/grids/subsets/kaohsiung_test.txt --limit 5

# 剪枝：剔除沒菇和爆滿的點，產出精簡表
engine/prune_coords.sh <coords.txt> [--wait N] [--out FILE] [--start N] [--limit N]
```
- `loc_move.sh`：**純等待版**——ADB `cmd location`（gps/network/**fused** + `--accuracy 1`）設座標 → **留在 Pikmin 內等它自己輪詢更新**（預設 11s、下限 10s；**期間每 2 秒重送一次座標**，因為 loc_setup 剛重建供應器時遊戲會漏接第一次）→ 完成。~14s/點。**不需要 GPS飛粒菇。** **不回桌面、不背景→前景、不 open -a BlueStacks → 完全不搶 macOS 焦點。** 收斂需 ≥9s（6s 會延遲一拍漏點，2026-10-13 實測，詳見 PHASE2.md）。
- `scan_coords.sh`：開頭先自動跑 loc_setup；每點 loc_move → 截圖 → `scan_filter.py` 篩選 → 符合存 `<lat>_<lon>.png`、完全沒菇就刪點；畫面不對就先調回地圖重試，仍不行則保留座標並提醒。
  - **前置**：虛擬手機 + Pikmin 開著、venv(cv2)。地圖要**縮到最小並置中**：App 啟動檢查會調好；從終端機跑時先執行上面的 `pikmin_ready.py`。擷圖改用 adb screencap，**不再需要 macOS 螢幕錄製權限**。detect.py 會先把畫面縮到 1080 寬正規化，解析度無關（BlueStacks Air 1440×2560 也 OK）。
- 完整流程、關鍵坑（fused/accuracy、純等待收斂需 ≥9s）：見專案根目錄 **`PHASE2.md` 的「## 1.5 快速定位」**。
- `set_gps.sh`（舊「GPS飛粒菇」法）保留作備援，scan_coords 已不使用。

## 執行 detect.py
```bash
./venv/bin/python detect.py <截圖資料夾> --normal --report
./venv/bin/python detect.py <截圖資料夾> --giant  --outdir Biggugupapa --grab-coord --stop-surroga
```
旗標說明見 `HANDOFF.md` 第 4 節。`--grab-coord` / `--stop-surroga` 會真的操作 BlueStacks/Surroga，
且需要「螢幕錄製 / 自動化」權限（見 HANDOFF 第 5 節）。

## 給 Mac App 接的點
- App 用 `Process` 呼叫 `./venv/bin/python detect.py <資料夾> --json`，讀 stdout 解析 JSON。
- **`--json`（已實作）**：只分析、不複製檔案、不操作 BlueStacks/Surroga；輸出每張圖的結構化結果。
  ```bash
  ./venv/bin/python detect.py <資料夾> --json
  ```
  ```json
  {"folder":"...","results":[
    {"file":"/p/a.webp","status":"map","reason":"",
     "mushrooms":[{"size":"normal","attacked":false,"people":0,"free":5,"people_white":0,
                   "cap_area":7725,"x":423,"y":843,"r":16}],"badges":3},
    {"file":"/p/b.png","status":"nomap","reason":"非地圖","mushrooms":[],"badges":0}]}
  ```
  - `status`：`map` / `nomap` / `skip`；`mushrooms` 是所有當月活動菇（尺寸/空位由 App 端過濾）。欄位說明見 `../app/README.md`。
  - 偵測邏輯抽成 `analyze(path)`，`--json` 與文字模式(`classify`)共用同一套，門檻不變。
- 舊的文字模式 / `.command`（`--giant/--normal --grab-coord --stop-surroga`）介面不變。`commands/` 裡的副本不能直接執行，原因見 `HANDOFF.md` 第 4 節。
- `winid` / `ocr` 也可被 App 直接呼叫（Swift 內也能用 Vision，不一定要外部 ocr）。

## Mac App
SwiftUI App 在專案根目錄的 `app/`，見 `app/README.md`。

## 改完要跑的檢查
```bash
cd engine && venv/bin/python -m unittest discover -s tests   # 啟動檢查與畫面判斷（29 項）
python3 eval/run_eval.py                                     # 在專案根目錄跑；改 detect.py / calibrate.py 後，確認準確度沒退步
```
