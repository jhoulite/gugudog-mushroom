# 結果庫 & 歷史掃到菇（Results Library / History）

> 2026-10-09 實作，歷史頁面 2026-10-10 完成；最後更新 2026-12-27。解決「掃描會污染使用者截圖資料夾、且會重複掃到舊截圖」。
> 相關：`app/Sources/GuguDogMushroom/ResultsLibrary.swift`、`AppState+History.swift`、`AppState.swift`（`scan()` / `startCoordScan()` / `handleLoopLine()`）、`engine/scan_coords.sh`。

## 1. 要解決的問題

App 用截圖找菇，原本有兩個副作用：

1. **污染個人截圖資料夾**：巡座標掃描把「符合截圖」存進 `~/Pictures/Screenshots/scan_<範圍>_<時間>/`，一堆 `scan_*` 資料夾累積在使用者自己的截圖資料夾裡、不會自動清。
2. **重複掃舊圖**：「掃描現有截圖／自動監控」每次把整個資料夾重掃一遍（含上次已判定有菇的），清單重複洗版、重複運算。

## 2. 解法一句話

**App 不把任何東西寫進使用者的截圖資料夾；所有輸出都進 App 專屬「結果庫」，而且掃描有記憶。**

## 3. 結果庫位置與結構（`ResultsLibrary`）

```
~/Pictures/咕咕狗撿菇/                 ← ResultsLibrary.root（和使用者的 ~/Pictures/Screenshots 徹底分開）
├─ history.json                      ← 歷史索引（HistoryStore 讀寫；「歷史掃到菇」頁面的資料來源）
├─ scan_<範圍>_<時間>/               ← 巡座標掃描每次一個子夾（符合截圖 <lat>_<lon>.png + kept_coords.txt）
├─ static_<時間>/                    ← 「掃描現有截圖」每批符合截圖的副本
└─ .trash/                           ← 結果清單「全部清除」暫存（App 關閉/下次啟動時整個刪除；見下）
```

> **「全部清除」→垃圾桶（2026-10-10）**：右側「掃描結果」標題尾端的「全部清除」鈕 → `AppState.clearResults()`（`AppState+Results.swift`）把清單內截圖移到 `ResultsLibrary.trashDir`（`.trash/`，檔名碰撞加 `_1`）、`results`/`scannedCount` 歸零；垃圾桶由 `ResultsLibrary.emptyTrash()` 在 `AppDelegate.applicationWillTerminate`（關閉）與 `applicationDidFinishLaunching`（啟動清殘留）刪除。**只動結果清單，不碰 `history.json`。**

- 位置集中在 `ResultsLibrary.root` 一處，未來要讓使用者自訂只改這裡。
- `ResultsLibrary.newRunDir(prefix:)` 建每次掃描的子夾；`sanitize()` 把 `region.id`（可能含 `/ : 中文`）清成安全資料夾名。
- `engine/scan_coords.sh` 的 `--outdir` 預設也改成 `~/Pictures/咕咕狗撿菇/scan_<時間>`（CLI 直接跑也不污染）。App 一律明確帶 `--outdir`。

## 4. 兩條掃描流程現在的行為

### ① 巡座標掃描（框選找菇 / 大範圍搜尋 → `scan_coords.sh`）
- 每點即時截圖存**暫存檔**（`mktemp`），**沒菇/不符的用完即刪**。所以事後沒辦法回頭檢查被判定沒菇的畫面。
- `kept_coords.txt` 是「還值得掃」的座標：只有確定沒菇的點會被拿掉，畫面不對、定位或截圖失敗的都保留。
- 「符合」的存進**結果庫的 run 子夾**（不再是 `~/Pictures/Screenshots`）。
- `AppState.handleLoopLine()` 解析到 `✅ … 存 <lat>_<lon>.png` 時，除了更新右側清單，**另寫一筆 `HistoryRecord` 進 `history`**。

### ② 掃描現有截圖 + 自動監控（`AppState.scan()` → `DetectEngine.analyze`）
每次掃描（`AppState.scan()`）：
1. `detect.py --json` 掃資料夾**頂層**（非遞迴）。頂層沒圖（都整理走了）→ 靜默返回，不洗版。
2. 符合篩選的 → `recordStaticMatches()`：**複製**進結果庫 `static_<時間>/` + 各寫一筆 `HistoryRecord`；回傳「指向庫內副本」的結果列（原圖稍後會被搬走，清單要用副本才開得起來）。
3. `mergeResults()`：把新符合**累積**進右側清單（依 id 去重，不洗掉先前找到的）。
4. `moveProcessed()`：把這批**掃過的原圖全部搬進 `<資料夾>/processed/`**。
   - 這同時是**去重記憶**：下次掃描頂層只剩新截圖，舊的在 `processed/` 子夾、`detect.py` 非遞迴不會再掃到。
   - 原圖是「搬」不是「刪」，使用者的截圖都還在 `processed/`；符合的另有一份複本在結果庫。

> ⚠️ 搬檔會讓資料夾監看觸發一次 rescan，但那次頂層已空 → 步驟 1 靜默返回，1.5s 防抖下只是一次無害空掃。

## 5. 資料模型與 API

### `HistoryRecord`（`ResultsLibrary.swift`）
`id, coord("lat, lon"／可能 nil), sizes:[ScanSize], count, attacked, free:Int?, people:Int?, source, mode("巡座標"/"現有截圖"), foundAt, imagePath`
另有顯示用：`sizesLabel`、`slotLabel`。

### `HistoryStore`（`@MainActor ObservableObject`，持久化 `history.json`）
- `records`（`@Published`，最新在最前）、`count`
- `add(_:)`、`delete(ids:removeFiles:)`、`clear(removeFiles:)`、`coords(for:) -> [String]`
- `init(indexURL:)` 索引路徑可注入（預設 `ResultsLibrary.indexURL`；測試用）。
- 由 `AppState.history` 持有（`let history = HistoryStore()`）。

## 6. 「歷史掃到菇」頁面 ✅ 已完成（2026-10-10，`HistoryView.swift`）

使用者規劃的那頁要能：**瀏覽歷史、手動清除、把選取的點存到特定座標表（含新增一張表後複選加入）**，**均已實作**。

- **入口**：右側「掃描結果」標題列的「🕐 歷史」鈕 → 以 sheet 開 `HistoryView`（`ContentView` 只多 `@State showHistory` + 一顆鈕 + 一個 `.sheet`，最小 diff）。
- **瀏覽**：列出 `history.records`（縮圖點開檔、座標+複製鈕+**前往鈕**、尺寸徽章、空位狀態、來源/模式/時間）；圖片不存在時退回佔位圖。
- **前往**：每列座標旁「前往」鈕 → `AppState.goTo(_:)`（同「掃描結果」清單），透過 ADB 把該座標傳到 BlueStacks 移動定位；見 `HANDOFF.md` 2026-10-10「前往」鈕一節。
- **複選**：每列 checkbox + 頂端「全選/取消全選」。
- **手動清除**：「刪除選取」`history.delete(ids:)`、「全部清除」`history.clear()`，皆有 `confirmationDialog` 二次確認（連圖片一起刪、不可復原）。
- **存成座標表**：「存成新座標表…」popover 填 國家/表名/時區 → `createCoordTable`；「加進現有座標表 ▾」Menu 列 `coordTables` → `appendCoords`。無座標的紀錄（現有截圖且檔名無座標）由 `coords(for:)` 自動略過，按鈕在無可匯出座標時 disable。
- **風格**：✅ 已套 C 塗鴉本（2026-10-11），底色 `readingBg`。
- 已實測（2026-10-10）：`swift build` + `build_app.sh`(release+簽章) 通過、App 重開無 crash；實機打開 sheet 顯示 11 筆歷史、disabled 狀態正確、「全選」後匯出/刪除鈕亮起。**`AppState` 本體未改。**

### 原先備好的現成接點（實作就是接這些）

| 頁面要做的 | 現成接法 |
|---|---|
| 列出歷史（縮圖+座標+尺寸+空位+時間） | `state.history.records`（`HistoryRecord` 已含全部欄位、`imagePath` 可載縮圖） |
| 手動清除（單筆/多筆/全部） | `state.history.delete(ids:)` / `state.history.clear()`（預設連圖片一起刪） |
| 複選 → 新增一張座標表 | 取 `state.history.coords(for: 選取ids)` → `state.createCoordTable(name:country:tzOffset:coords:)` |
| 複選 → 加進現有座標表 | 挑 `state.coordTables` 裡的表 → `state.appendCoords(coords, to: 表)`（自動去重、更新點數） |

> 實作方式：`HistoryView` 吃 `@ObservedObject var history`（建構時注入 `state.history`）+ `@EnvironmentObject var state`；由 `ResultsPanel` 以 `HistoryView(history: state.history).environmentObject(state)` 呈現。`AppState` 本體沒改。

## 7. 測試（2026-10-09，皆通過）

- **單元（真原始碼 `Models.swift`+`ResultsLibrary.swift`）**：`sanitize`（中文/冒號/斜線/空字串）、`newRunDir` 實建、`HistoryRecord` Codable 來回、`HistoryStore` 增/讀/持久化/`coords`/刪/清。
- **端對端（真 `AppState`，暫存資料夾 5 圖）**：3 符合、結果列指向庫內副本且存在、5 張原圖全進 `processed/`、頂層清空、歷史庫 3 筆、**二次掃描去重**、`createCoordTable`/`appendCoords` 去重正確；測後 UserDefaults 快照還原、結果庫清除、無殘留。
- **引擎/腳本**：`swift build`、`build_app.sh` 簽章、`scan_coords.sh` 語法 + 中文路徑 `mkdir`、`detect.py --json`。

## 8. 動過的檔

- 新增：`app/Sources/GuguDogMushroom/ResultsLibrary.swift`、`AppState+History.swift`。
- 改：`AppState.swift`（`let history`、`scan()` 重構、`startCoordScan()` 輸出改結果庫、`handleLoopLine()` 寫歷史、`importedDir()` 去 private）、`engine/scan_coords.sh`（預設 outdir）。
- **沒碰 `ContentView.swift`**（降低與其他 session 的爭用）。

### 歷史頁面（2026-10-10）動過的檔
- 新增：`app/Sources/GuguDogMushroom/HistoryView.swift`（整頁 UI，純接現成資料層）。
- 改 `ContentView.swift`：僅 `ResultsPanel` 加 `@State showHistory` + 標題列「歷史」鈕 + `.sheet` 三處最小 diff。`AppState` 未動。
