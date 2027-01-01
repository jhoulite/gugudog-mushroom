# App UI 結構

> 最後更新 2026-12-27。原本是 2026-10-09 給框選 session 的交接，框選完成後改寫成目前的結構說明。
> 進度看專案根目錄 `HANDOFF.md`；多個 session 同時改程式的規則看 `SESSION_COORDINATION.md`。

## 1. 主視窗（`ContentView.swift`）

```
StartupCheckBar            ← 啟動檢查狀態列（StartupCheckBar.swift）
SketchSegmented            ← 模式切換：框選找菇 / 大範圍搜尋
HSplitView                 ← 左右分欄，預設 7:3，可拖，左欄 30%～70%
├── ControlPanel（左，可捲動）
└── ResultsPanel（右）     ← 掃描結果、「歷史」「全部清除」鈕、LogView
```

模式是 `Models.swift` 的 `AppMode`，存在 `AppState.mode`。每次啟動都停在「框選找菇」，不記住上次的選擇（使用者指定）。

## 2. 左側控制面板

| 順序 | 元件 | 框選找菇 | 大範圍搜尋 | 檔案 |
|---|---|---|---|---|
| 1 | `MapSelectView`（地圖框選＋掃描） | ✅ | | `MapSelectView.swift` |
| 1 | `RegionSearchBox`（選範圍，可多選） | | ✅ | `ContentView.swift` |
| 2 | `SizeFilterBox`、`SlotFilterBox`（尺寸、空位） | ✅ | ✅ | `ContentView.swift` |
| 3 | `LoopScanBox`（巡座標掃描） | | ✅ | `ContentView.swift` |
| 4 | `PruneBox`（座標剪枝） | | ✅ | `ContentView.swift` |
| 5 | `CoordTablesBox`（我的座標表） | | ✅ | `ContentView.swift` |
| 6 | `ScreenshotFolderBox`、`StaticScanBox`（截圖資料夾、掃描現有截圖） | ✅ | ✅ | `ContentView.swift` |
| 7 | `EventSampleBox`（活動菇樣本） | ✅ | ✅ | `EventSampleView.swift` |
| 8 | `EngineSettingsBox`（引擎設定） | 隱藏 | 隱藏 | `ContentView.swift`；要顯示就把 `AppState.showEngineSettings` 改成 `true` |

另開的視窗（sheet）：歷史掃到菇 `HistoryView`、活動菇樣本 `EventSampleSheet`、匯入座標表。

## 3. 掃描怎麼串起來

1. 範圍來源把座標包成 `Region`，設給 `AppState.selectedRegion`（框選走 `applyBoxSelection`，地區清單走 `toggleSelection`／`toggleBig`）。
2. `AppState.startCoordScan()` 寫暫存檔，交給 `ScanLoopEngine` 跑 `engine/scan_coords.sh`。啟動檢查還在跑時會先排隊。
3. `handleLoopLine()` 解析輸出，符合的進右側清單，同時寫進歷史。

要加新的座標來源，照第 1 步做就好，後面不用動。`Region` 說明見 `docs/COORD_TABLES.md` 第 3 節。

⚠️ App 靠 `scan_coords.sh`、`prune_coords.sh` 的輸出文字判斷進度（`[i/n] lat, lon`、`✅ … 存 x_y.png`、「刪點」、「→ 刪」），改腳本時格式要維持。

兩個模式共用的設定都在 `AppState`：等待秒數範圍 `loopWaitRange`（10～20）、估時用的 `loopOverhead`、掃描區塊底部說明 `scanHint`。要改只改那裡。

## 4. 風格（C 塗鴉本，2026-10-11 套入）

- **整個 App 固定淺色外觀**（`GuguDogMushroomApp.swift`），不跟系統切深色，不用另外處理深色模式。
- 各畫面根部掛 `.sketchSkin()`，一次套好紙感底、文字色、手繪框卡片。**sheet 不會繼承，要自己再掛一次。**
- 色票用 `CC`（`SketchSkin.swift`），自訂元件也在同一檔：`SketchSegmented`、`SketchCheckBox`（三態）、`SketchRadioRow`、`SketchStepper`、`SketchProgressStyle`。
- 徽章和狀態用 `ThemedBadge`、`StatusChip`（`ThemedComponents.swift`）。同檔的 `ThemedCard`、`ThemedTabBar`、`ThemedConsole` 等目前主畫面沒有用到。
- 字級：標題 15pt semibold、最小 11pt。區塊標題寫 `GroupBox(label: Text("…").font(.system(size: 15, weight: .semibold)))`。
- `List` 要加 `.scrollContentBackground(.hidden)` 和 `.listRowBackground(…)`，否則會露出系統深底。
- 色碼與元件規格見 `design/TYPE_COLOR_SPEC.md`。

## 5. 已知待改

- 介面裡的 mascot 小狗待使用者自己畫。
