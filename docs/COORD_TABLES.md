# 座標表：格式、產生程式、App 接法

座標表的格式、來源和 App 讀法。寫於 2026-10-09，作者是「座標表生成」session（文中的「我」）；最後更新 2026-12-27。

## 1. 座標表格式（引擎和 App 都吃這個）

- 純文字 `.txt`，一行一組 `緯度, 經度`，例：`-27.469, 153.020`。
- 小數位：我產生的表統一 3 位。引擎和 App 不限位數（App「我的座標表」匯入時會補零到 7 位，見 `AppState.cleanCoords`）。
- **南半球、西半球的負數座標都支援**（2026-10-08 修好，之前會把負號丟掉）。
- 行的順序就是掃描順序。`engine/scan_coords.sh` 和 `prune_coords.sh` 由上往下逐行跑，不會重排。
- 讀取規則：含數字的行才算座標（`Region.loadCoords()`、腳本裡的 `grep -E '[0-9]'`），所以**不要寫含數字的註解行**。

### 我產生的表用的格點（跟框選的 0.006 螺旋是兩回事）
- 間距 0.008°，全球共用一套格網：錨點 45.523N / 139.820E，`lat = 45.523 − i·0.008`、`lon = 139.820 + j·0.008`，四捨五入到 3 位。
- 排列：逐列由北到南、每列由西到東。
- 範圍：行政邊界多邊形內的格點（奇偶規則判斷，可處理島嶼和飛地），再篩「道路 1 km 內」。
- 框選要用的「中心往外、順時針、0.006」是不同的產生規則，**不需要對齊我的格網**。引擎只看檔案內容。

## 2. 資料夾結構（`reference/grids/`）

| 種類 | 結構 | App 怎麼讀 |
|---|---|---|
| 日本各市 | `<前綴>_cities_road1km/<代碼>_<市名>_<拼音>.txt`，精簡版放 `<前綴>_cities_road1km_pruned/` | `RegionCatalog.bigRegionMap`（前綴 → 國家、大地區） |
| 城鎮型（台灣、澳洲、德國） | `<國家>_towns/<城市資料夾>/<代碼>_<城鎮>.txt`，加上 `<國家>_towns/_catalog.tsv`；精簡版放 `<國家>_towns_pruned/<城市資料夾>/` | `RegionCatalog.townCountryMap` + `loadTowns()` |
| 匯入的表 | `~/Library/Application Support/GuguDogMushroom/imported/`，精簡版放同目錄的 `pruned/` | `AppState.coordTables` |

目前數量（2026-12-27）：

| 國家 | 小地區 | 座標點 | 已有精簡表 |
|---|---|---|---|
| 日本（北海道 35、大阪府 33、京都府 15、東京都 49） | 132 | 40,656 | 18 |
| 台灣（22 縣市） | 364 | 44,267 | 12 |
| 德國（科隆 85、海德堡 14） | 99 | 1,022 | 29 |
| 澳洲（26 城市） | 2,768 | 74,277 | 32 |

⚠️ 這 91 張精簡表都是 2026-12-26 修正剪枝之前做的，可能誤刪；台北中山、中正、北投是 0 點。見 `HANDOFF.md` 第 1 節。

`_catalog.tsv` 欄位：`region_dir  region_name  tz  file  town  points`（tz 是 IANA 時區，例 `Australia/Brisbane`）。

其他：`australia_cities[_road1km]/`、`germany_cities[_road1km]/`、`*_cities/` 是產生過程的中間產物（每州或每市一份），App 不讀；`australia_localities.tsv` 是澳洲 3,727 個市鎮的點數和人口總表。

## 3. App 的資料結構：`Region`（`app/Sources/GuguDogMushroom/BuiltinRegions.swift`）

```swift
struct Region {
    id, name, country, bigRegion, aliases   // 三層分類：國家 → 大地區 → 小地區(name)
    inlineCoords: [String]?                 // 直接帶座標（測試子集、整區合併都用這個）
    filePath: String?                       // 或從檔案讀（有精簡版時指向精簡版）
    count: Int, pruned: Bool
    timeZoneID: String?                     // IANA 時區，顯示當地時間
    sourcePath, prunePath, sourceCount      // 剪枝用：原始檔、精簡表輸出位置、原始點數
    canPrune: Bool                          // sourcePath 和 prunePath 都有才能剪
}
```

### 選範圍多選模型（2026-10-11，`AppState+Selection.swift`）
- 勾選集合 `selectedRegionIDs`；`selectedRegion` 由勾選合成：0 區 → nil、1 區 → 那一區、多區 → 聯集範圍（`Region.members`，掃描時依清單順序串接、去重；id `sel_<區數>_<雜湊>`，剛好是某大地區全部小地區時沿用整區 id `big_…`）。
- API：`toggleSelection(r)`、`toggleBig(cities:)`、`bigSelectionState(cities:) → .none/.partial/.all`、`isSelected(r)`、`selectedRegions`、`selectionSummary`、`clearSelection()`、`applySelection(ids)`。舊的 `selectRegion`（單選）、`selectBigRegion`（只選整區）保留。
- 外部直接指定 `selectedRegion`（例：框選）時，清單勾選自動清空（`selectedRegion` 的 didSet）。

### 把一批座標接進現有掃描
框選找菇就是這樣接的（`AppState+MapSelect.swift`），之後有新的座標來源也照做：

1. 產生座標字串陣列，格式 `"lat, lon"`。
2. 做一個 `Region(id: "box_<英數>", name: "框選範圍", country: …, bigRegion: …, aliases: [], inlineCoords: coords, filePath: nil, count: coords.count, pruned: false)`。
   - **id 只用英數、底線、連字號**，因為會拿去當暫存檔名 `guguscan_<id>.txt` 和輸出資料夾 `scan_<id>_<時間>`。
3. 設 `state.selectedRegion = 這個 Region`，然後 `startCoordScan()` 原封不動就能跑：它會用 `regionText()` 寫暫存檔，再呼叫 `scan_coords.sh`。
4. 框選範圍沒有 `sourcePath` 和 `prunePath`，所以不能用 App 內剪枝。如果想讓框選範圍也能剪，要先存成檔案，再補上這兩個路徑。

## 4. 產生程式（`reference/grids/scripts/`，Python，需 shapely、numpy；抽道路另需 osmium）

| 程式 | 做什麼 |
|---|---|
| `make_city_grids.py <hokkaido\|osaka\|kyoto\|tokyo> <out>` | 日本各市格點（N03 行政邊界） |
| `make_au_lga_grids.py <out>` | 澳洲 LGA 格點與選區規則（ABS 邊界、人口） |
| `make_de_city_grids.py <out>` | 德國城市格點（OSM 邊界，經 Nominatim 取得） |
| `extract_roads.py <pbf> <npz> [範圍]` | 從 Geofabrik 的 .osm.pbf 抽道路 |
| `road_filter.py <npz> <座標表資料夾> [out]` | 只留道路 1 km 內的點（預設算所有道路，不含隧道） |
| `make_au_localities.py` / `make_au_towns.py` | 澳洲點分到市鎮（ABS SAL），篩「≤200 點、人口 ≥100」，輸出城鎮型表 |
| `make_de_towns.py <in> <out>` | 德國點分到城區（OSM Stadtteil） |
| `make_tw_towns.py <city.geo.json> <out> [roads.npz]` | 台灣鄉鎮市區：行政界(WGS84)內鋪 0.008 格點 → 道路 1km 過濾 → 城鎮型表＋catalog；海面由行政界排除，內含指定剔除區。邊界用 kiang/taiwan_basecode `city.geo.json`，一支到底 |
| `remove_empty_pruned.py <grids> [--dry-run]` | 剪枝後變 0 點的地方：精簡表和原始表移到垃圾桶，並從 `_catalog.tsv` 刪掉（有剪枝在跑時不動）。⚠️ 先別對台北中山、中正、北投跑，它們的 0 點可能是誤判 |
| `make_gpx.py` | 座標表轉 GPX（不是我寫的） |

邊界、道路等原始資料都下載到 `$GEO_CACHE`（預設 `scripts/_geo_cache/`），不在 repo 裡。

## 5. 我動過或負責的檔案

- **資料和產生程式（我負責）**：`reference/grids/` 底下的上述資料夾和 `scripts/`（`make_gpx.py` 除外）。
- **App**：
  - `BuiltinRegions.swift`：`Region` 新欄位、`RegionCatalog.loadTowns()`、`townCountryMap`、`countLines`。
  - `AppState.swift`：`selectBigRegion()`、`bigRegionID()`、`builtinCountryTZID`、`timeZone(forCountry:)`、剪枝狀態變數、`selectedBigMembers`；負數座標的 regex；結果判定改 `contains("✅")`。
  - `AppState+Prune.swift`、`PruneEngine.swift`（新檔，App 內剪枝）。
  - `ContentView.swift` 只動過 `RegionSearchBox`（`bigRegionSection` 的整區鈕、時區、預設收合；`cityRow` 的剪刀鈕）、新增 `PruneBox`、`LoopScanBox` 剪枝中停用。
- **引擎**：`scan_coords.sh`、`prune_coords.sh`（負數座標；遇到「非地圖」會點地圖鈕切回鳥瞰重截，2026-12-26 起 9:16 解析度改用 `screen_state.py` 判斷）、`loc_move.sh`、`set_gps.sh`（負數座標）。

## 6. 分工（框選已於 2026-10-09 完成，見 `BOX_SELECT.md`）

- 框選的地圖 UI、螺旋產生（`BoxGrid.swift`）、排除海上（`land_filter.py`）都在框選那邊，和這裡的格網互相獨立。
- 框選還沒有「只留道路附近」，要做的話可用這裡的 `road_filter.py`，但需要該區域的道路資料。
- 共用的 `AppState.swift` 和 `BuiltinRegions.swift`，改之前先讀最新版；多個 session 同時改 `ContentView.swift` 時的規則見 `SESSION_COORDINATION.md`。

## 7. 幾個容易踩的坑

- `scan_coords.sh` 把進度和結果印在同一行：`[i/N] lat, lon … ✅ …`。App 解析時要用 `contains`，不要用 `hasPrefix`；座標 regex 要允許 `-`。
- 0.006° 的經度在高緯度代表的距離比較短（緯度 50° 約 430 m，赤道約 670 m）。Pikmin 俯視地圖最大約 0.008° 寬，所以 0.006 會有重疊，這是正常的。
- 掃描時 Pikmin 偶爾會跳回 3D 步行視角、地圖沒置中，腳本都會自動調回；有彈窗時保留座標不刪。見 `STARTUP_CHECK.md`。
