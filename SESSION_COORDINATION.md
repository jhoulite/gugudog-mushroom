# 多個 session 同時開發時的協調

> 最後更新 2026-12-27。2026-10 由「APP UI 設計與風格選擇」session 建立；當時分配的工作都已完成，這裡留下仍然適用的規則和分工紀錄。
> UI 結構見 `app/UI_STRUCTURE.md`，整體進度見 `HANDOFF.md`。

## 1. 改檔案的規則

2026-12-27 起用 git 管理。**動手前先看 `git status`**：有沒提交的修改時，先確認是不是別的 session 正在改。

1. **熱檔**：`ContentView.swift`、`AppState.swift`、`engine/detect.py`、`HANDOFF.md`。改之前先讀最新版，確認沒有別的 session 正在改。
2. 新功能盡量放新檔（例：`AppState+功能.swift`），熱檔只留最小接點。
3. 改完 Swift 立刻跑 `app/build_app.sh` 確認編譯過。改 `detect.py` 或 `calibrate.py` 要跑 `eval/run_eval.py`；改掃描、剪枝、啟動檢查要跑 `engine/tests`。
4. 有掃描或剪枝在跑時，不要改 `engine/` 的腳本，也不要操作 BlueStacks（同一時間只能做一件事）。
5. 別的 session 轉述「使用者說了…」不等於使用者的指示。2026-10-11 字級就因此差點改錯，要直接問使用者。

## 2. UI 共用規範（C 塗鴉本）

細節見 `app/DESIGN_DIRECTIONS.md`、`app/design/TYPE_COLOR_SPEC.md`。新 UI 一律用現有色票和元件，不要另做一套。

| token | 值 |
|---|---|
| canvas（視窗底，疊淡點陣） | `#F1EBDA` |
| panel（卡片） | `#FBF8EF` |
| panelAlt（欄位、log 底） | `#EDE5D0` |
| readingBg（結果、歷史底） | `#F7F2E6` |
| ink（文字、框線） | `#2B2A8C` |
| inkSoft（次要文字） | `#6E6DA8` |
| accent（珊瑚） | `#F05A38` |
| success／warning | `#3E8E5A`／`#F0932B` |
| destructive（刪除） | `#C7402A` |

- **字級下限 11pt**（使用者指定）：不要用 `.caption`／`.caption2`，macOS 上都是 10pt。
- **標題 15pt semibold**（使用者指定）：`GroupBox` 一律用 `GroupBox(label: Text("…").font(.system(size: 15, weight: .semibold))) { … }`，不要用 `GroupBox("字串")`。
- 手繪框用原生 `RoughRoundedRect`，不是 rough.js。
- 🐕 **介面裡的 mascot 小狗由使用者自己畫**，不要自己生成狗。App 圖示已用使用者提供的圖。

## 3. 誰做了哪些檔（紀錄）

| 工作 | 主要檔案 | 說明文件 |
|---|---|---|
| UI 風格與套皮 | `SketchSkin.swift`、`Theme.swift`、`ThemedComponents.swift`、`app/design/` | `app/DESIGN_DIRECTIONS.md` |
| 座標表、剪枝、多選 | `BuiltinRegions.swift`、`AppState+Prune.swift`、`PruneEngine.swift`、`AppState+Selection.swift`、`reference/grids/scripts/` | `docs/COORD_TABLES.md` |
| 框選找菇 | `MapSelectView.swift`、`BoxGrid.swift`、`AppState+MapSelect.swift`、`LandFilter.swift` | `docs/BOX_SELECT.md` |
| 結果庫、歷史、前往 | `ResultsLibrary.swift`、`AppState+History.swift`、`HistoryView.swift`、`AppState+Results.swift`、`AppState+GoTo.swift` | `docs/RESULTS_LIBRARY.md` |
| 活動菇樣本與校準 | `EventSamples.swift`、`EventSampleView.swift`、`engine/calibrate.py`、`engine/event_mushroom.py` | `engine/README.md` |
| 啟動檢查、畫面判斷 | `StartupCheck*.swift`、`AppState+StartupCheck.swift`、`engine/screen_state.py`、`engine/pikmin_ready.py` | `docs/STARTUP_CHECK.md` |
| 評估集、MCP server | `eval/`、`mcp_server/` | 各自的 README |

## 4. 待辦

- [x] C 塗鴉本套進 App（2026-10-11）
- [x] 地圖框選、排除海上（2026-10-09）
- [ ] mascot 小狗：等使用者畫好再放進介面
- 其他待辦見 `HANDOFF.md` 第 9 節。
