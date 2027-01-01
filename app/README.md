# app/ — 咕咕狗撿菇（GuguDogMushroom）SwiftUI Mac App

選範圍（地圖框選，或日本／台灣／德國／澳洲的地區清單）→ 自動在虛擬手機的皮克敏裡逐點掃描 → 列出可以打的當月活動菇。也能分析現有截圖。
底層沿用 `engine/`（ADB + OpenCV + Vision）。詳見專案根目錄 `HANDOFF.md`、`SPEC.md`；畫面組成見 `UI_STRUCTURE.md`。

## 需求
- macOS 13+（開發機已是 macOS 26 / Swift 6.2）。
- `swiftc`（Xcode Command Line Tools）。
- `engine/venv`（detect.py 需 OpenCV）。沒有的話先建：
  ```bash
  cd ../engine
  python3 -m venv venv
  ./venv/bin/python -m pip install numpy opencv-python-headless
  ```

## 建置與執行
```bash
cd app
./build_app.sh            # = swift build -c release + 打包成 GuguDogMushroom.app
open GuguDogMushroom.app
```
開發期也可直接：
```bash
swift build && swift run    # 或 open Package.swift 用 Xcode 開
```

## 簽章與權限（問一次就好）

`build_app.sh` 會**自動用一個固定的簽章身分**幫 `.app` 簽章（優先採用 Keychain 裡的 Apple Development / Developer ID / 自簽 `GuguDog Dev`；可用 `CODESIGN_ID="名稱或SHA-1" ./build_app.sh` 覆寫）。

- **為什麼重要**：未簽章的 App 每次重建 binary 雜湊就變，macOS TCC 會把它當成**全新 App** → 每次都要重授權，而且「螢幕錄製 / 定位」清單會累積一堆看起來一樣的條目、分不清要授權哪個。
- **用固定憑證簽章後**：App 的 Designated Requirement 綁「識別碼＋憑證」而非雜湊 → **重建也不變**，所以**權限授權一次就永久記住**（同一憑證簽的重建都算同一個 App）。已實測驗證：重建前後 DR 完全一致。
- 本 App 會用到的權限：**定位/地圖**（MapKit 框選地圖）。掃描、剪枝、前往、啟動檢查都透過 ADB，**不需要螢幕錄製或輔助使用**。
- Keychain 沒有任何可用身分時：用「鑰匙圈存取 → 憑證小幫手 → 建立憑證」自建一個（名稱 `GuguDog Dev`、身分類型「自我簽署根」、憑證類型「程式碼簽署 Code Signing」），之後 `build_app.sh` 會自動採用。
- 要清掉之前累積的舊權限條目（讓清單乾淨）：`tccutil reset All com.guguDog.findMushroom`，再開一次 App 重新授權一次即可。

## 介面模式（頂端切換）
視窗頂端用 segmented control 切換兩種模式（`AppMode`，預設且每次啟動都停在「框選找菇」）：
- **框選找菇**（default）：MapKit 地圖拉矩形框選 → 產生座標表（中心往外・順時針・間距依密度，預設 0.006）→ 可選「只留陸地（排除海上）」→ 直接巡座標掃描。✅ **已實作**（見 `../docs/BOX_SELECT.md`）。
- **大範圍搜尋**：城市/地區清單「選範圍」+「我的座標表」匯入 +「巡座標掃描」（階段 2 的完整巡座標流程）。
- 共用（兩模式都在）：啟動檢查狀態列、尺寸/空位篩選、截圖資料夾分析（掃描現有截圖 + 自動監控）、活動菇樣本。

## 視覺風格（C 塗鴉本，已套入 2026-10-11）
- **C 塗鴉本皮已套入** ContentView/MapSelectView/HistoryView。做法＝低 churn 全域樣式：新檔 `Sources/GuguDogMushroom/SketchSkin.swift`，各畫面根部掛 `.sketchSkin()`（紙底＋筆記本點陣＋手繪框卡片＋靛藍字＋珊瑚 tint）；sheet 另掛並傳 `bg:`（如 `readingBg #F7F2E6`）。
- 關鍵元件（都在 `SketchSkin.swift`）：`RoughRoundedRect`(手繪框 Shape，取代網頁 rough.js)、`SketchGroupBoxStyle`、`SketchSegmented`(頂端自訂分段)、`SketchCheckToggleStyle`/`SketchRadioRow`/`SketchCheckBox`(三態)/`SketchStepper`/`SketchProgressStyle`、`NotebookBackground`(點陣)。徽章/狀態用 `ThemedComponents.swift` 的 `ThemedBadge`/`StatusChip`。
- 色票/字級/底紋/多選規格見 `design/TYPE_COLOR_SPEC.md`（UX 維護，§1~§6）；token 地基 `Theme.swift`。A 田野圖鑑留備案。
- ⚠️ **介面裡的 mascot 小狗待使用者（設計師）自己畫**，App 內未放佔位。（App 圖示已於 2026-12-26 換成使用者提供的狗狗特寫。）⚠️ SwiftUI `List` 要 `.scrollContentBackground(.hidden)`+`.listRowBackground(readingBg)` 才吃得到象牙白底（歷史清單踩過）。
- **字級下限 11pt**（2026-10-10 使用者指定）：全 App 最小字一律 ≥11pt。macOS 上 `.caption`/`.caption2` 都是 10pt，已全改 `.system(size: 11)`；新增 UI 時沿用此下限、別用回 `.caption`。（10pt 只剩打勾等圖示。）
- **標題 15pt**（2026-10-10 使用者指定）：各種標題統一 15pt semibold — 頁面/視窗標題（原 `.headline`）與所有 `GroupBox` 區塊標題。GroupBox 改用 `GroupBox(label: Text("…").font(.system(size: 15, weight: .semibold))) { … }`（外框由 `SketchGroupBoxStyle` 統一畫）；新增 GroupBox 請沿用此寫法，別用 `GroupBox("字串")`。

## 目前功能
- **啟動檢查**（`StartupCheckBar.swift`）：打開 App 就確認模擬器、虛擬手機，並把皮克敏地圖調成縮到最小、置中、朝北。視窗最上方顯示結果，有「重新檢查」和「開啟 虛擬手機 和皮克敏」鈕。見 `../docs/STARTUP_CHECK.md`。
- **截圖資料夾**：選資料夾、在 Finder 開啟。
- **尺寸篩選**：巨大 / 一般（可複選）。
- **空位篩選**：沒人打(N=0) / ≥2空位(N≤3) / 全部。
  - ✅「≥2空位」已實作：`detect.py` 用 Vision OCR 讀綠泡泡人數 N → `free = 5 − N`，App 篩 `free ≥ 2`。
- **掃描現有截圖**：跑 `detect.py --json`，解析後顯示結果（符合的複製進 App 結果庫、原圖搬進 `processed/`）。
- **自動監控**：資料夾有新截圖 → 1.5s 防抖後自動掃；掃過的原圖搬進 `processed/` 子夾（避免重複掃到舊截圖），符合的累積進清單。
- **結果清單**：縮圖（點開檔）、座標＋複製鈕＋**「前往」鈕**、尺寸徽章、空位狀態。標題尾端「全部清除」鈕把清單內截圖移到結果庫垃圾桶（`~/Pictures/咕咕狗撿菇/.trash/`，App 關閉時刪除、下次啟動清殘留）並清空清單；不碰 `history.json`。標題列「🕐 歷史」鈕開啟**歷史掃到菇頁面**（見下）。
  - **「前往」鈕**：點了把該列座標透過 ADB 傳到虛擬手機、移動定位（底層 `engine/loc_move.sh`，約 12 秒；若測試供應器被收回會自動 `loc_setup` 重建重試）。進行中顯示 spinner，巡座標掃描/剪枝進行中時停用。需 ADB、虛擬手機+Pikmin 開著。邏輯在 `AppState+GoTo.swift`。
- **歷史掃到菇頁面**（`HistoryView.swift`，sheet）：瀏覽 `history.json` 累積的所有符合紀錄（縮圖/座標+複製+**前往**/尺寸/空位/來源·模式·時間）、複選（含全選）→「刪除選取」「全部清除」（二次確認、連圖片刪）或「存成新座標表／加進現有座標表」。每列座標旁也有「前往」鈕（同結果清單）。資料層早已備好（見 `../docs/RESULTS_LIBRARY.md`）。
- **選範圍（三層分類，可多選）**：國家(日本/台灣/德國/澳洲/測試) → 大地區(北海道、臺北市、Brisbane…) → 小地區。內建 3,365 個（含 2 個測試子集），從 `reference/grids/` 動態載入；有剪枝版就優先採用並標「已精簡」綠勾；搜尋框旁「↻」可重掃刷新。國家或城市旁顯示當地時間。
  - 勾大地區＝勾它底下全部；底部顯示「已選 N 區 · M 點」，掃描時依清單順序串接並去除重複。邏輯在 `AppState+Selection.swift`。
- **座標剪枝**（`AppState+Prune.swift`、`PruneEngine.swift`）：先把沒菇和爆滿的點從座標表剔除，產出精簡表。從小地區的 ✂︎ 或「加入已選範圍」加入清單。
  - ⚠️ 2026-10 剪的 91 張精簡表是修正誤刪問題之前做的，台北中山、中正、北投三區目前是 0 點。見 `../HANDOFF.md` 第 1 節。
- **我的座標表**：匯入 `.txt` 時先問「國家(最高分類) + 地區名 + 時區」，會做座標格式檢查(非座標略過、小數未滿7位補0、超過7位略過並寫 console)，清理後存副本(原檔不動)，併入選範圍三層分類。
- **活動菇樣本**（`EventSamples.swift` + `EventSampleView.swift`，2026-11-02）：Pikmin 每月活動菇長相會換，`detect.py` 的色域/尺寸要跟著當月調整。此區塊按「管理活動菇樣本…」開 sheet，可**直接上傳當月截圖**；sheet 裡逐欄標明要上傳怎樣狀態的菇（**尺寸 巨大/一般、人數/沒人打 N=0、有人打**），並顯示上次活動的參考縮圖。上傳的圖複製到 `reference/event_samples/<YYYY-MM>/<slot>.<ext>` 並寫 `manifest.json`。
  - **一鍵自動校準**：sheet 底部「用樣本重新校準偵測」→ 跑 `engine/calibrate.py`，從樣本自動學出這個月活動菇的帽色域與尺寸門檻、寫成 `engine/mushroom_profile.json`，`detect.py` 下次偵測就自動套用。**每月換菇只要重新上傳＋按一下，不用改程式、不用找 AI。** 旁邊「目前偵測：<月份>」顯示生效中的設定；沒有 profile 時 detect 用萬聖節橘預設（向後相容）。邏輯在 `CalibrateEngine`（`EventSamples.swift`）。
  - ⚠️ 這顆按鈕會**直接覆蓋使用中的設定**，不備份、也不收進圖鑑。活動菇每年同樣 12 種，已校準過的月份請改用圖鑑切換（目前沒有介面）：`engine/venv/bin/python engine/event_mushroom.py 奇異蘑菇`。
- **引擎設定**（2027-01-01 起平常隱藏，把 `AppState.showEngineSettings` 改成 `true` 再打包就會出現）：顯示 venv/detect.py 是否就緒、可變更 engine 資料夾路徑。

## 巡座標掃描（階段 2，已整合進 UI）
- 左側「巡座標掃描」區塊：選好「選範圍」的城市/地區 → 設每點等待秒數 → 按「開始巡座標掃描」。等待秒數可選 10～20、預設 10（引擎最少等 10 秒；以前存的 3～9 會自動變成 10）。加上截圖和辨識，每點約「等待秒數＋4 秒」。
- 底層跑 `../engine/scan_coords.sh`：每點 loc_move（ADB 設位置）→ ADB 截圖 → 確認畫面是置中的地圖 → 辨識 → 符合**即時出現在右側清單**；完全沒菇的點會自動刪(不寫入 kept_coords.txt)。
- 進度/停止、刪點數都在 UI 顯示。符合截圖 + `kept_coords.txt` 存到 **App 結果庫** `~/Pictures/咕咕狗撿菇/scan_<region>_<時間>/`（不再寫進使用者的截圖資料夾；見 `../docs/RESULTS_LIBRARY.md`）。
- **畫面不對時**：步行、首頁、沒置中會自動調回地圖再掃；有彈窗時不亂點，該座標保留並在最後提醒。
- **前置**：虛擬手機 + Pikmin 開著；地圖由啟動檢查調好，不用手動切。細節見 `../PHASE2.md`、`../docs/STARTUP_CHECK.md`。

## 尚未做（階段 2+）
- 遊戲彈窗自動關閉（目前只提醒，不點）。
- 斷點續掃的介面（`scan_coords.sh --start` 已支援）、活動菇切換選單、找到時通知。

## 檔案
```
app/
├── Package.swift
├── Info.plist              ← .app bundle 用（含顯示名「咕咕狗撿菇」）
├── build_app.sh            ← 編譯 + 打包成 .app
├── AppIcon.icns            ← App 圖示（由 icon/ 產生）
├── icon/                   ← 圖示原圖 icon_source.webp + 轉檔工具 make_icon.swift（換圖步驟寫在檔案開頭）
└── Sources/GuguDogMushroom/
    ├── GuguDogMushroomApp.swift   ← @main App 進入點
    ├── Models.swift               ← 篩選列舉 + detect.py --json 解析結構 + 結果列
    ├── DetectEngine.swift         ← 以 Process 呼叫 venv python detect.py --json
    ├── FolderMonitor.swift        ← DispatchSource 資料夾監看（自動監控）
    ├── AppState.swift             ← 狀態、篩選邏輯、掃描流程、座標表
    ├── AppState+Selection.swift   ← 選範圍多選
    ├── AppState+Results.swift     ← 結果清單「全部清除」
    ├── AppState+Prune.swift / PruneEngine.swift ← 座標剪枝
    ├── ScanLoopEngine.swift       ← 執行 scan_coords.sh 並即時讀輸出
    ├── BuiltinRegions.swift       ← Region、從 reference/grids 載入地區清單
    ├── EventSamples.swift / EventSampleView.swift ← 活動菇樣本＋校準
    ├── SketchSkin.swift           ← C 塗鴉本皮（全域樣式與自訂元件）
    ├── Theme.swift / ThemedComponents.swift ← 色票與共用元件
    ├── ScreenshotLocator.swift    ← 找系統截圖資料夾
    ├── ContentView.swift          ← 左控制面板 / 右結果清單 + log
    ├── MapSelectView.swift        ← ★框選找菇：MKMapView 地圖 + 拖曳框選 + 座標表 + 掃描接點
    ├── BoxGrid.swift              ← ★框選座標演算法（中心往外・順時針螺旋）+ 密度 ScanDensity
    ├── AppState+MapSelect.swift   ← ★框選座標 → Region → selectedRegion 的 glue
    ├── LandFilter.swift           ← ★排除海上（呼叫 engine/land_filter.py）
    ├── ResultsLibrary.swift       ← ★App 結果庫位置 + HistoryRecord/HistoryStore（歷史掃到菇持久化）
    ├── AppState+History.swift     ← ★靜態掃描存庫/搬 processed/、歷史座標→座標表匯出 helper
    ├── HistoryView.swift          ← ★歷史掃到菇頁面（sheet：瀏覽/複選/刪除/存成座標表）
    ├── StartupCheck.swift         ← ★啟動檢查：執行 engine/pikmin_ready.py 並解析結果
    ├── AppState+StartupCheck.swift← ★啟動檢查流程＋檢查中的動作排隊（設計見 docs/STARTUP_CHECK.md）
    ├── StartupCheckBar.swift      ← ★視窗最上方的狀態列
    └── AppState+GoTo.swift        ← ★「前往」鈕：座標→ADB(loc_move.sh)位移，失敗自動 loc_setup 重試
```

## detect.py 的 --json 介面（App 與引擎的合約）
`detect.py <資料夾> --json` → stdout 印一個 JSON：
```json
{
  "folder": "...",
  "results": [
    {"file":"/path/a.webp","status":"map","reason":"",
     "mushrooms":[{"size":"normal","attacked":false,"people":0,"free":5,"people_white":0,
                   "cap_area":7725,"x":423,"y":843,"r":16}],"badges":3},
    {"file":"/path/b.png","status":"nomap","reason":"非地圖","mushrooms":[],"badges":0}
  ]
}
```
- `status`：`map` / `nomap`（非地圖）/ `skip`（讀取失敗或太小）。
- `mushrooms`：所有當月活動菇（與尺寸篩選無關，App 端自己過濾）。座標和面積以圖寬 1080 計。
- `attacked`：有沒有人打。`people`：人數 N；`free`：空位（5 − N）。有人打但數字讀不出時，兩者都是 `null`。
- `people_white`：泡泡內白字量（內部判據）。`badges`：畫面上紅色徽章數。
- `--json` 只分析、不複製檔案、不操作虛擬手機/Surroga（與舊 `.command` 流程互不影響）。
