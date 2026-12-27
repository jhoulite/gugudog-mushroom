# 框選找菇：地圖框選 → 產生座標表 → 搜尋

> 由「地圖區域框選與座標掃描」session 於 2026-10-09 實作完成；最後更新 2026-12-27。供下一個 session 接手/維護。
> 相關：座標表格式見 `docs/COORD_TABLES.md`、UI 結構見 `app/UI_STRUCTURE.md`、協調見 `SESSION_COORDINATION.md`。

## 1. 使用者需求

頂端「框選找菇」(`AppMode.boxSelect`) 分頁：在地圖上拉矩形框選一塊區域 → 產生座標表 → 直接巡座標掃描。
座標表排序規則（使用者指定）：

1. **從中心點往外**
2. **順時針掃描**（N→E→S→W）
3. **經緯度位移 0.006**

## 2. 檔案（都在 `app/Sources/GuguDogMushroom/`）

| 檔 | 內容 |
|---|---|
| `BoxGrid.swift`（新） | 純演算法。`BoxRegion`（框選矩形）+ `BoxGrid`（螺旋座標產生、估點、上限判斷）。無任何 AppState/UI 相依。 |
| `MapSelectView.swift`（新） | 地圖 UI。`MapSelectView`(SwiftUI GroupBox) + `BoxSelectMap`(NSViewRepresentable 包 MKMapView) + `BoxDragView`(透明覆蓋層，攔截拖曳畫矩形)。 |
| `AppState+MapSelect.swift`（新） | glue：`applyBoxSelection(coords:step:)` 把座標字串包成 `Region` 設為 `selectedRegion`。 |
| `ContentView.swift`（只改一處） | `.boxSelect` 分支 `MapBoxSelectBox()` → `MapSelectView()`，並移除開發中佔位 struct。 |

引擎（`scan_coords.sh` 等）、`AppState.startCoordScan()`、篩選、結果清單都沿用既有，所以 2026-12-26 的畫面判斷和定位修正，框選掃描也一起受惠。

## 3. 螺旋演算法（`BoxGrid`）

- 以框選 bbox **中心為原點**（中心鎖 3 位小數），lat/lon 間距固定 `step`（預設 `0.006`）。
- 四個方向對稱取 `min(北格數,南格數)`、`min(東格數,西格數)`，保證每點都落在框內、中心點一定在表內。
- 排序 = **連續方形螺旋**：從中心出發先往北，再順時針 N→E→S→W 一圈一圈往外繞；只收錄框內的點。
  - 每圈順時針（上緣西→東、右緣北→南、下緣東→西、左緣南→北），相鄰輸出點永遠相鄰（對 Pikmin 地圖快取有利）。
  - 北朝上的地圖上 N→E→S→W 就是順時針（已與「座標表生成」session 確認）。
- 輸出 `"%.3f, %.3f"`（統一 3 位小數、支援負座標），**行序＝掃描順序**（引擎逐行跑、不重排）。
- 上限：單邊 > 2000 格或總點數 > 20000 不給產生（`tooLarge`）；> 1500 點顯示「會掃很久」提醒。

驗證（5×5，上=北、右=東，數字=掃描順序）：

```
 25 10 11 12 13
 24  9  2  3 14
 23  8  1  4 15      1=中心；2=正北，接著 NE→E→SE→S→SW→W→NW 順時針內圈；10 起續繞外圈
 22  7  6  5 16
 21 20 19 18 17
```

## 4. 接掃描（沿用既有）

1. `MapSelectView.generate()`：`BoxGrid.spiralPoints` → 座標字串 → `state.applyBoxSelection(coords:step:)`。
2. `applyBoxSelection` 建 `Region(id:"box_<時間戳>", inlineCoords: 座標, filePath:nil, …)`、設 `selectedRegion`（id 只用英數底線，會當暫存檔/輸出資料夾名）。
3. 「開始掃描框選範圍」→ `state.startCoordScan()`（和「大範圍搜尋」同一條路徑）。符合的菇即時進右側清單。
4. 另提供「複製座標 / 匯出 .txt」。間距見第 8 節；每點等待秒數和大範圍搜尋共用（10～20 秒）。

## 5. 互動與注意

- 框好後不能拖四角微調，要改範圍就重新框一次。
- 流程：先用滑鼠平移/縮放地圖到目標區 → 按「框選範圍」進入框選模式 → 在地圖上拖曳一個矩形 → 放開即產生框選（自動退出框選模式、恢復地圖操作）→ 按「產生座標表」→「開始掃描」。
- `BoxDragView.hitTest` 只在框選模式回自己攔截滑鼠；非框選模式回 `nil` 讓事件穿透給地圖（可正常平移/縮放）。
- 地圖上畫：珊瑚色半透明矩形（靛藍邊）＋螺旋路徑折線（≤1500 點才畫）＋中心（起點）標記。
- ⚠️ **MapKit 權限**：App 首次啟動含地圖的分頁時，macOS 會跳定位/地圖權限彈窗；未授權前會出現「行程在跑但沒有視窗」。授權後視窗即正常出現。
  - ✅ **已修**：`build_app.sh` 現在會用固定簽章身分簽章，權限**授權一次就記住、重建不再重問**（DR 綁識別碼＋憑證而非雜湊，已驗證重建前後 DR 一致）。詳見 `app/README.md`「簽章與權限」。清舊條目：`tccutil reset All com.guguDog.findMushroom`。
- 風格：✅ 已套 C 塗鴉本（2026-10-11，`SketchSkin.swift` 從根部統一套用）。

## 6. 排除海上（只留陸地）✅ 已做

勾選「只留陸地（排除海上）」後，產生座標表時會把落在海上的點剔除（保留順序）。

- 資料：`reference/geo/ne_10m_land.geojson`（Natural Earth 1:10m 陸地，約 10MB，由 GitHub `nvkelso/natural-earth-vector` 下載）。
- 判定：`engine/land_filter.py`（**純標準庫，不需 shapely/numpy/osmium**）。點在多邊形內 even-odd ray casting，外框快篩 + 扣內環（湖/內海）。支援負座標。
  - CLI：`python3 land_filter.py <geojson> < coords.txt > kept.txt`，或 App 用的檔案模式 `python3 land_filter.py <geojson> <in.txt> <out.txt>`。
- Swift 串接：`LandFilter.swift`（走暫存檔、無 pipe 死鎖；找不到資料/腳本會退回未過濾並在 console 提示）。`MapSelectView.generate()` 在背景 Task 跑，過濾中顯示「排除海上中…」。
- 已驗證：台北/東京/高雄/布里斯本/雪梨（含南半球負座標）判為陸地；台灣海峽、北海岸外海、太平洋判為海上剔除。

## 7. 之後可做

- **只留道路附近**（尚未做）：需該框選區域的 OSM 道路資料（`extract_roads.py` 從 Geofabrik `.osm.pbf` 抽出 `roads.npz`）+ shapely/osmium，再接 `road_filter.py`。程式在 `reference/grids/scripts/`，套件在同資料夾的 `.geovenv`，目前只下載過台灣的道路資料；框選是全球任意範圍，要做需按區域下載。
- 框選範圍目前沒有 `sourcePath`/`prunePath`，不能用 App 內剪枝；要剪枝需先存檔再補這兩個路徑。

## 8. 密度（間距）

間距改成「密度」四檔，用**滑桿拖拉**選擇（`ScanDensity` 於 `BoxGrid.swift`）：

| 密度 | 間距(度) | 用途 |
|---|---|---|
| 精細 | 0.006 | 最密、最完整（預設） |
| 一般 | 0.08 | 抽樣掃大範圍 |
| 加速 | 0.24 | 更稀、更快 |
| 最快 | 0.40 | 最稀、掃最快 |

間距越大＝點越少＝掃越快，但覆蓋越稀（Pikmin 俯視地圖單格約 0.008° 寬，>0.008 會有未掃到的空隙，這是加速檔的取捨）。每點等待秒數沿用既有可調設定。

**未框選（`box == nil`）時密度滑桿整區 disable（`.disabled` + `.opacity(0.5)`）**，框選後才可調。
