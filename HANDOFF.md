# 交接說明（guguDog findMushroom Mac App）

> 這份文件給**下一個 session** 讀，讓它不用重問、不用重新推導就能接手。
> 最後更新：2027-01-01。★寫程式前請先看本檔第 3、9 節 + `PHASE2.md` 的「## 1.5 快速定位」。

---

## 0. 一句話

做一個 **macOS App**，自動在 **Android 虛擬手機（Pikmin Bloom）** 裡巡掃指定地理範圍，
找出「**可以打的當月活動菇**（沒人打或還有空位）」並記錄座標。
原本分散的工具（Surroga + 多個 `.command` 腳本）已整合成單一有介面的 App。

**使用者就是專案擁有者（個人使用）。對話用繁體中文。**

---

## 1. 目前進度

> 這張表是現況。表格下面是各日期的紀錄，寫的是**當時**的狀況，和表格不同時以表格為準。

| 項目 | 狀態 |
|------|------|
| 篩菇偵測引擎（`detect.py` + OpenCV） | ✅ 可用、已實測 |
| 擷取 BlueStacks 視窗（`winid` + screencapture） | 只剩舊指令用；App 全部改用 `adb screencap` |
| OCR 取座標（Vision `ocr`） | ✅ 可用、已實測 |
| 兩個舊指令（General_EventMH / Big_EventMH） | ⚠️ 已由 App 取代。`commands/` 裡的副本缺 `detect.py` 和 `venv`，**不能直接執行**（見第 4 節） |
| 規格文件（Claude Doc） | ✅ 已完成（見第 7 節連結） |
| detect.py `--json` 輸出（給 App 接） | ✅ 已加、已實測（reference/images） |
| **Mac App（SwiftUI）** | ✅ **日常使用中（見 `app/README.md`）** |
| **人數 N 的 OCR（空位精算）** | ✅ **已實作、已驗證（Vision 讀綠泡泡數字；圖8 讀到 N=4、free=1）** |
| 階段 2「設 GPS」飛粒菇法 | ✅ `engine/set_gps.sh`（已被 loc_move 取代，備援） |
| **階段 2 快速定位（ADB cmd location）** | ✅ **`loc_setup.sh`+`loc_move.sh`，放棄飛粒菇，~14s/點；等待期間每 2 秒重送座標** |
| **階段 2 完整巡座標迴圈** | ✅ **`engine/scan_coords.sh`（用 loc_move），含「無菇自動刪點」** |
| **巡座標迴圈接進 App UI** | ✅ **「巡座標掃描」區塊：選範圍→開始，符合即時進右側清單** |
| **人數 N 的 OCR「≥2空位」篩選** | ✅ **已全程串起（detect→scan_filter free2→App）** |
| **頂端模式切換（框選找菇 / 大範圍搜尋 segmented control）** | ✅ **已做（2026-10-08）** |
| **地圖框選（MapKit 拉矩形）** | ✅ **已做（2026-10-09）：框選→產生座標表→掃描，可排除海上；見 `docs/BOX_SELECT.md`** |
| **選範圍：日本／台灣／德國／澳洲，可多選** | ✅ **已做：3,363 個小地區；見 `docs/COORD_TABLES.md`** |
| **App 內剪枝** | ✅ **已做（2026-10-08）；2026-12-26 修正誤刪問題** |
| **UI 風格系統（C 塗鴉本皮）** | ✅ **已實作並套入 ContentView/MapSelectView/HistoryView（2026-10-11，UX 截圖複驗）** |
| **結果庫 + 歷史掃到菇（不污染截圖資料夾 + 去重）** | ✅ **已做（2026-10-09）：輸出改 App 結果庫、靜態掃描搬 processed/ 去重、歷史持久化。見 `docs/RESULTS_LIBRARY.md`** |
| 「歷史掃到菇」頁面 UI | ✅ **已做（2026-10-10）：`HistoryView.swift`，瀏覽/複選/刪除/存成座標表全具備；見 `docs/RESULTS_LIBRARY.md` 第 6 節** |
| 結果清單「前往」鈕（點座標→ADB 位移） | ✅ **已做（2026-10-10）：每列座標旁「前往」鈕，跑 `loc_move.sh`（失敗自動 `loc_setup` 重試），實機驗證位置真的變了** |
| **結果清單「全部清除」(→垃圾桶，關閉刪) + 座標複製鈕** | ✅ **已做（2026-10-10）** |
| **每月活動菇校準 + 圖鑑** | ✅ **10、11、12、1 月已收錄；使用中：1 月華麗蘑菇（帽緣模式）** |
| **啟動檢查 + 掃描途中的畫面判斷** | ✅ **已做（2026-12-26）；見 `docs/STARTUP_CHECK.md`** |
| **偵測評估集、MCP server** | ✅ **已做（2026-12-26）；見 `eval/README.md`、`mcp_server/README.md`** |
| 遊戲彈窗自動關閉 | ❌ 沒做，只提醒並保留座標 |

**2026-10-06 進度**：做完階段 1 的 SwiftUI App 骨架，放在 `app/`（詳見 `app/README.md`）。
- 功能：選截圖資料夾、尺寸(巨大/一般複選)、空位(沒人打/≥2空位/全部)、開始掃描、自動監控、
  結果清單(縮圖開檔+座標複製+尺寸徽章+空位狀態)、座標表匯入、引擎設定。
- 建置：`cd app && ./build_app.sh && open GuguDogMushroom.app`。
- detect.py 新增 `--json`（偵測邏輯抽成 `analyze()`，文字模式/`.command` 行為不變）。
- venv 已在本機重建（`engine/venv`，numpy + opencv-python-headless，cv2 5.0.0）。
- ⚠️「≥2空位」目前暫等同「沒人打」，因為人數 N 的 OCR 還沒做（UI 已標註）。
- 參考圖實測：`map_normal_event_mushroom` 抓到 2 顆一般菇；`map_giant_event_mushroom` 因被 4 人打
  (徽章變半圓計時而非實心紅點)所以沒抓到——符合既有偵測邏輯，不是 bug。

**2026-10-06 進度（階段 2 設 GPS）**：接管 Surroga 的「設 GPS」這段**已做好並實測通過** → `engine/set_gps.sh <lat> <lon>`。
- 關鍵發現全寫在新檔 **`PHASE2.md`**（下個 session 必讀）：GPS飛粒菇 package、BlueStacks ADB(127.0.0.1:5555, hd-adb)、
  視窗相對點座標、設 GPS 的正確順序與一堆坑（剪貼簿要焦點循環同步、停止要在貼上前、權限彈窗每次都跳、
  不能看地圖要用 adb dumpsys 驗證、input text/打字/Cmd+V 都沒用）。
- 新增 `engine/winbounds`（動態取 BlueStacks 視窗座標）、`engine/set_gps.sh`。
- 實測：連續設台中/高雄/台北等座標，每次都 adb 驗證 mock location 正確，每點約 11s。
- Surroga 從此**不需要**了（設 GPS 已自己實作）。

**2026-10-06 進度（完整巡座標迴圈）**：`engine/scan_coords.sh <coords.txt>` 已串好並 end-to-end 驗證。
- 每點：set_gps → adb monkey 把 Pikmin 切回前景(等 6s，地圖自動跟到新座標) → 截圖 → `scan_filter.py`(用 detect.analyze)篩尺寸+空位 → 符合存 `<lat>_<lon>.png`。約 21s/點。
- Pikmin 要先手動切到「鳥瞰」俯視地圖一次（羅盤 248,878 → 地圖鈕 275,891）；之後迴圈會保持。
- 坑：screencapture 不能寫「.」開頭隱藏檔名（用 mktemp）；偵測只看實心紅點(可打)菇，被打/計時中的不算 → 「無活動菇」=沒有可打的。
- 細節全在 `PHASE2.md`。新增 `scan_coords.sh`、`scan_filter.py`。

**同日再加（偵測修正 + 刪點 + App UI）**：
- detect.py 修了「人數泡泡只看左邊」的假陽性（改左右兩側），並新增 `badge_count`（數任何紅色徽章＝有沒有菇）。
- `scan_coords.sh` 新增「**完全沒菇就刪點**」：EMPTY(badges=0)→不寫入 `kept_coords.txt`；有菇但不符→保留；不確定(GPS/截圖失敗)→保留。產出 `kept_coords.txt`（精簡後清單）。
- **App UI 接上巡座標迴圈**：左側「巡座標掃描」區塊（`ScanLoopEngine.swift` 串流跑 scan_coords.sh、`LoopScanBox`）；選範圍→開始，符合即時進右側清單、顯示進度/刪點數。權限要授權給 App。

**2026-10-07 進度（人數 N 的 OCR + 「≥2空位」篩選，已實作、用實際 screencapture 校正）**：
- `detect.py` 新增 `people_bubble()`（以**橘帽為錨**找人數泡泡）+ `read_bubble_number()`（Vision OCR 讀數字 N）。
  `analyze()` 每顆菇附 **`people`(N)** 與 **`free`(空位=5−N)**；`scan_filter.py` 新增 **`--slot free2`**（≥2空位 N≤3）；App「≥2空位」改用真 N。
- **關鍵設計（別推翻，都踩過坑）**：
  1. **以橘帽為錨找泡泡**，不是全圖掃綠色——全圖掃會把「地圖青綠 teal / 底部綠色UI鈕」當泡泡（實測誤讀出數字）。橘帽錨定還天然排除「有人打的藍菇」（藍菇無橘帽，使用者不關心）。
  2. **⚠️ 泡泡綠飽和度隨截圖來源差很多，一定要用「自適應門檻」**（`people_bubble` 的 `BUBBLE_SMARGIN/SFLOOR`）：
     - **screencapture 擷取 BlueStacks（實際掃描/App 用）**：泡泡綠 **S≈130-149**、地圖 teal **S≈53-81**。
     - 原生 .webp（reference 測試圖）：泡泡綠 **S≈243**、地圖 teal **S≈104-135**。
     - webp 的「地圖」S 竟和 screencapture 的「泡泡」S 重疊 → **任何固定門檻都會在某一來源誤判**（最早用固定 S≥170 校正，對實際 screencapture 全失敗）。解法：門檻 = `max(115, 該搜尋區背景綠S中位數 + 40)`，各圖自適應（「泡泡比它自己周圍地圖更飽和」兩來源都成立）。
  3. **補路徑**：有人打的菇徽章會變**半圓計時圈**，`red_dots`(實心紅點)抓不到 → 另掃「橘帽≥MIN_ORANGE 且上方有泡泡、未被 red_dots 配到」的菇（4人/高人數的菇多半這樣抓到）。
  4. **讀數字 `read_bubble_number`**：把泡泡內「人形圖示塗成背景綠」(只留數字)→整塊多尺度(6~14x)彩色放大→Vision OCR 投票，**最高票需≥2才採信否則回 None**。
     - ⚠️ 只裁數字(不含上下文)會把 **6 讀成 9**（方向誤判）；塗人形+保留泡泡框才穩。人形不塗會被當「2」(5→25)。
     - ⚠️ **篩選要「準」的只有 N=1~3**(free≥2 才符合)；N≥4 讀成別的數字或 None **一律仍被排除**，不影響篩選結果。所以 6→None、紅菇誤收但 N=10 之類都不影響「≥2空位」結果。
  5. `free` 可為 **null**（讀不出）→ `free2` 保守排除；「沒人打」仍靠 `attacked`（有泡泡=有人打，保留 people_white 當保險）。
- **⚠️ 數字有時效性**：同一地點同一顆菇，不同時間截圖人數會變（隨時有人加入）。**驗證 OCR 只能「同一張截圖內 肉眼 vs OCR」比對，不能跨時間比同一地點**。
- 效能：沒人打的點不觸發 OCR（0.05s/張）；熱門區每顆有人打的菇約 ~1s（5尺度OCR），一個點若多顆有人打會到數秒——但那種點多半滿人、free2 反正排除，可接受。
- 已驗證：實際 screencapture（高雄美麗島，N=5/5/5/10 讀對、6→None 安全）+ reference（圖8 N=4、圖5 右下 N=4）。**尚缺 N=1~3 的樣本**做最關鍵區間的驗證（之後掃到再補）。

**2026-12-27 修正（App 介面，已實機看過畫面）**：
- 掃描區塊底部的說明改成現況（不用再切鳥瞰、不需要螢幕錄製和輔助使用權限）。
- 每點等待秒數改成 10～20 秒、預設 10；以前存的 3～9 會自動變成 10（`loc_move.sh` 本來就最少等 10 秒，實際速度不變）。
- 剪枝估時從「等待秒數＋7」改成「＋4」，框選點數過多的提醒也改成同一個算法，符合實測的每點約 14 秒。
- 活動菇樣本的「參考（上次）」改成 11pt。它原本被縮圖裁掉、從來沒顯示過，一併修好。
- **整個 App 固定淺色外觀**（`GuguDogMushroomApp.swift` 的 `applicationWillFinishLaunching`）：塗鴉本是淺色紙底，系統切成深色時原生元件的字會變白、欄位會變黑。框選地圖也因此固定是淺色。
- 活動菇樣本視窗的說明改成按「用樣本重新校準偵測」，不再寫「跟 AI 說一聲」。

**2026-12-26 修正（掃描／剪枝會誤刪座標、第一點記錯地點）**：
- **畫面判斷接進掃描與剪枝**（`screen_state.map_problem`）：彈窗、步行畫面、首頁、地圖沒置中，都不再拿來找菇。會先跑 `pikmin_ready.py --fix-map` 調回地圖再重試；調不回來（彈窗）就保留座標並提示。
  修正前：掃描遇到彈窗、剪枝遇到彈窗／步行／首頁，都會判成「沒菇」而**刪掉座標**；地圖被拖開時不會跟著座標走，每一點都記錯。
- **`loc_move.sh` 等待期間每 2 秒重送座標**：`loc_setup.sh` 重建供應器後，遊戲會漏接第一次設位（只送一次，等 60 秒也不動）。修正前每次掃描、每個小地區剪枝的第一點，判讀的都是上一個地點的畫面。
- **剪枝改用 adb screencap**（和掃描相同）；舊的 Mac 視窗截圖在視窗小時會漏抓菇，切回地圖的點擊位置也是舊解析度的。
- 只在 9:16 解析度判斷，其他比例維持原本行為。測試：`engine/tests/test_scan_filters.py`。
- ⚠️ 2026-10 剪枝的 91 張 `*_pruned` 精簡表是在修正前產生的，可能誤刪；其中台北中山、中正、北投三區是 0 點。App 會優先用精簡表，所以這三區目前掃不到任何點。**2026-12-26 維持現狀，沒有搬動或刪除**；要恢復就把精簡表移走（App 會改讀原始表），或用修正後的剪枝重剪。
  不要對這三區跑 `remove_empty_pruned.py`：它會連原始座標表一起移走，但這三區的 0 點可能是誤判。
- `eval/` 測的是找菇本身，不含這層判斷，所以報告裡 `oct_02_popup`、`oct_08_walkview` 仍列為失敗，屬正常。

**2027-01-01 改接 Android Studio 模擬器**：
- 原因：BlueStacks 更新後，皮克敏走完 logo 就黑畫面（換三個版本都裝過），已移除。同一版皮克敏（159.5）在 Android Studio 模擬器上正常。
- 虛擬手機 `GuguDog_Pixel2`：Pixel 2、Android 13、Google Play 版，用根目錄的 `setup.sh` 建立（一次裝好全部，設定在 `engine/avd_config.ini`）。**虛擬手機的磁碟檔有使用者的登入資料，不能進 repo**（`.gitignore` 已擋）。設定與原因見 `docs/STARTUP_CHECK.md`。
- 所有腳本改由 `engine/device.sh` 找虛擬手機；縮放改用 `engine/pinch/`；指北針改成自動找位置。環境變數 `BS_ADB`、`BS_ADB_DEV` 改名為 `PIKMIN_ADB`、`PIKMIN_ADB_DEV`。
- **1 月活動菇「華麗蘑菇」已校準、使用中**（2027-01-01 23:14 套用，設定收在 `engine/event_profiles/01.json`）。
  - 校準新增「紅帽」學法（`calibrate.py` 的 `learn_red_cap`）：帽子主要是紅色時自動啟用。華麗蘑菇的紅偏粉（色相 −6～1），普通紅菇和火焰菇偏橘（2 以上），靠這個分開；金色帽緣只算紅帽旁邊的，避免把黃花算進去。
  - 「巨大」和「一般」放同一張截圖會被拒絕（每張只學最靠近中央的那顆）。
  - 人數泡泡要緊貼紅點才算，避免把地圖文字、玩家圖示的綠圈當成「有人打」。
  - 實測：使用者掃過、當時 0 個符合的 4 個點，重掃找到 2 個（含巨菇），其餘 2 點確實沒有。
- **開啟皮克敏卡住**已修：原本用 `monkey`，在沒有實體按鍵的虛擬手機上每次都失敗，改用 `am start`。從完全關機到準備完成實測 45 秒。
- ⚠️ 已知漏抓：紅點被上方另一顆菇（或它的影子）蓋住時，不會認成可打的菇（座標仍會保留）。和換模擬器無關，還沒修。

**2026-12-26 新增（啟動檢查 + App 圖示）**：
- App 啟動時檢查模擬器安裝 → 虛擬手機 → 皮克敏畫面，並把地圖調成縮到最小、置中、朝北；視窗最上方有狀態列。設計與實測事實見 `docs/STARTUP_CHECK.md`。
- 程式：`engine/screen_state.py`（看截圖判斷畫面）、`engine/pikmin_ready.py [--open]`（流程，可單獨執行）、App 的 `StartupCheck.swift`／`AppState+StartupCheck.swift`／`StartupCheckBar.swift`。
- 測試：`cd engine && venv/bin/python -m unittest discover -s tests`（37 項，不需要模擬器）。
- 檢查中按下掃描／剪枝／前往會排隊，等檢查結束才開始；從終端機跑的掃描也會被偵測到，不會去動畫面。
- ⚠️ 遊戲改版換按鈕圖案時會認不出畫面 → 重截 `engine/ui_templates/` 的四張小圖即可。
- ⚠️ 尚未實機驗證：沒安裝 BlueStacks、ADB 關閉、真正的夜間地圖（遊戲日夜看裝置時鐘，不看地點）。
- App 圖示：原圖與轉檔工具在 `app/icon/`，換圖步驟寫在 `make_icon.swift` 開頭。2026-12-26 定案為狗狗特寫（`icon_source.webp`），舊版已移除。

**2026-12-26 奇異蘑菇偵測已修好：新增「帽緣模式」，已套用為使用中設定**：
- 使用者同意後於 2026-12-26 13:05 套用並收進圖鑑（`engine/event_profiles/12.json`）；11 月設定備份在 `engine/mushroom_profile.json.bak-20261226-130515-663000`，圖鑑也有 `11.json`。App 直接讀專案的 engine，不用重裝。
- 做法：改以**淡粉紫帽緣＋橘色帽心**為錨，不看金黃色面積（`detect.analyze_rim`、`calibrate.learn_rim`）。**只有 profile 有 `rim` 才啟用**；校準學得到鮮明鑲邊的月份（如 11 月）維持原路徑，重新校準 11 月的輸出與原設定相同。
- 尺寸看帽緣左右延伸（一般 ±67px、巨大 ±118px），取較短側以排除鄰菇；人數泡泡只在徽章旁的小範圍找。帽心用「占帽緣比例」判斷，樣本重疊也不受影響。
- 結果：12 月 13 顆全抓到、0 誤報，552／1440px 相同；換另一張一般樣本校準結果一致。👤8 讀不出數字（回 None，篩選時本來就排除）。
- 未驗證：12 月夜間地圖、👤1～3 的奇異蘑菇、實際掃描。
- `eval/metrics.py` 的配對改為整體最佳配對（原本相鄰兩顆會誤算漏抓＋誤報）；10、11 月數字不變。

以下是修正前的診斷紀錄：
**2026-12-26 奇異蘑菇（12 月）第一次校準：候選不合格，未套用**：
- 樣本兩張已存 `reference/event_samples/2026-12/`，候選在 `engine/mushroom_profile.candidate.json`，評估圖 `dec_01~05`。
- 結果：沒參與校準的 2 張圖 6 顆抓到 5、漏 1、誤報 3，一般被判成巨大。**換成單獨一顆的一般樣本重算，結果幾乎相同 → 問題在演算法，不在樣本**。
- 根因：① 菇柄是金黃色（H≈22）和帽子同色域，被一起算進帽面積，巨大/一般只差約 1.2 倍（11 月是 3.3 倍）。② 粉紫帽緣很淡（S 中位數 40），低於 calibrate 要求的 S≥55，沒學到鑲邊，普通黃菇因此擋不掉。 ③ 米色道路和帽子同色域，菇壓在路上時連成一塊（381×393、填充率 0.07）被當路網丟掉，整顆漏抓；例：`dec_05` 的 (762,924)。

**2026-12-26 新增（活動菇圖鑑：用名稱切換）**：
- 使用者告知：活動菇每年同樣 12 種、每月一種，12 月＝**奇異蘑菇**。校準一次即可年年沿用。
- `engine/event_mushrooms.json`（名稱與外觀）、`engine/event_profiles/<月>.json`（各月設定）、`engine/event_mushroom.py`（列出／切換，會備份）。MCP 有對應工具，套用候選設定時會自動收進圖鑑。
- 現況：10、11、12 月已收錄；11 月名稱未知，別猜。沿用的前提是地圖縮放一致、遊戲沒改畫風。
- ⚠️ App 裡的「重新校準」按鈕仍只寫使用中的設定，不會收進圖鑑；App 介面也還沒有切換選單。
- ⚠️ 台北→Mildura 曾等 11 秒畫面仍停在台北，可能就是上面修好的「漏接第一次設位」。修正後台北→京都正常，更遠的距離還沒重測。

**2026-12-26 新增（偵測評估集 + MCP server）**：
- `eval/`：22 張圖、36 顆標註，`run_eval.py` 算漏抓/誤報並和基準比。**改 detect.py 或 calibrate.py 後請跑一次**。限制見 `eval/README.md`（樣本少、標註待人工複核）。
- `mcp_server/`：10 個工具（含圖鑑 2 個），讓 Claude 分析截圖、查歷史、校準、評估。校準只寫 `mushroom_profile.candidate.json`，套用是另一步且會備份。不含任何定位工具。
- `detect.py` 只加了環境變數 `MUSHROOM_PROFILE`（指定別份設定檔），沒設時行為不變；App 不用重建。
- ⚠️ **評估抓到、尚未修的問題**：
  1. **夜間地圖漏抓「有人打」的活動菇**（10 月組 4 顆全漏）。夜間草地 HSV 約 (85,90,106)，落在 11-02 改的人數泡泡門檻（H70–92、S≥85、V80–155）內，泡泡和背景分不開。
  2. `nov_03` 4 顆有人打的漏 2 顆（人數 4、1），草地是日間顏色，原因未查。
  3. 通知彈窗與 3D 步行視角被當成地圖；普通紅菇在 10 月設定下誤報 2 次。

**2026-11-08 修正 #2（巨菇假陽性：一叢小菇被整帽面積灌大、誤判巨大）**：
- 症狀（實掃回報，51.035/6.892）：介面選「巨大」掃到一顆巨大，但畫面上根本沒有巨大。
- 根因＝上一條把尺寸改用「整帽面積」後的副作用：`full_cap_area` 會把**一叢密集小菇**（例：giant 樣本裡
  (792,988) 那叢 8 顆小杯子蛋糕 full=15349）算成一大塊 → 超過 giant 門檻 13639 → 假巨大。面積分不出
  「一顆大帽 vs 一叢小帽」。
- 修：加入**紅冠判據 `red_crown_area`**（detect.py 新函式）＝帽中央紅/粉頂的最大連通塊。巨菇是『一顆大帽、紅冠大』；
  一叢小菇是『多顆小帽、各自紅冠都小，且叢聚不會把紅冠併起來』→ 對叢聚免疫。
  **巨大改成需「整帽面積達標 **AND** 最大紅冠 ≥ `red_crown_min`」兩者都成立**。
  - profile 新增 `red_crown_min`，calibrate 學 `√(giant紅冠×normal紅冠)`；2026-11 重算=396（giant樣本紅冠478、normal328）。
  - 實測紅冠：真巨菇 478/493/1504、一般與小菇叢 134~387 → AND 門檻把密集小菇叢(full 大但紅冠小)擋在巨大之外。
  - 向後相容：profile 沒 `red_crown_min`(舊校準)→ `_size_label` 不檢查紅冠(只看面積)。
- 驗證（5 張圖）：51.035 那幀 giant 0→**NOMATCH 巨大**(修好)；野外巨菇幀仍 **MATCH 巨大 x2**(含上一條修的側視巨菇)；
  giant 樣本只剩中央大帽判巨大、那幾叢小菇叢改判一般(更準)；normal/attacked 無回歸(people=2 free=3)。
  **只改 detect.py+calibrate.py+重跑校準，不需重建 App。**
- ⚠️ 殘留取捨：red_crown_min=396 與一般小菇叢最大紅冠(387)僅差 9，靠「面積 AND 紅冠」雙條件互補才穩；
  若未來某幀密集叢同時面積>13639 且某顆紅冠>396 仍可能假陽性，或嚴重遮擋的真巨菇紅冠<396 被判一般——屆時補樣本重校準。

**2026-11-08 修正（巨菇漏抓：單顆巨菇的橘環面積崩掉、既過不了下限又被誤判一般）**：
- 症狀（實掃回報，27.04966/88.27110 跟 48.49092/-81.34509 一帶）：介面選「巨大＋沒人打」，巡點畫面明明有
  無人巨菇卻沒出現在結果。實例畫面有兩叢無人巨菇，只抓到一叢。
- 根因＝**用「純橘環面積」當尺寸依據太脆弱**。活動菇帽是分層的（紅心／橘環／白帶／藍緣），橘色只是中間一條環。
  同一顆巨菇：帽子彼此重疊或較鳥瞰 → 橘色合併成大塊(~9978)；單顆、側視 → 橘環碎成細弧(~2446)。
  而 profile 的 `giant_area=5886`/`min_cap_area=2460` 是從「重疊/鳥瞰樣本(giant 9858)」學來的，所以野外單顆巨菇
  的 2446 **既 < 下限 2460 被整個擋掉、就算過了也 < 5886 被判一般**（2446 甚至比 normal 樣本 3514 還小 → 橘環面積
  根本分不出巨/一般）。
- 修：尺寸/下限改用 **整帽面積 `full_cap_area`**（detect.py 新函式）＝以橘帽為錨，在**局部窗格內**量 橘∪紅心∪藍緣
  的最大連通塊（局部→不會像全圖那樣整片併成一塊；錨在橘帽→補路徑無紅點也能用）。實測乾淨分界：
  normal 樣本 7511 / giant 樣本 24767 / 野外巨菇 25519、26375。
  - profile 新增 `min_full_area`、`giant_full_area`，由 **calibrate.py 同一把尺**從樣本學（`√(giant×normal)` 當巨大門檻、
    `0.7×normal` 當下限）；本次重算＝min_full_area **5258**、giant_full_area **13639**。
  - 向後相容：profile 沒有這兩個新鍵（舊校準）→ `_pass_min`/`_size_label` 自動退回舊橘環門檻，行為不變。
  - ⚠️ **菇的「數量」仍由紅點決定，整帽面積只決定「尺寸(巨/一般)」與「是否達下限」** → 改量法不會改變回報幾顆。
- 驗證：同一張巡點圖 2→4 顆（漏掉的巨菇=giant 沒人打回來了；右邊 👤5 那叢順便從誤判 normal 修正為 giant）。
  三張樣本圖(giant/normal/normal_attacked)重測，**舊法原本就量得準的標籤完全一致**（只救橘環碎裂的野外情形），
  人數偵測無回歸。**偵測在 Python 端(detect.py+profile，執行時讀)，App 以 subprocess 呼叫 → 不需重建 App**；
  只有 EventSamples.swift 校準摘要改顯示整帽門檻（已順手重建，下次啟動套用）。

**2026-11-07 修正（App 顯示 bug：有人打·滿位的活動菇被標成「沒人打」）**：
- 症狀（Brisbane 實掃回報）：-27.429,153.076 與 -27.397,152.964 的判斷不對。實況＝都是**有人打·滿位**的活動菇
  （半圓計時徽章＋👤5/👤5/👤7），偵測也正確判成 att=True/空位0；但 App 結果列卻顯示「沒人打」(綠勾)。
- 根因＝**巡座標掃描**走文字串流：`scan_filter.py` 印「MATCH 一般+巨大 x3 空位0」，App 的
  `AppState.parseSizesFromMatchLine` 只解析「尺寸+數量」，**attacked 寫死 false、free 不帶**→ 每顆看起來都沒人打。
  （`--json` 單資料夾分析那條路徑有真資料、不受影響；只有巡座標文字解析這條壞。）
- 修：`parseSizesFromMatchLine` 改從 ✅ 行的「空位N/…」(`parseFrees`)＋slot 模式還原每顆的 attacked/free：
  noOne 模式符合菇必沒人打(空位5)；其餘「空位<5=有人打」、配不到空位值時保守視為有人打。
  → 滿位活動菇正確顯示「有 N 顆有人打」(橘色人像)，不再誤標綠勾「沒人打」。
- 驗證：兩張問題圖 scan_filter 仍印 `空位0`；新解析 → allFree=false、slotSummary「有 N 顆有人打」。
  **改 Swift，需 `app/build_app.sh` 重建並重啟 App**（已重建+重啟）。既有結果列需重掃該點才會更新（歷史庫 line 482 的 attacked 本來就對）。
- 註：叢狀活動菇仍會被數成多顆（一叢被拆成 一般+巨大）＝既有「每個暖色塊各算一顆」行為，非本次範圍。
  另：`free=FREE_SLOTS(5)−N`。**✅ 2026-11-08 使用者確認遊戲機制**：「滿位」＝免蘑菇券的位子都有人了，而**每顆活動菇不分尺寸都固定只有 5 個免券位** → `free=5−N` 對巨大/一般皆正確，**不用依尺寸調容量**，`FREE_SLOTS=5` 保持不變。

**2026-11-02 修正 #2（又兩個偵測 bug：純金黃普通菇誤判活動菇 + 有人打的活動菇整批漏抓）**：
- 症狀（Boise 實掃回報）：① 43.612,-116.613 / -116.607 顯示「一般活動菇 x1」實際沒有；② 勾「≥2空位(N≤3)」時，人數≤3 的活動菇沒顯示。
- 根因①＝**整顆金黃的「普通菇」**暖色面積 ~4631，**比活動菇樣本(3514)還大** → 尺寸門檻擋不住(上次的 2460 對它無效)。
  真活動菇帽有**藍色鑲邊+紅心**的分層結構、普通菇沒有。修：**profile 驅動的「輔色/鑲邊」檢查**——
  `calibrate.py` 從樣本自動學出帽上非暖色的鮮明色(11 月=藍，Hue 峰~104、band[90,118])寫進 profile 的 `accent_hsv`/`accent_min_ratio`；
  `detect.is_event_cap` 要求帽外接矩形內該輔色像素/帽面積 ≥ 門檻(學到 0.137；真活動菇帽 0.19~0.62、金黃普通菇 0.00)。
  **樣本無明顯鑲邊的月份 calibrate 就不寫 accent→偵測不檢查**(向後相容；無 profile 時也不檢查)。
- 根因②＝**人數泡泡偵測失效**。泡泡是半透明深青綠膠囊，**飽和度和草地幾乎相同(S≈141)**，舊版「泡泡要比背景更飽和」的
  自適應門檻 → Smin 被推到 181、泡泡 0 像素通過 → 有人打的活動菇走不到補路徑(需橘帽+泡泡)、整批 `mush=0` 漏抓。
  真正可分的是**色相(泡泡 H≈77 比草地 55–63 更純綠)+明度(泡泡 V≈130 比草地 ≳160 暗)**。修：`_bubble_scan` 改用
  `BUBBLE_H_LO=70 / V 80–155 + 膠囊內含白色人形+數字(≥40px)` 抓泡泡(各來源通用、不再自適應飽和度)。
- 驗證：Boise 實掃——金黃普通菇→**不收**、真活動菇(giant 10013 / normal 3843~5707 多顆、含門檻邊緣 2464)**仍收**、plain 藍/粉菇**不收**、免費菇無幽靈泡泡；
  `normal_attacked` 樣本從 `mush=0`→**偵測到 2 顆、N=2 讀出、free=3**，free2 由漏抓變 `MATCH 一般 x2 空位3`。改 `detect.py`+`calibrate.py`+重跑校準，**不用重建 App**。
- ⚠️ 殘留風險：有人打的泡泡只在**使用者上傳的 normal_attacked 樣本**上驗證過(Boise spoof 區當下沒有別的玩家在打、掃不到活體有人打畫面)；若實掃 screencap 來源色偏較大、人數仍漏，需一張活體有人打的 screencap 再微調 `BUBBLE_*`。

**2026-11-02 修正（兩個偵測 bug：誤判巨大 + 普通菇被當活動菇多算）**：
- 症狀（使用者實掃回報）：① 某些畫面明明沒巨大卻判有巨大；② 「沒人打」數量多算一顆。
- 根因①＝**米色路網/河/橋**落在暖色帽色域，經形態學 CLOSE 合併成一個超大稀疏色塊(實測 708×699、面積 15168)
  → 面積爆表被判「巨大」。修：`detect.orange_comps` 加**帽形狀驗證**——`CAP_FILL_MIN`(填充率≥0.25)、
  `CAP_ASPECT_MAX`(長寬比≤4)、`CAP_MAXDIM`(最大邊≤400)。真帽紮實(填充0.35~0.65)、路網稀疏(0.03~0.15)/細長，乾淨分開。與色/尺寸無關，各月通用。
- 根因②＝**普通菇**(紅/藍傘+白點+奶油底座)只有底座落暖色域、面積 ~1500–2165，卻 ≥ 舊門檻(0.4×樣本=1406)被當活動菇。
  真活動菇是「整叢華麗分層帽(藍框橘黃紅心)」面積 ~3457–3867。修：`calibrate.py` 的 `NORMAL_AREA_FRAC` 0.4→**0.7**
  (門檻 1406→**2460**)，落在普通菇(≤2165)與活動菇叢(≥3457)之間 → 重新校準 2026-11 profile。
- ⚠️ **判定準則**：當月活動菇＝使用者樣本那種**華麗分層叢**；紅/藍傘白點的是**普通菇不算**(即使實心紅點沒人打)。
- 驗證：三張問題圖 34.891 x3→**x2**、34.883 x2→**x1**、34.875 有巨大→**無巨大/無活動菇**，全對上實況；
  回歸 kyoto/osaka 無新誤判；真活動菇(含有人打的 3709 叢、免費的 3665~3867)仍正常偵測。改 `detect.py`+`calibrate.py`，**不用重建 App**。

**2026-11-02 新增（活動菇「一鍵自動校準」：每月換菇不用改程式/找 AI）**：
- 延伸上傳功能：sheet 底部「用樣本重新校準偵測」→ 跑 `engine/calibrate.py` 從樣本自動學出當月活動菇的
  帽色域(主色相峰值±容差)+尺寸門檻 → 寫 `engine/mushroom_profile.json`；`detect.py` 的 `_load_profile()` 載入覆寫
  `CAP_H_LO/HI/S_MIN/V_MIN/MIN_ORANGE/GIANT_AREA`，`orange_comps` 改用這組(處理跨色相0)。沒 profile→萬聖節橘預設(向後相容)。
- 關鍵：尺寸門檻**用學到的色域跑 detect.orange_comps 量帽面積**(和 detect 判尺寸同一把尺)，別用 ROI 面積(單位不符會全判巨大)。
- 實測(使用者上傳的 2026-11 藍帽+暖色層菇)：預設橘色→偵測不到；校準後 giant_free→MATCH x5、normal_free→一般 x1。
  App 內按鈕實測成功：「已學會這個月的菇，帽色相10–32(峰21)，一般下限1406，巨大門檻5886，樣本上測到13叢」。
- 檔案：`EventSamples.swift`(新增 `CalibrateEngine`)、`EventSampleView.swift`(校準區+「目前偵測:<月>」狀態)、
  `engine/calibrate.py`、`engine/detect.py`(profile 載入)。App 走 Process 呼叫 calibrate.py，detect 是 script，**都不用重建 App**。

**2026-11-02 新增（App 內「活動菇樣本」上傳功能）**：
- 每月活動菇換造型/顏色 → 需定期更新 detect.py 要抓的樣子。App 左側控制面板新增 **「活動菇樣本」GroupBox**，
  按「管理活動菇樣本…」開 sheet，可**直接上傳當月截圖**；sheet 逐欄標示要上傳的狀態（尺寸 巨大/一般、人數 沒人打N=0/有人打），
  並顯示上次活動參考縮圖。檔案：`app/.../EventSamples.swift`(model+store)、`EventSampleView.swift`(UI)。
- 存放：`reference/event_samples/<YYYY-MM>/<slot>.<ext>` + `manifest.json`（slot=giant_free/normal_free/normal_attacked）。
  `AppState.referenceDir` 新增（= engine 上一層的 reference/）。預設月份=當月。已 build + 實機截圖驗證 GroupBox 與 sheet 正常。
- ⚠️ 目前只**收集/保存樣本**；真正依樣本重調 detect.py 色域/尺寸仍人工：使用者上傳後說一聲，讀該月資料夾+manifest 再調門檻/色域。

**2026-10-21 修正（偵測在 BlueStacks Air 下漏抓 → 擷圖改 adb + 解析度正規化）**：
- 症狀：畫面明明有菇，掃描/偵測卻回「無活動菇」（改座標正常）。根因：使用者換成 **BlueStacks Air**、
  Android 解析度改 **1440×2560**、Mac 視窗縮到 **552px**。舊 `scan_coords.sh` 用 `screencapture -l<winid>` 抓到 552px 含外框小圖
  → 菇體像素 < detect 面積門檻(`MIN_ORANGE=2000` 等) → **全部漏抓**。
- 修 ①：`scan_coords.sh` 擷圖改 **`adb exec-out screencap`**（Android 原生、無外框、不需 macOS 螢幕錄製權限）；
  地圖鈕 `MAP_TAP` 改依 `wm size` 比例自動換算（1440×2560→`787 2414`）。
- 修 ②：`detect.py` 進 `analyze` 先把畫面**等比例縮到 1080 寬**（新常數 `CANON_W`）再偵測——所有面積門檻都是對 1080 調的，
  不正規化在 1440 會尺寸誤判(一般↔巨大)、在 552 會全漏。兩修正讓偵測與解析度/視窗大小無關；App（folder-watch 與掃描）都走 detect.py 自動受惠，**不用重建**。
- 驗證：修正後同點掃描「NO 無活動菇」→「✅ 一般 x1」；android 原生圖 MATCH x6；552px 舊圖也從 0→6。
- ⚠️ 仍需 Pikmin 停在**標準鳥瞰縮放**；縮太近菇體過大一樣會漏。偵測仍只抓**橘色萬聖節菇**，其他顏色的菇不計（活動若換色需另調）。〔後來已改成每月校準，不限橘色〕

**2026-10-07 進度（定位改用 ADB，放棄飛粒菇，快 ~1.8 倍）**：
- 設定位改用 **Android `cmd location` 測試供應器**（`engine/loc_setup.sh` 一次性 + `engine/loc_move.sh <lat> <lon>` 每點），**不再需要 GPS飛粒菇**。每點 ~12s（原飛粒菇 ~22s）。實測 5 連點(台北/高雄/台中/北海岸)全對。
- 關鍵坑：① 要建 **fused** 測試供應器 + `--accuracy 1` 才蓋得過 BlueStacks 自己的真 GPS；② setloc 後等 3s 再把 Pikmin 背景→前景(onResume)才不會延遲一步；③ 移動後要讓 onResume/準心 recenter 視角。全寫在 `PHASE2.md` 的「## 1.5 快速定位」。
- `scan_coords.sh` 已改用 loc_move（移除飛粒菇 set_gps + 手動切 Pikmin）。`set_gps.sh`(飛粒菇) 保留作備援。
- App 不用改（照呼叫 scan_coords.sh）。前置多一步：每次 BlueStacks 重開後先跑 `loc_setup.sh`。
- ⚠️ 另測到：Pikmin 俯視地圖「最大拉遠」只約 0.008° 寬 ≈ 現有間距，拉遠無法大幅減點（詳見對話/PHASE2）。所以走「加速定位」這條而非「拉遠減點」。

**2026-10-08 進度（App UI 加頂端模式切換）**：
- `ContentView.swift` 視窗頂端加 **segmented control** 切換兩模式；`Models.swift` 新增 `AppMode`（`.boxSelect`/`.rangeSearch`），`AppState.mode` **預設 `.boxSelect`、不持久化**（每次啟動都停在「框選找菇」，使用者指定）。
- **框選找菇**（default）：地圖拉矩形框選。**MapKit 地圖框選本身尚未實作**〔隔天 2026-10-09 已完成，佔位卡已移除〕→ 此分頁目前是「開發中」佔位卡（`MapBoxSelectBox`），提示切到「大範圍搜尋」。
- **大範圍搜尋**：原本能跑的流程 = `RegionSearchBox`（選範圍）+ `LoopScanBox`（巡座標掃描）+ `CoordTablesBox`（我的座標表），完整保留。
- 共用（兩模式都在）：尺寸/空位篩選（抽成 `SizeFilterBox`/`SlotFilterBox`）、截圖資料夾分析（`ScreenshotFolderBox`+`StaticScanBox`，原「掃描」改名「掃描現有截圖」以別於巡座標掃描）、`EngineSettingsBox`。
- 純 UI 重組，無邏輯/引擎改動；`swift build` + `build_app.sh` 通過。下一步可接「真的做地圖框選」（MapKit 地圖→拉矩形→產生範圍內座標→丟給 `scan_coords.sh`）。

**2026-10-08 進度（UI 風格系統 + 選定 C 塗鴉本）★跨 session 協作**：
- 由「APP UI 設計與風格選擇」session 出規格（`app/DESIGN_DIRECTIONS.md`），本 session 實作。只做視覺皮層、不碰功能。
- **地基已建**（在 App Sources，正式整合時用）：`Theme.swift`（`AppTheme` 4 風格 + `ThemeTokens` 完整配色/字體/度量 + `@Environment(\.theme)` 傳遞）、`ThemedComponents.swift`（吃 token 的 `ThemedCard`/`ThemedBadge`/`StatusChip`/`PrimaryButton`/`ThemedTabBar`/`ThemedThumbFrame`/`ThemedConsole`…）。`swift build` 通過。
- **選風格流程（使用者指定「先做預覽、不碰 ContentView」）**：先用 SwiftUI `ImageRenderer` 離線渲染 4 風格 PNG，再用 HTML Artifact 畫 A/C 兩張精緻 mockup。**使用者（前介面設計師）選定 C 塗鴉本**、A 田野圖鑑留備案。
  - C 框線走**手繪感**：rough.js（jsDelivr CDN）`roughness 0.85`/`bowing 0.8`，載入失敗退回虛線框。
  - ⚠️ **mascot 小狗由使用者自己畫**，mockup 內是佔位，待替換。
- 成果存檔：`app/design/`（`style_mockup.html` + `preview/` 渲染工具與 PNG + `README.md`）。線上 Artifact：https://claude.ai/artifact/Q7TMFjXHT6j9bGxxwLqQxR
- ⚠️ **並發注意**：ContentView.swift 此期間有多個 session 在動（座標表生成加了剪枝/城鎮表等）。本 session 全程**沒碰 ContentView**（照使用者指示，只做獨立預覽/mockup）。
- **下一步**：把 C 塗鴉本正式套進真的 `ContentView.swift`（用 token 系統＋共用元件）——**動手前先跟其他 session 協調 ContentView 編輯時機**，避免互相覆蓋。

**2026-10-09 進度（結果庫 + 歷史掃到菇：不污染截圖資料夾 + 去重）★詳見 `docs/RESULTS_LIBRARY.md`**：
- **問題**：① 巡座標掃描把符合截圖存進使用者的 `~/Pictures/Screenshots/scan_*`（污染個人資料夾、不自動清）；② 「掃描現有截圖／自動監控」每次把整個資料夾重掃（含舊的已判定有菇）、重複洗版。
- **解法**：App 不再寫進使用者截圖資料夾，全部進 **App 專屬結果庫 `~/Pictures/咕咕狗撿菇/`**（`ResultsLibrary.root`）；靜態掃描掃完把原圖**搬進 `<資料夾>/processed/`**，這同時是去重記憶（下次頂層只剩新圖、detect 非遞迴不會再掃 processed）。
- **歷史持久化**：新增 `HistoryStore`（`history.json`）+ `HistoryRecord`，巡座標 `✅` 與靜態符合都寫一筆，從今天起累積。`AppState.history` 持有。
- **為未來「歷史掃到菇」頁面備好**（使用者規劃：瀏覽/手動清除/存到特定座標表或新增表複選加入）：`history.records` / `delete` / `clear` / `coords(for:)` + `AppState.createCoordTable()` / `appendCoords(_:to:)` 都做好了，那頁**只缺 UI**（建議新檔 `HistoryView.swift`）。
- 新檔 `ResultsLibrary.swift`、`AppState+History.swift`；改 `AppState.swift`（`scan()` 重構、`startCoordScan()` 輸出、`handleLoopLine()` 寫歷史）、`engine/scan_coords.sh` 預設 outdir。**沒碰 `ContentView.swift`**。
- 已測：單元（真原始碼 21 項）+ 端對端（真 AppState 11 項，含二次掃描去重）+ `swift build`/`build_app.sh`/`detect.py --json` 全過；測試用快照還原 UserDefaults、清掉結果庫，不留痕跡。

**2026-10-10 進度（結果清單：全部清除→垃圾桶 + 座標複製鈕）**：
- 右側「掃描結果」標題尾端加 **🗑 全部清除** 鈕（清單有東西才出現）：點擊把清單內截圖移到結果庫垃圾桶 `~/Pictures/咕咕狗撿菇/.trash/`、`results` 與 `scannedCount` 歸零；**App 關閉時（及下次啟動清殘留）整個刪除垃圾桶**（`AppDelegate.applicationWillTerminate`/`applicationDidFinishLaunching`）。等於「先進垃圾桶、關 App 才真的刪」，本次開著期間還留著可反悔。**不碰 `history.json`**（歷史是另一獨立功能）。檔名碰撞自動加 `_1`。
- 每列座標旁加**明確的複製鈕**（`doc.on.doc`）；原本「點座標文字複製」(link 樣式) 改為純文字 + 複製鈕，複製入口更明確。
- 動過的檔：新檔 `AppState+Results.swift`（`clearResults()`）、`ResultsLibrary.swift`（加 `trashDir`/`emptyTrash()`）、`GuguDogMushroomApp.swift`（加 `AppDelegate` 清垃圾桶）、`ContentView.swift` 兩處最小 diff（`ResultsPanel` 標題 + `ResultRow` 座標列）。**未碰 `AppState.swift`**（降低與其他 session 爭用）。
- 已測：`swift build` + `./build_app.sh`(release+簽章) 通過、App 重開無 crash、靜態掃描管線在新版跑通（命中→結果庫 `static_` 副本→原圖進 `processed/`）；**standalone harness 跑真 `AppState.clearResults()` 全綠**（移垃圾桶、檔名碰撞保留 `_1`、`results`/`scannedCount` 歸零、空清單再清安全、`emptyTrash` 後垃圾桶消失）、結果庫無殘留、`history.json` 未動。⚠️ live GUI 目視／點擊因當下螢幕鎖定（使用者不在）未做，清除邏輯已由 harness 證實、複製鈕為純 SwiftUI 版面（已編譯）。

**2026-10-10 進度（台灣鄉鎮市區座標表，城鎮型三層）**：
- 新增**台灣**城鎮型座標表 `reference/grids/taiwan_towns/`：縣市 → 鄉鎮市區（**22 縣市、364 鄉鎮市區、44,267 點**，0.008 間距、3 位小數、北→南西→東）。結構同澳洲/德國：`<縣市ascii>/<TOWNCODE>_<鄉鎮市區>.txt` + `_catalog.tsv`（tz=Asia/Taipei）。
- 產生流程（新腳本 `scripts/make_tw_towns.py`，需 geo venv）：內政部鄉鎮市區界(WGS84，kiang/taiwan_basecode `city.geo.json`)多邊形內鋪 0.008 格點（**海面由行政界包含自然排除**）→ 道路 1km 過濾（`extract_roads.py` 由 Geofabrik `taiwan-latest.osm.pbf` 抽 highway→`roads.npz`，road_filter 同法、預設「all」等級）→ 城鎮型 catalog。
- **剔除（使用者指定，綁縣市）**：臺北市 大安區/松山區/信義區、臺南市 中西區（⚠️大安區臺中也有、信義區基隆也有，只剔臺北的）。
- App 接線：`BuiltinRegions.townCountryMap` 加 `("taiwan_towns","台灣")`、`AppState.builtinCountryTZID` 加 `"台灣":"Asia/Taipei"`。**未碰 ContentView**。
- 已測：`make_tw_towns.py` 跑通、格式/範圍驗證（含馬祖 26°N、金門 118°E、彭佳嶼外島皆判合法）、剔除精準；harness 跑真 `RegionCatalog.loadTowns`＝台灣 364 區、大安區只剩臺中、信義區只剩基隆、松山/中西全消失；`swift build`+`build_app.sh` 通過、App 重開載入「3366 地區（內建 3365+匯入 1）」已含台灣。
- geo 原始資料在 `scripts/_geo_cache/tw/`（pbf 327MB + roads.npz 87MB + geojson 32MB，約 450MB，**快取可刪、重跑會重抓**）；geo 套件在 `scripts/.geovenv`（numpy/shapely/osmium，與 `engine/venv` 分離）。

**2026-10-10 進度（「歷史掃到菇」頁面 UI）**：
- 新檔 `app/Sources/GuguDogMushroom/HistoryView.swift`：以 sheet 呈現的歷史頁，接 `RESULTS_LIBRARY.md` 早就備好的資料層（`HistoryStore` + `AppState.createCoordTable/appendCoords`），**沒改 `AppState`**。
- 功能：瀏覽 `history.records`（縮圖/座標+複製/尺寸徽章/空位/來源·模式·時間）、每列 checkbox + 全選、「刪除選取」「全部清除」（二次確認、連圖片刪）、「存成新座標表…」(popover 填國家/表名/時區) 與「加進現有座標表 ▾」(Menu 選既有表)；無座標紀錄自動略過不可匯出。
- 入口：右側「掃描結果」標題列「🕐 歷史」鈕。`ContentView.swift` **僅 `ResultsPanel` 三處最小 diff**（`@State showHistory` + 鈕 + `.sheet`）。
- 風格：原生 `GroupBox`/`List`（與 ContentView 一致），之後 C 塗鴉本套皮一起 themed。
- 已測：`swift build` + `./build_app.sh`(release+簽章) 通過；**實機**（新建置）打開 sheet 顯示 11 筆歷史、disabled 狀態正確、「全選」後匯出/刪除鈕亮起、關閉無 crash。未實際執行刪除/建表以免動到真資料（該路徑資料層已有單元+端對端測試）。

**2026-10-10 進度（「前往」鈕：點座標 → ADB 位移）**：
- **右側「掃描結果」每列** + **「歷史掃到菇」頁面每列**，座標旁都有**「前往」鈕**（紙飛機圖示）：點了把該座標透過 ADB 傳到 BlueStacks、移動定位，不用再回去跑指令。（`ResultRow` 與 `HistoryRow` 共用同一個 `AppState.goTo(_:)`。）
- 底層就是巡座標在用的 `engine/loc_move.sh <lat> <lon>`（ADB `cmd location`，約 12s）。**自我修復**：若回 `FAIL 無法設定 fused 位置`（BlueStacks 偶爾收回測試供應器），自動跑一次 `loc_setup.sh` 重建供應器再重試一次（等同 scan_coords 的前置）。
- UI：進行中該列顯示 spinner、log 印「📍 前往 …／↻ 重建後重試…／✅ 已前往」；`前往`在巡座標掃描/剪枝/另一次前往進行中時 disable（BlueStacks 一次一件事）。
- 新檔 `app/Sources/GuguDogMushroom/AppState+GoTo.swift`（`goTo(_:)`，背景跑、非阻塞）；`AppState.swift` 加 2 個 `@Published`（`isTeleporting`/`teleportingCoord`）；`ContentView.swift` `ResultRow` 加 `@EnvironmentObject` + 一顆鈕、`HistoryView.swift` `HistoryRow` 同樣加（最小 diff）。
- **已實機端對端驗證**：①「掃描結果」點「前往 42.315,140.996」→ loc_move 先 FAIL（供應器被收回）→ 自動 loc_setup → 重試成功；`adb dumpsys` 確認 `fused 42.315,140.996 hAcc=1.0`。②「歷史」頁點「前往 42.371,141.028」→ 位置變到 `fused 42.371,141.028 hAcc=1.0`。兩處都真的蓋過真 GPS、位置變了。`swift build`+`build_app.sh` 通過。座標解析支援負數（南半球）。

**2026-10-11 進度（C 塗鴉本皮已套入 App）★跨 session 協作**：
- 分工：UX session 出規格（`app/design/TYPE_COLOR_SPEC.md` §1~§6）＋截圖複驗；「座標表生成」做 §6 選取模型（`AppState+Selection.swift`，19 項邏輯測試過）；本 session（APP UI 修正）做視覺皮層＋多選 UI。
- **做法＝低 churn 全域樣式**（新檔 `SketchSkin.swift`）：各畫面根部掛 `.sketchSkin()` 一次全套到（含子視圖 MapSelectView；sheet 另掛並傳 `bg:`）。
  - 紙感 `canvas`＋**筆記本點陣底**（§2.6，只鋪視窗底、卡片不鋪）；掃描結果/歷史改 **`readingBg #F7F2E6`** 暖象牙白（§2.7）。⚠️ **SwiftUI `List` 要 `.scrollContentBackground(.hidden)`+`.listRowBackground(readingBg)`** 才不會留原生深底（歷史清單踩過，已修）。
  - **手繪框卡片**：原生 `RoughRoundedRect: Shape`（種子雜訊抖動，取代網頁的 rough.js）+ `SketchGroupBoxStyle`；靛藍基底文字、珊瑚 `.tint`。
  - §4 頂端自訂 segmented（`SketchSegmented`：選中實心珊瑚、未選 ink 字、**失焦/開 sheet 不變淡**，故不能用原生 `Picker(.segmented)`）。
  - §5：`SketchCheckToggleStyle`/`SketchRadioRow`/`SketchStepper`(自訂 +/−，原生 Stepper 皮下偏淡)/`SketchProgressStyle`；搜尋框 panelAlt+ink 框；貼紙徽章(`ThemedBadge`)/狀態 chip(`StatusChip`)/剪枝/已精簡色。
  - §6 選範圍多選 UI：`SketchCheckBox`(三態)；cityRow→`toggleSelection`/`isSelected`、大地區「整區」→三態 `bigSelectionState`/`toggleBig`、底部「已選 N 區 · M 點」`selectionSummary`+清除（對接座標表生成模型，舊 API 保留）。
- **字級不動**：維持 15pt semibold 標題／11pt 最小（見 [[min-font-11pt]] 設計系統規則）。⚠️ UX 一度轉述「改 13/10」，經**與使用者本人直接確認為誤**、維持 15/11（兩次轉述不符的教訓，見 [[peer-claims-not-user-approval]]）。
- **驗證**：`swift build`+`build_app.sh`+開 App（沒崩）；離線 `ImageRenderer` 驗皮元件；UX 截圖複驗整張皮。**互動點測（多選/三態/聯集掃描）待使用者在真機點測。mascot 小狗仍待使用者自己畫（App 內未放佔位）。**
- 檔案：新增 `SketchSkin.swift`；改 `ContentView.swift`/`MapSelectView.swift`/`HistoryView.swift`。design 面文件由 UX 維護。

---

## 2. 遊戲 / App 背景（很重要，先搞懂環境）

- **Pikmin Bloom**（皮克敏）跑在 **BlueStacks Air**（Android 模擬器，Mac 版）。
  - BlueStacks 的 .app 在 `/Applications/BlueStacks.app`，**行程/視窗擁有者名稱是 `BlueStacks`**（不是 "BlueStacks Air"）。
  - Android 解析度 **1440×2560**（9:16）。App 透過 ADB 擷圖和點擊，和 Mac 視窗的位置、大小無關。
- **「GPS飛粒菇」**（裝在 BlueStacks 裡的 GPS App）是**舊的**定位方式，2026-10-07 起已不需要，只剩 `set_gps.sh` 備援會用到。
  - 介面見 `reference/images/gps_app_coordinate_screen.png`（就是對話裡的「圖9」）。
  - 下方有個 **input 顯示目前座標**，格式 `32.2268520, 130.7415530`（lat, lon，約 7 位小數），**不用點擊一直顯示**；右邊有「貼上」綠色按鈕、下面有「更新固定位置」綠色大按鈕、「停止」按鈕。
  - OCR 在這畫面能穩定讀到座標（在 px(108,1317) 那行）。
- **Surroga**（`/Applications/Surroga.app`，bundle id `cn.pgang.surrogate`）是使用者原本用的**自動化/巡座標工具**。
  - 它沒有 AppleScript API，也沒有 CLI，無法和 App 整合。
  - 所以需要的功能都**自己重新實作**（見 PHASE2.md），沒有使用或拆解它的程式。
    使用者分段口述了流程、也一起實測調好了。**Surroga 已不需要**，巡座標也已由 `scan_coords.sh` 完成。

### ⚠️ ToS 風險
模擬定位可能違反 Pikmin Bloom 的服務條款，帳號有被停權的風險。本專案為個人學習與自用。

---

## 3. 偵測邏輯與門檻（核心，別重新推導）

偵測在 `engine/detect.py`，用 venv 裡的 OpenCV 跑。

**先確認畫面**：掃描和剪枝在找菇之前，會用 `screen_state.map_problem` 確認是置中的地圖（`detect.py` 本身不做這件事）。

**兩種找菇模式，由設定檔決定**：
- **帽緣模式**（設定檔有 `rim`，目前的 12 月用這個）：以淡粉紫帽緣＋橘色帽心為錨，見 `analyze_rim`。
- **橘帽模式**（設定檔沒有 `rim`，10、11 月用這個）：就是下面的步驟。

對每張截圖：

1. **是不是地圖**：HSV 綠+藍 terrain 佔比 `≥ 0.45`（`MAP_GATE`）。排除 BlueStacks 探險畫面、桌面截圖。
2. **找紅點徽章**：紅色（HSV H 0–8 或 172–180、S≥150、V≥140）連通塊 → 取**實心(fill>0.78)、夠圓(circ>0.68)、未被裁切、半徑 9–45px** 的圓 = 蘑菇「可打」徽章。
   - ⚠️ **圓度門檻是 0.68 不是 0.78**：PNG 截圖邊緣較鋸齒、圓度較低（實測右邊那顆菇 circ=0.73）；webp 較圓。這個坑踩過，別改回 0.78。
3. **是不是當月活動菇**：紅點**正下方**找「橘帽」連通塊（色域由 profile 覆寫，預設萬聖節橘），
   再要求 `is_event_cap`＝帽上有足夠**藍緣輔色**（擋純暖色普通菇）。色域/輔色每月由 calibrate 自動學。
4. **尺寸＋下限**（2026-11-08 改，**別再用純橘環面積**）：改量 **整帽面積 `full_cap_area`**＝以橘帽為錨、
   局部窗格內 橘∪紅心∪藍緣 的最大連通塊。因為純橘環只是分層帽的一條環，**同一顆巨菇**會因視角/鄰帽重疊
   從 ~2446 跳到 ~9978 → 單顆巨菇漏抓。整帽穩很多（實測 normal ~7500、giant ~2.5萬）。
   - 門檻由 profile 的 `min_full_area`(下限)/`giant_full_area`(巨大) 決定，calibrate 從樣本學
     （巨大=√(giant×normal)、下限=0.7×normal；2026-11=5258/13639）。
   - 舊 profile 沒這兩鍵 → 自動退回純橘環 `MIN_ORANGE`/`GIANT_AREA`（向後相容）。
   - **巨大還要過「紅冠關卡」**（2026-11-08 #2）：整帽面積會被**一叢小菇**灌大 → 單靠面積會把密集小菇叢誤判巨大。
     加 `red_crown_area`(帽中央紅頂最大連通塊，對叢聚免疫)：**巨大需 `full≥giant_full_area` AND `紅冠≥red_crown_min`**
     （calibrate 學 √(giant紅冠×normal紅冠)；2026-11=396）。profile 沒 `red_crown_min`→ 不檢查紅冠(向後相容)。
   - ⚠️ **菇數量由紅點決定，整帽面積只管尺寸(巨/一般)與下限 → 改量法不改變回報幾顆**。詳見第 1 節 2026-11-08 兩條目。
5. **有沒有人打（綠色人數泡泡）**：主要靠 `people_bubble`（見第 6 點）；它沒找到時，再用這個舊判據補一次：紅點**左右兩側**找「飽和綠連通塊內含白色（人形+數字）」。
   - 白色像素量 `≥ 20`（`BUBBLE_WHITE`）= 有人在打。
   - ⚠️ 不能只用「綠色比例」判斷——地圖本身是綠的。要用「綠連通塊『遮罩內』含白色」才分得開（目標 white≈0、有人打 white≈42+）。
   - ⚠️ **2026-10-06 修正**：人數泡泡實測在紅點**右邊**，舊版只看左邊 → 當菇的計時圈滿格(看起來像實心紅點)+右側有人時，被誤判成「沒人打」(高雄實掃抓到 2 顆假陽性)。已改成**左右兩側都找**；真可打的(兩側皆無泡泡)不受影響。
6. **空位（✅ 已實作）**：**Vision OCR 讀綠泡泡裡的數字 N**。每菇 5 個免費位，空位 `free = 5 − N`。
   - 「沒人打」= N=0（無泡泡）；「≥2 空位」= `free ≥ 2`（N ≤ 3）。
   - 偵測細節見 detect.py 的 `people_bubble()`/`read_bubble_number()` 與上面 2026-10-07 進度。**以橘帽為錨**（非全圖）。泡泡用「色相偏純綠（H 70–92）＋比草地暗（V 80–155）＋裡面有白色人形和數字」來找，**不能靠飽和度**（和草地幾乎相同，2026-11-02 修正）。

`detect.py` 門檻常數在檔案最上面：`MAP_GATE / MIN_ORANGE / GIANT_AREA / MIN_FULL_AREA / GIANT_FULL_AREA / BUBBLE_WHITE / MIN_DIM`（尺寸實際用 FULL 那組，見第 4 點）。

### 參考圖對照（在 reference/images/）
- `redcircle_solid.png` / `redcircle_on_blue.png`：使用者裁的「紅點徽章」樣本。
- `mushroom_halloween_art.jpg`：萬聖節菇官方插圖（橘帽+紫點+黃色發光柄）。
- `map_normal_mushrooms.webp`（圖5）：多顆一般菇、沒人打。
- `map_one_available.webp`（圖6）：右邊一顆可打、左邊藍菇有人打。
- `map_normal_event_mushroom.webp`（圖7）：中左一般萬聖節菇（2 個紅點）。
- `map_giant_event_mushroom.webp`（圖8）：右下巨大萬聖節菇（正被 4 人打）。
- `gps_app_coordinate_screen.png`（圖9）：GPS App 座標畫面。

---

## 4. detect.py 的命令列介面（現況）

```
python detect.py <資料夾> --giant|--normal [--outdir 名稱] [--grab-coord] [--stop-surroga] [--report]
```
- `--giant` / `--normal`：要找的尺寸（必填）。
- `--outdir`：符合者複製到 `<資料夾>/<名稱>/`（預設 `gugupapa`）。
- `--grab-coord`：找到符合時 → 用 `winid` 取 BlueStacks 視窗 → `screencapture` 擷取 → `ocr` 辨識 → regex 抓 `lat, lon`（取最上面那個=input，排除「中心」）→ `pbcopy` → **用座標當檔名**。
- `--stop-surroga`：找到就結束 Surroga（先 osascript quit，必要時 killall）。
- `--report`：只報告不複製。

另有 `--json`（App 用，只分析、不複製、不操作 BlueStacks）和 `--rename-clipboard`（用剪貼簿內容當檔名）。

> ⚠️ **`commands/` 的兩個篩選指令在專案裡不能直接執行**：它們找的是同資料夾的 `detect.py` 和 `venv`，但專案裡這兩樣在 `engine/`。
> 原版在 `~/Desktop/ScriptTool/pikmin-mushroom-filter/`，檔案齊全，但那份 `detect.py` 是 10 月的舊版，只認得萬聖節菇。現在請用 App。

兩個 `.command`（在 commands/）就是固定參數的包裝：
- `General_EventMH.command` → `--normal --outdir gugupapa --grab-coord --stop-surroga`，完成後自動關終端機。
- `Big_EventMH.command` → `--giant --outdir Biggugupapa --grab-coord --stop-surroga`，同上。
- `capture-bluestacks.command` → 擷取 BlueStacks 視窗存到 `~/Pictures/Screenshots/`，自動關閉。

### ⚠️ 已知問題（取座標會失敗的原因）
`--grab-coord` 擷取的是**當下**的 BlueStacks 畫面。**只有當 BlueStacks 正停在「GPS飛粒菇」座標畫面時**才讀得到座標；
若停在 Android 主畫面或遊戲畫面，OCR 讀不到 → 回報「OCR 取座標失敗」、沿用原檔名（fallback 不會漏存截圖）。
→ 這是**時序/畫面狀態問題，不是權限或程式 bug**。只影響舊指令；App 掃描時座標來自座標表，不需要 OCR 讀座標。

### 其他歷史
- 原本的 `--grab-click 413,381`（點擊→Ctrl+A→Ctrl+C 選取 input 文字）已**棄用**，因為那個 input 選不到/複製不到。改成現在的「截圖+OCR」。
- 全選/複製曾用 Cmd，已改 Ctrl（但整段已被 OCR 取代，cliclick 目前用不到了）。

---

## 5. 權限（在使用者的終端機 / 之後的 App 要授權）

這個 session 的 Claude shell 剛好有權限所以能代測；**使用者的「終端機」第一次跑要授權**：
- **螢幕錄製 (Screen Recording)**：只有 `detect.py --grab-coord`、`commands/` 的指令和舊的 `set_gps.sh` 需要。App 的啟動檢查、掃描、剪枝、前往都走 ADB，不需要。
- **自動化 (Automation)**：控制 BlueStacks / Surroga / Terminal。
- **輔助使用 (Accessibility)**：cliclick 點擊/按鍵，只有舊的 `set_gps.sh` 需要。
→ App 只需要**定位／地圖**權限（框選地圖用）。

**✅ 2026-10-09：App 已改為自動簽章 → 權限「問一次就記住」。** `build_app.sh` 會用固定簽章身分（Apple Development / Developer ID / 自簽 `GuguDog Dev`，`CODESIGN_ID` 可覆寫）簽 `.app`；因 Designated Requirement 綁識別碼＋憑證而非 binary 雜湊，**重建後 TCC 仍視為同一 App，不再每次重問**（已驗證重建前後 DR 一致）。細節與自建憑證/清舊條目（`tccutil reset All com.guguDog.findMushroom`）見 `app/README.md`「簽章與權限」。

---

## 6. Mac App 規格（5 個主功能 + 分階段）

使用者要的主功能（詳見 SPEC.md / Claude Doc）：
1. **地圖框選掃描**：地圖上拉矩形 → 掃該範圍。
2. **城市/地區快搜**：內建「城市→座標點」總表，搜城市名掃該範圍。← ✅ 日本、台灣、德國、澳洲。
3. **尺寸篩選**：巨大 / 一般（可複選）。
4. **空位篩選**：「完全沒人打(N=0)」或「≥2 空位(N≤3)」。← ✅ 已做「OCR 讀綠泡泡數字 N」。
5. **自訂座標匯入**：匯入 .txt、命名、重複使用。
6. 自動監控資料夾、結果清單（縮圖+座標）。

**技術架構**：SwiftUI 介面（地圖用 MapKit）+ 底層呼叫既有 `detect.py`(OpenCV) + `winid`/`ocr`(Swift/Vision)。

**分階段**：
- **階段 1（✅ 完成）**：App 骨架 + 選資料夾/城市/匯入座標 + 尺寸&空位篩選 + 跑辨識 + 結果清單 + 自動監控（截圖來源先靠手動或 Surroga）。
- **階段 2（✅ 完成）**：接管 GPS 自動巡座標（取代 Surroga）、地圖框選→自動掃。
- **階段 3（部分完成）**：內建座標表已只留道路 1 km 內的點，也有剪枝；框選範圍還不能只留道路附近，找到時的通知也還沒做。

**掃描速度現實面**：每個座標要「設 GPS→等載入→截圖→辨識」，掃一整座城市很花時間（幾千點×每點約 14 秒，1,000 點約 4 小時）。間距、每點等待秒數要做成可調。

---

## 7. 關鍵連結與檔案架構

- **規格文件（Claude Doc）**：https://claude.ai/code/artifact/fc67c527-202e-44bf-ab52-861ea7390436
  - 下個 session 若要讀/改它，**用 docs 工具（mcp 1a59c906…）或 Artifact read，不要 web-fetch**。文件 node id = `0012679d-6806`、tab id = `4d2284ff-afe8`、session prefix = `m9jg7z1qr07`。
  - 本地也有一份：`SPEC.md`。**2026-12-27 只更新了本地版，線上版還停在 2026-10-06。**

```
macApp_guguDog_findMushroom/
├── HANDOFF.md          ← 本檔
├── SPEC.md             ← 規格（原為 Claude Doc 匯出，2026-12-27 起本地版較新）
├── PHASE2.md           ← ★定位與巡座標的實測心得＋坑（改掃描前必讀）
├── SESSION_COORDINATION.md ← 多個 session 同時改程式時的規則、UI 共用規範
├── docs/
│   ├── STARTUP_CHECK.md    ← 啟動檢查＋掃描途中的畫面判斷
│   ├── BOX_SELECT.md       ← 框選找菇
│   ├── COORD_TABLES.md     ← 座標表格式、產生程式、Region、多選
│   └── RESULTS_LIBRARY.md  ← 結果庫、歷史掃到菇
├── app/                ← ★SwiftUI App（咕咕狗撿菇）；見 app/README.md
│   ├── Package.swift / build_app.sh / Info.plist
│   ├── icon/ + AppIcon.icns   ← App 圖示（原圖 icon_source.webp、轉檔工具 make_icon.swift）
│   ├── UI_STRUCTURE.md        ← 畫面由哪些元件組成
│   ├── DESIGN_DIRECTIONS.md / design/  ← 風格規格、字級色碼、mockup
│   └── Sources/GuguDogMushroom/*.swift
├── engine/             ← ★偵測與自動化；見 engine/README.md
│   ├── detect.py       ← 偵測主程式（需 venv）；--json、人數 N OCR、帽緣模式
│   ├── calibrate.py    ← 每月活動菇校準 → mushroom_profile.json
│   ├── event_mushroom.py / event_mushrooms.json / event_profiles/  ← 活動菇圖鑑，用名稱切換設定
│   ├── loc_setup.sh    ← ★定位一次性設定（建 gps/network/fused 測試供應器；scan/prune 會自動跑）
│   ├── loc_move.sh     ← ★★設定位（ADB cmd location，~14s/點）
│   ├── screen_state.py ← ★看截圖判斷畫面（首頁/步行/地圖/其他、有沒有置中）；樣板在 ui_templates/
│   ├── pikmin_ready.py ← ★啟動檢查；--fix-map 供掃描/剪枝途中把畫面調回地圖
│   ├── tests/          ← 啟動檢查與畫面判斷的測試（37 項，不需要模擬器）
│   ├── scan_coords.sh / scan_filter.py    ← ★完整巡座標迴圈 / 單張篩選（--slot noone/free2/any）
│   ├── prune_coords.sh / prune_filter.py  ← ★座標表剪枝 / 單張判定（寫 .partial，完成才 mv）
│   ├── land_filter.py  ← 排除海上（純標準庫；資料在 reference/geo/）
│   ├── ocr / winid / winbounds（各有 .swift） ← 已編譯；ocr 讀人數，另兩個只有舊工具用
│   ├── set_gps.sh      ← 舊「GPS飛粒菇」設定位法（備援）
│   └── venv/           ← numpy + opencv-python-headless（cv2 5.0.0）
├── eval/               ← 偵測評估集（22 張圖）；改 detect.py / calibrate.py 後要跑
├── mcp_server/         ← 讓 Claude 分析截圖、查歷史、校準、評估
├── commands/           ← 舊的 .command 指令（已由 App 取代，只留在本機、不放進 GitHub；見第 4 節）
└── reference/
    ├── images/         ← 參考圖（GitHub 上只有 App 會用到的 3 張）
    ├── event_samples/  ← 每月活動菇樣本（2026-11、2026-12）
    ├── geo/            ← 陸地資料（排除海上用）
    └── grids/          ← 座標表；結構見 docs/COORD_TABLES.md
        ├── {hokkaido,osaka,kyoto,tokyo}_cities_road1km/   ← 日本各市（132 個）
        ├── taiwan_towns/ , germany_towns/ , australia_towns/  ← 城鎮型（364／99／2,768 個）
        ├── *_pruned/   ← 剪枝後的精簡表（91 張，App 優先採用；⚠️ 見第 1 節 2026-12-26 修正）
        ├── subsets/    ← 試用小子集 taipei_test.txt(24點)/kaohsiung_test.txt(30點)
        └── scripts/    ← 產生座標表的程式（有自己的 .geovenv）
```

> ✅ **venv 已在本機重建**（`engine/venv`，numpy + opencv-python-headless，cv2 5.0.0）。若搬機重建方式見 `engine/README.md`。
> binary（winid/winbounds/ocr）是自包含的、可直接用。

---

## 8. 座標資料與工具（reference/grids/）

> 座標表格式、各資料夾結構、產生程式一覽、`Region` 接法（含框選範圍怎麼接進掃描）整理在 **`docs/COORD_TABLES.md`**。

- 格式：純文字、一行一組 `緯度, 經度`，**統一 3 位小數**，位移單位（間距）預設 **0.008**。
- `taiwan_land_coords.txt`：台灣本島陸地點（0.008，49,788 點，手繪多邊形過濾）。分區掃描請改用 `taiwan_towns/`。
- `hokkaido_land_coords.txt`：北海道陸地點（0.008，136,777 點，用**真實行政邊界 GeoJSON + shapely** 過濾，較準）。
- `hokkaido_grid_coords.txt`：北海道整框（含海，386,250 點）。
- 產生方式：四極（N/S/E/W）定 bounding box → 逐列(緯度北→南)逐欄(經度西→東)以 0.008 鋪點 → 可選陸地過濾。
- 陸地過濾：下載 `https://raw.githubusercontent.com/dataofjapan/land/master/japan.geojson`（都道府縣邊界）+ shapely `contains_xy`。台灣當時用手繪多邊形（沒現成 GeoJSON 時的備案）。

---

## 9. 現況總覽 & 下一個 session 該做什麼

### 已完成（都實測過）
- **App**（`app/`）：框選找菇、大範圍搜尋（日本／台灣／德國／澳洲，可多選）、剪枝、尺寸/空位篩選、結果清單、歷史、前往、座標表匯入、活動菇樣本校準、啟動檢查。
- **偵測引擎 detect.py**：加了 `--json`、`badge_count`（數任何菇徽章=有沒有菇）、修了「人數泡泡只看左邊」的假陽性（改左右兩側）。
- **階段 2 完整巡座標迴圈**（`scan_coords.sh`）：每點 設定位→截圖→辨識→符合存檔、**完全沒菇就刪點**(產出 `kept_coords.txt`)。已接進 App UI（左側「巡座標掃描」）。畫面不對時會自動調回地圖，彈窗則保留座標。
- **快速定位**（2026-10-07，現用）：`loc_setup.sh` + `loc_move.sh`，用 ADB `cmd location`，**放棄飛粒菇**，~14s/點。
- **人數 N 的 OCR +「≥2空位」篩選**（2026-10-07）：`detect.py` `people_bubble()`+`read_bubble_number()` 讀綠泡泡數字；`analyze` 附 `people`/`free`；`scan_filter.py --slot free2`；App twoPlus 用真 N。見本檔第 3 節第6點與上面 2026-10-07 進度。

### 怎麼跑（給下個 session 驗證/示範用）
```bash
# 0) 前置：打開虛擬手機和 Pikmin，並把地圖調成縮到最小、置中（3D 步行視角會被擋下來，不能掃）
engine/venv/bin/python engine/pikmin_ready.py --open
engine/loc_setup.sh                                   # 只有單獨用 loc_move 時才要先跑（scan_coords 會自動跑）
engine/loc_move.sh 25.033 121.565                     # 測單點設定位（人物應移到台北101）
engine/scan_coords.sh reference/grids/subsets/kaohsiung_test.txt --both --slot noone --limit 5
engine/scan_coords.sh reference/grids/taiwan_land_coords.txt --both --slot free2 --limit 100  # ≥2空位
# 或開 App：cd app && ./build_app.sh && open GuguDogMushroom.app
```

### 建議的下一步（挑一個）
0. **處理修正前的 91 張精簡表**：台北中山、中正、北投目前掃不到任何點。可移走（改讀原始表）或重剪，見第 1 節 2026-12-26 修正。
1. ~~**調快 loc_move 的等待**~~（2026-10-13 已改）：`loc_move.sh` 改為**純等待版**——只用 ADB 設座標後**留在 Pikmin 內等它自己輪詢更新**，**不回桌面、不背景→前景 toggle、不搶 macOS 焦點**（可邊掃邊做別的事）。關鍵：收斂需 **≥9 秒**（t=6s 會延遲一拍漏點，逐秒實測；之前誤以為純等待不可靠是因為只等 3~4s 太短），故等待下限鎖 10s、預設 11s，~14s/點。5 連點全對 ground truth。（toggle 版約 12s/點，但備份檔已不存在，要用得重寫。）詳見 PHASE2.md「1.5 快速定位」與記憶 loc-move-toggle-mechanism。2026-12-26 起等待期間每 2 秒重送一次座標（原因見第 1 節的 2026-12-26 修正），總時間不變。
2. **收集更多 N=1~3 的樣本**：11 月已驗證 N=2 讀得對，但樣本很少；12 月奇異蘑菇的 N=1~3 還沒驗證。等掃到「有人打但還有空位」的菇再核對。
3. **App 體驗**：斷點續掃（`scan_coords.sh --start` 已支援，App 還沒有介面）、活動菇切換選單、找到時通知、自動關彈窗。
4. **偵測**：夜間地圖漏抓「有人打」的菇、`nov_03` 漏 2 顆（見 `eval/REPORT.md`）。

### free2 掃描實測（2026-10-07）
- 跑 `scan_coords.sh taiwan_land_coords.txt --both --slot free2 --limit 100`，掃到第 34 點手動停。
- 端到端在實機正常運作（loc_move→截圖→scan_filter(free2)→存檔）。撈到 4 顆符合「≥2空位」的菇
  （25.282,121.563 / 25.266,121.515 / 25.258,121.515 / 25.258,121.523），但**都是「完全沒人打(free=5)」**——
  台灣北海岸這區人少、菇沒人打；free2 涵蓋 free≥2 故正確納入。熱門區(如高雄美麗島)則幾乎都滿人(N≥5)、free2 全排除。
  → 「有人打但還有空位(N=1~3)」的中間樣本這批剛好沒遇到。

### 座標表預掃剪枝（2026-10-07，為掃描效率預先剔除無用座標）
- 新工具 `engine/prune_coords.sh <coords.txt>` + `engine/prune_filter.py`：巡一遍座標，把「不值得掃」的點剔除、產出精簡表（預設 `<coords>_pruned.txt`），正式掃描改跑精簡表。
- **剔除規則（符合任一就刪）**：
  1. 畫面內**萬聖節活動菇數 == 0**（沒菇）。⚠️用 `analyze` 的 mushrooms 數判，**不用 badge_count**——badge_count 會把地圖紅色紋理誤算成徽章(實測空地豬槽潭也回 3)。
  2. **活動菇 >=3 且 滿人菇 >=3**（熱門爆滿）。滿人 = 有人打且(N>=5 **或 N 讀不出**)；「讀不出算滿人」是使用者選的積極剪枝(熱門區高人數常讀不出)。
- **保留**：有可打空間的點；以及**定位/截圖失敗、非地圖(彈窗/載入中)等不確定情況一律保留**（寧可多掃不要誤刪）。
- 門檻常數在 `prune_filter.py` 最上面：`MIN_MUSH_CROWDED=3 / MIN_FULL_CROWDED=3 / FULL_N=5`。
- 實測判定正確：豬槽潭空地→PRUNE empty；高雄美麗島(5菇全滿)→PRUNE crowded 5/5；1菇4人/3菇沒人打/2菇1人→KEEP。
- **半成品保護**：`prune_coords.sh` 寫到 `<out>.partial`、整份跑完才 `mv` 成正式 pruned 檔 → App/掃描在剪枝途中只會看到原版，不會誤用不完整的精簡表。
- ⚠️ **剪枝本身也要逐點巡座標(~12-15s/點)**，跟掃描一樣慢；價值在精簡表可**重複用**。「沒菇」剔除較穩定(活動期間位置固定可長期用)；「熱門」有時效(人數會變)，精簡表別放太久。用法 `prune_coords.sh <coords> [--wait N] [--out FILE] [--start N] [--limit N]`。
- **剪枝進度**：目前共 91 張精簡表：日本 18、台灣 12、德國 29、澳洲 32。以下是 2026-10-07 第一批（⚠️ 都是修正前剪的）：
  - 北海道：砂川市 134→53、歌志內市 96→17、室蘭市 137→80（室蘭觸發熱門刪3）
  - 大阪府：豊中市 57→42（熱門3）、阪南市 56→34、貝塚市 64→43（熱門3）、交野市 41→29
  - 京都府：八幡市 40→25（熱門1）、宇治市 107→57
  - 東京都：三鷹市 25→15、品川區 33→19（**熱門9**）、府中市 42→27（熱門2）、文京區 17→9（**熱門7**）、板橋區 50→33（熱門5）
  - 觀察：**東京都心(品川/文京)熱門爆滿點特別多**(規則2大量觸發)；鄉下多半只觸發規則1沒菇刪(約刪 50~80%)。pruned 檔在各 `*_road1km_pruned/`，App 按↻即顯示已精簡。
  - **未完成**：大阪 堺市(手動停在52/239，半成品保護→只留.partial無正式檔，需重跑整市)、大阪市/富田林市/東大阪市(未跑)。

### App 三層分類「選範圍」+ GPX 匯出（2026-10-07）
- **App 選範圍改成三層分類**：國家(日本/測試) → 大地區(北海道/大阪府/京都府/東京都/台灣) → 小地區(各市)。
  - 新增大地區只要在 `RegionCatalog.bigRegionMap` 加一行(前綴→國家/大地區名)，對應 `reference/grids/<前綴>_cities_road1km[_pruned]/`。日本用這個結構（hokkaido/osaka/kyoto/tokyo）；台灣、德國、澳洲用城鎮型結構（見下一節）。
  - 不再硬編碼座標：`RegionCatalog.load(gridsDir:)` **掃描 `reference/grids/*_cities_road1km[_pruned]/`** 動態建表（開 App 時 `bootstrap()` 掃一次；搜尋框旁「↻」鈕可手動重掃）。
  - 每市有剪枝版(`*_pruned/同名`)就**優先採用並標「已精簡」綠勾**、點數顯示精簡後值；否則用原版。剪枝完按↻(或重開App)就刷新。
  - gridsDir = engineDir 上一層 + `/reference/grids`。`Region` 改帶 `country/bigRegion/filePath/count/pruned`，座標用 `loadCoords()` 從檔案讀（測試子集仍用 inlineCoords）。檔名慣例 `<代碼>_<市名>_<拼音>.txt`。
  - 實測：載入 70 個地區(北海道35+大阪33+測試2)，搜尋「砂川/sunagawa」命中砂川市·北海道·已精簡。
- **國家旁顯示當地時間**（2026-10-07）：選範圍每個「國家」header 旁顯示該時區的當地日期時間（Timer 每30s更新）。時區綁國家：內建 `AppState.builtinCountryTZ`（日本 GMT+9、測試 GMT+8），匯入的國家時區存在各 CoordTable。grids 國家(日本)排在測試子集前面。
- **匯入升級**（2026-10-07）：「我的座標表」匯入 .txt 時先彈 sheet 問「國家(最高分類) + 地區名 + 時區(GMT−12~+14)」，`CoordTable` 加 `country`/`tzOffset` 欄位(向後相容舊存檔)，匯入後併入三層分類(國家→同名大地區→地區)、並用該時區顯示國家時間。
  - ⚠️ **sheet 時序坑**：`NSOpenPanel.runModal()` 同步關閉後**立刻**改 sheet 的 `@State` 會導致 sheet 不呈現 → 要 `DispatchQueue.main.async { showSheet = true }` 延到下一個 runloop。
  - **座標格式檢查**（`AppState.cleanCoords`，常數 `DECIMALS=7`）：① 每行須為有效座標(2個數字、lat∈[-90,90]、lon∈[-180,180])否則當「非座標」略過；② 小數**未滿7位補0到7位**(字串處理避免浮點誤差，例 `43.555`→`43.5550000`、負數也對)；③ 小數**超過7位的那行不匯入**並寫 console。清理後寫**副本**到 `~/Library/Application Support/GuguDogMushroom/imported/<國家>_<原檔名>`(**原檔不動**)，`CoordTable.path` 指向副本。匯入後 log 報告「有效N點(補0M點，略過K行)」+逐行列出被略過的行與原因。實測測試檔(5有效/3補0/4略過)結果正確。
- **GPX 匯出**：`reference/grids/scripts/make_gpx.py <out.gpx> <目錄或.txt...>` 把座標表合成單一 **waypoint GPX**（`<wpt>`，只讀不改原表）。已產 `reference/grids/osaka_fu_road1km.gpx`（大阪府 33 市 2461 點）供「GPS 工具自動巡航」加速法用。北海道版：`make_gpx.py hokkaido_road1km.gpx hokkaido_cities_road1km`。

### 澳洲/德國城鎮座標表 + 南半球修正（2026-10-08）
- **城鎮型座標表**：`reference/grids/australia_towns/`（東澳 26 城市、2,768 城鎮、74,277 點）、`germany_towns/`（科隆 85 城區 + 海德堡 14 城區、1,022 點）。原本多 13 個地方，2026-10-09 因剪成 0 點而移除（見下）。結構 `<國家資料夾>/<城市子資料夾>/<代碼>_<城鎮>.txt`，清單 `_catalog.tsv`（region_dir、region_name、tz、file、town、points）。
  - App 由 `RegionCatalog.townCountryMap` + `loadTowns()` 讀入三層：國家 → 城市 → 城鎮；城市旁顯示各自當地時間（`Region.timeZoneID`，IANA，含夏令時間；德國用 `AppState.builtinCountryTZID`）。城鎮型大地區預設收合。
  - **「整區」按鈕**（大地區標題列右側）：把該城市所有城鎮的座標串成一個範圍（`AppState.selectBigRegion`），巡座標掃描一次跑完。
  - 澳洲篩選規則：首府+人口≥5萬都市區的 LGA（排除大雪梨/大墨爾本、西澳、北領地）→ 道路 1 km 內 → 每個城鎮點數 ≤200 且人口 ≥100。產生流程見 `reference/grids/scripts/`：`make_au_lga_grids.py` → `extract_roads.py` + `road_filter.py` → `make_au_localities.py`（第 4 參數輸出點對照）→ `make_au_towns.py`。德國：`make_de_city_grids.py` → `road_filter.py` → `make_de_towns.py`。
- **南半球負座標修正**：`scan_coords.sh`/`prune_coords.sh` 讀座標、`loc_move.sh`/`set_gps.sh` 驗 fused 位置的 grep 原本不認負號（澳洲會被丟到北半球、且每點判定定位失敗）→ 已改 `-?`。App 的進度/結果檔名解析 regex 也改支援負數。
- **App 結果清單 bug**：scan_coords 把進度和結果印在同一行，App 原本用 `hasPrefix("✅")` 判斷符合 → 永遠不成立、右側清單不會出現掃到的菇 → 改 `contains("✅")`。
- **步行視角誤判**：Pikmin 偶爾跳回 3D 步行視角，花多的市區（如布里斯本 CBD）會被判「非地圖」。`scan_coords.sh` 遇到「非地圖」會點底部「地圖」鈕（Android 591,1810，可用 `PIKMIN_MAP_TAP` 覆寫）切回鳥瞰後重截一次。（2026-12-26 起 9:16 解析度改由 `screen_state.py` 判斷畫面，這個做法只留給其他解析度；點擊位置改為自動換算。）
- **App 內剪枝**（2026-10-08）：「大範圍搜尋」分頁新增「座標剪枝（預掃精簡）」區塊。小地區右邊 ✂︎ 加入清單，或「加入已選範圍」（選「整區」時整個城市一起加）→「開始剪枝」依序跑 `engine/prune_coords.sh`，每剪完一個就寫出精簡表、重載清單（綠勾）。
  - 一律從原始座標檔重剪（`Region.sourcePath`），輸出到 `Region.prunePath`：日本 `<前綴>_cities_road1km_pruned/`、城鎮 `<資料夾>_pruned/<城市子資料夾>/`、匯入表 `<匯入目錄>/pruned/`。中途停止丟掉 `.partial`，已剪完的保留。
  - 剪枝和巡座標掃描互斥（BlueStacks 一次一件事）。邏輯在 `AppState+Prune.swift`、執行器 `PruneEngine.swift`。`prune_coords.sh` 遇「非地圖」也會切回鳥瞰重截。
- **清掉 0 點的地方**（2026-10-09）：剪完變 0 點的地方要整個移除，**不能只刪精簡表**（App 會退回讀原始表、整個城鎮又冒出來）。用 `reference/grids/scripts/remove_empty_pruned.py <grids> [--dry-run]`：精簡表 + 原始表移到 `~/.Trash/gugudog_0點地方_<時間>/`、從 `_catalog.tsv` 刪列；偵測到有剪枝寫入這個資料夾時不動。2026-10-09 已清掉 13 個（布里斯本 6、陽光海岸 5、圖文巴 1、海德堡 Bahnstadt）。
  - ⚠️ 這 13 個也是用修正前的剪枝判斷的，可能其實有菇。垃圾桶清掉後仍可重產：Bahnstadt 的 2 點（49.403,8.668、49.403,8.676）還在 `germany_cities_road1km/`；澳洲要重跑 `make_au_localities.py` → `make_au_towns.py`（需重新下載 ABS 資料）。
- **選範圍多選模型**（2026-10-11，TYPE_COLOR_SPEC §6 的模型層）：`AppState+Selection.swift`，勾選集合 + 聯集範圍（掃描時依清單順序串接、去重），舊單選/整區 API 保留；細節見 `docs/COORD_TABLES.md` 第 3 節。勾選框 UI 由「APP UI 修正」session 接。實測 19 項邏輯測試通過；全選澳洲 2,768 區後每次勾選約 6 ms。
- 實測（2026-10-08）：海德堡 Altstadt 5 點（定位正確、找到 1 顆沒人打的一般菇）；布里斯本 City 3 點（fused 回報 -27.477,153.028 正確、切回鳥瞰後 3 點都判讀成地圖）。

### ⚠️ 讀程式前必看
- **`PHASE2.md` 的「## 1.5 快速定位」** = 現用定位法的完整流程 + 所有坑（fused 供應器、--accuracy 1、等待期間要重送、地圖沒置中就不會跟著走）。這是最容易重新踩坑的地方。
- detect.py 偵測門檻/邏輯在 `HANDOFF.md 第 3 節`（別重新推導，尤其圓度 0.68、人數左右兩側）。

### 待使用者提供（仍缺）
- 11 月活動菇的名稱（圖鑑裡留空，不要猜）；2～9 月的活動菇樣本（每月一次，校準後可年年沿用）。
- （可選）N=1~3 的「有人打但還有空位」截圖，用來再驗證 OCR 數字準度。
- 模擬定位可能違反 Pikmin Bloom 的服務條款，帳號有被停權的風險。
