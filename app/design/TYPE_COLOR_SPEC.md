# C 塗鴉本 — 字級表 & 色碼表（實作規格）

> 給「APP UI 修正」session 套 C 塗鴉本時直接照用。
> 字級＝從**目前介面實際用到的 SwiftUI text style** 抽出整理；色碼＝以 `Theme.swift` 的 `.sketch` token 為準（不另立一套）。
> 作者：UX review session · 2026-10-10。相關：`DESIGN_DIRECTIONS.md`（C 完整規格）、`Theme.swift`（token 地基）。
>
> ✅ **實作狀態（2026-10-11，已截圖複驗）**：§2.7 `readingBg`、§4 自訂 segmented、§5 元件配色（含把原生 Stepper 換成自訂 −/+）、§6 多選選範圍 UI 均已由「APP UI 修正」套入 `SketchSkin.swift` ＋ `ContentView.swift`/`HistoryView.swift`/`MapSelectView.swift`；歷史/結果清單的 `List` 底已改象牙白、文字可讀。字級維持 **15/11** 未動。手繪框採原生 `RoughRoundedRect` Shape（非 rough.js）。
> 本檔最後更新 2026-12-27：核對字級數量與實作狀態。下文「現況問題」「建議」寫的是套皮前的情形，都已完成。

---

## 1. 字級表（Type Scale）

### 1.1 現況盤點（程式碼實際字級，2026-12-27 grep 全檔驗證）
> ⚠️ 2026-10-10 做過 **min-font 重構**：介面字級**已從語意 style 改成明確點數**——標題 `size:15 semibold`、最小 `size:11`（不再是 `.headline`/`.caption`）。以下為實際現狀：

| 程式字級 | 出現數 | 用在哪 |
|---|---|---|
| `.system(size:15,weight:.semibold)` | 17 | **標題／區塊標題**：各 GroupBox 標題（尺寸/空位/選範圍/巡座標/剪枝/我的座標表/引擎設定…）、掃描結果、歷史掃到菇、匯入/新增座標表、框選找菇 |
| `.system(size:11)`（含 .bold/.heavy、monospaced 變體） | 72 | **主力／最小**：多數內文、次要說明、路徑、時間、來源、進度細節、徽章字 |
| `.callout`（≈12） | 17 | 部分內文（地區名、座標主行、設定列等；與 size:11 混用） |
| `.system(size:13)`／`.system(size:12)` | 6／2 | 啟動檢查狀態列、活動菇樣本小標、主按鈕／等待秒數數字 |
| `.system(size:10)` | 3 | 都是打勾等圖示，沒有文字 |
| `.system(size:40)` / `.system(size:20)` / `.title3` | 2 / 1 / 1 | 圖示（非文字）：空狀態主圖 / 列內 checkbox 圖示 |

> 兩個錨點＝**標題 15 semibold、最小 11pt**（使用者的 min-font 設計規則，2026-10-10 套進碼）。

### 1.2 字級表（C 塗鴉本）— 以程式碼字級邏輯為準（= 15 / 11）

> ✅ **使用者裁示（2026-10-11）**：字級**以 App 程式碼內的字級邏輯為準**。經 grep 全檔驗證（§1.1），現狀＝**標題 15pt semibold、最小 11pt**（使用者的 min-font 設計規則，2026-10-10 套進碼）。**維持 15/11、不改回** `.headline`(13)/`.caption`(10)。C 風格**只改字體 design（圓體標題、等寬資料）＋字重，size 維持 15/11 不動**。

| 角色 | 程式字級 | pt | 字重 | C 字體 design | 典型用途 |
|---|---|---|---|---|---|
| **標題** | `.system(size:15,weight:.semibold)` | 15 | Semibold | `.rounded` | 面板/Sheet 標題、區塊(GroupBox)標題 |
| **內文** | `.callout`（部分）＋ `.system(size:11)` | 11–12 | Regular/Medium | 等寬（見 §1.3） | 清單主要文字、地區名、座標主行、按鈕、設定列 |
| **最小/次要** | `.system(size:11)` | 11（下限） | Regular（可 .bold/.heavy） | 等寬 fallback | 次要說明、路徑、時間、來源、進度細節、徽章文字 |
| **資料/Mono** | `.system(size:11,design:.monospaced)` | 11 | Regular/Medium | `.monospaced` | 座標、點數、log、進度讀數 |
| 圖示（非文字） | `.system(size:40)` / `.title3` | 40 / 15 | — | — | 空狀態主圖 / 列內小圖示 |

- **下限 11pt**：不要用 10 或更小（使用者的 min-font 規則）。
- **套皮原則**：size 維持程式現狀（標題 15／內文 callout≈12 與 size:11／資料 11 mono）；C 只加「字體 design（標題 `.rounded`、資料 `.monospaced`）＋字重」。bodyDesign 維持 `.monospaced`（已定）。

### 1.3 排版規則
- **行距**：中文 1.4–1.5；資料/mono 區（log、座標表）1.6–1.7。
- **字距**：C 不加字距（`labelTracking = 0`）。純英文裝飾字（右上角點綴）才可用手寫字型（Noteworthy / Bradley Hand）——**僅對拉丁字有效，中日文會 fallback，別用在中文標題**。
- **字重**：標題一律圓體 bold/semibold；內文 regular；強調靠「顏色」不靠更粗。
- **圖示尺寸對照**（非文字）：空狀態主圖 ~40、列內小圖示 ~15、行內 icon ~11–12。
- ✅ **已定（2026-10-10，使用者拍板）**：`bodyDesign` **維持 `.monospaced`**（之後再看要不要調）。效果：中文 fallback PingFang（讀起來正常）、數字/拉丁為等寬，與「數據等寬」一致。座標/點數/log 同樣走 `.monospaced`（M 級）。
  - 備案（日後若想讓內文更「手帳圓潤」）：把 `bodyDesign` 改 `.default` 或 `.rounded`；屆時 M 級（座標/點數/log）仍維持 `.monospaced` 不動。

---

## 2. 色碼表（Color Palette）— C 塗鴉本

以 `Theme.swift` → `tokens(for: .sketch)` 為準。C 是**紙感淺色主題**，不做系統深色翻轉（2026-12-27 起 App 固定淺色外觀，原生元件和地圖也一樣；token 固定，與 `DESIGN_DIRECTIONS.md` 一致）。

### 2.1 基礎色（底／文字／框）

| Token | Hex | 角色 | 用在哪 |
|---|---|---|---|
| `canvas` | `#F1EBDA` | 視窗底（紙） | 最外層背景，疊一層**很淡的點陣/方格 overlay**（建議 `ink` @ 4–6%）像筆記本 |
| `panel` | `#FBF8EF` | 卡片底 | `ThemedCard`／GroupBox 卡片、Sheet 底 |
| `panelAlt` | `#EDE5D0` | 次要底 | tab 底、log 底、輸入欄位底、縮圖底 |
| `ink` | `#2B2A8C` | 靛藍墨·主文字 | 主要文字、框線 |
| `inkSoft` | `#6E6DA8` | 次要文字 | 說明、路徑、時間、進度細節 |
| `border` | `#2B2A8C` | 框線（≈1.5px） | 手感墨線框（rough.js `roughness 0.85`/`bowing 0.8`；載入失敗退回靛藍虛線框） |

### 2.2 強調與狀態色

| Token | Hex | 角色 | 用在哪 |
|---|---|---|---|
| `accent` | `#F05A38` | 珊瑚·主強調 | 主按鈕底、選中、**巨大**徽章、重點點綴 |
| `accentSoft` | `#F05A38` @16% | 強調淡底 | 選中列淡底、hover、強調區背景 |
| `success` | `#3E8E5A` | 綠·成功 | 沒人打／有空位／勾勾／**一般**徽章 |
| `warning` | `#F0932B` | 橘·注意 | 有人打／滿人／警示 |

### 2.3 衍生/補充色（實作在 `SketchSkin.swift` 的 `CC`）

| 名稱 | 值 | 用途 |
|---|---|---|
| `onAccent`（強調上的字） | `#FFFFFF`（或暖白 `#FFF7F2`） | 珊瑚底按鈕/徽章的白字 |
| `destructive`（破壞性動作） | 深紅 `#C7402A` | 刪除/清除；**不要用系統 red**，會跳出 C 色盤 |
| `gridOverlay`（筆記本底紋） | `ink` @ ~7% | canvas 上的點陣（完整 recipe 見 §2.6） |
| `readingBg`（結果/歷史閱讀區底） | `#F7F2E6` | 掃描結果面板 & 歷史頁背景（取代深色；見 §2.7） |

### 2.4 語意對照（UI 角色 → token，給套皮時查）
- 視窗底→`canvas`＋格線 overlay｜卡片→`panel`｜tab/log/欄位/次要→`panelAlt`
- 主文字→`ink`｜次要文字→`inkSoft`｜框線→`border`(1.5px 手感)
- 主按鈕/選中/巨大徽章→`accent`（白字）｜選中淡底/hover→`accentSoft`
- 沒人打·有空位·勾勾·一般徽章→`success`｜有人打·滿人·注意→`warning`
- 破壞性→`destructive`（珊瑚或深紅）

### 2.5 ⚠️ 無障礙（對比）注意
- `ink`(#2B2A8C) 配 `panel`/`canvas`：對比高，**OK**。
- **珊瑚 `#F05A38` ＋白字 ≈ 3:1**：只適合 **≥14pt bold**（徽章、主按鈕粗字）。小字或 regular 白字會**不達 AA**→ 請改深色字或把珊瑚加深。
- `success`/`warning` 當**小字文字**在淺底對比不足：建議用於**色塊／圓點／粗字徽章**；純文字狀態（如綠色「沒人打」）字級 ≥12 且加粗，或改「`ink` 字＋彩色圖示」。
- `warning #F0932B` 當文字幾乎不可讀於淺底→**只當填色/圓點，不要當小字文字**。

### 2.6 筆記本底紋（點陣）✅ 使用者指定加入
視窗底 `canvas` 疊一層很淡的點陣，像方格/點點筆記本——C 塗鴉本的招牌質感（Design 畫布第 ④ 頁用的就是這組）。

| 參數 | 值 |
|---|---|
| 底色 | `canvas` `#F1EBDA` |
| 點色 | `ink` @ ~7% = `rgba(43, 42, 140, 0.07)` |
| 點徑 | ≈ 1.1px |
| 間距 | 17px（正方格點） |

- CSS 參考：
  ```css
  background-color: #F1EBDA;
  background-image: radial-gradient(circle, rgba(43,42,140,.07) 1.1px, transparent 1.1px);
  background-size: 17px 17px;
  ```
- SwiftUI 實作提示：在 `canvas` 底色上疊最底層一層點陣——用 `Canvas{}`/`Path` 畫小圓（間距 17pt、半徑 ≈0.6pt、`ink.opacity(0.07)`），或做成可平鋪的 `Image`/圖樣疊底。
- ⚠️ 務必**很淡**（≤8%），不要搶文字；卡片 `panel` 上**不鋪**點陣（只有視窗底 `canvas` 鋪），維持卡片乾淨。
- 想更像方格紙可改畫細線格（同色同透明度、1px、17px 間距）；預設用點陣。

### 2.7 結果/歷史閱讀區底（readingBg）✅ 使用者指定新增
掃描結果右側面板、歷史掃到菇頁面原本是深色底、很難讀。改用新的淺紙底 **`readingBg` `#F7F2E6`**（暖象牙白，比 canvas 略亮、乾淨好讀）：

- 背景：`readingBg` `#F7F2E6`（**不鋪點陣**，保持閱讀乾淨；點陣只留在左側工作區 `canvas`）。
- 文字：`ink` `#2B2A8C`（深靛藍，對比高、好讀）；次要文字 `inkSoft`。
- 清單列分隔：`inkSoft` @ ~20% 細線，或列底交替 `panel` `#FBF8EF`。
- 選中/hover 列：`accentSoft`（珊瑚 16%）。
- 縮圖框：靛藍手繪細框（同卡片）。

---

## 3. 一句話總結
字級＝**沿用程式碼現狀**（標題 15 semibold／最小 11／資料 11 mono，**下限 11pt**），C 只改字體 design＋字重、size 不動；色碼＝直接沿用 `Theme.swift` `.sketch`，另補 `onAccent`/`destructive`/`gridOverlay`/**`readingBg`（結果/歷史閱讀區底 `#F7F2E6`，§2.7）**（含 §2.6 筆記本點陣底紋），並注意珊瑚/綠/橘當小字的對比。**頂端模式切換改 C 風格自訂 segmented（§4）：15 semibold、未選 ink 字、選中明確珊瑚填（失焦/開 sheet 仍顯示 active）。**

---

## 4. 元件：頂端模式切換（segmented control）

現況問題（使用者回報）：原生 `Picker(.segmented)` 在 C 皮下——① **未選分類對比太低、幾乎看不到**；② **視窗失焦或開「歷史」sheet 時，選中態變淡、看不出目前 active**；③ **字偏小**，不符它「最上層導覽」的層級。改成 **C 風格自訂 segmented control**：

| 項目 | 定義 |
|---|---|
| 字級 | **15pt semibold**（＝標題層級；最上層導覽不應小於標題） |
| 軌道 track | `panelAlt` `#EDE5D0` 膠囊底、圓角 ~11；可加 `ink` 1.5px 手繪細框 |
| 選中段 | **實心 `accent` 珊瑚 `#F05A38` ＋白字 `onAccent`**、semibold |
| 未選段 | 透明底、**`ink` `#2B2A8C` 靛藍文字（全不透明）**、medium/semibold；hover 可加 `accentSoft` 淡底 |

- ⚠️ **選中態用「明確填色」畫，不要靠系統 accent highlight**——系統 highlight 會隨 `controlActiveState` 在視窗失焦／sheet 呈現時變淡，這正是 #2 的病灶。寫死 token 的自訂樣式就能在失焦/開 sheet 時仍清楚顯示 active。
- **實作提示**：原生 `.segmented` 難擺脫系統 active 變淡，建議改用兩顆 `Button`／自訂 segmented——各自畫 capsule 背景、選中態綁 `state.mode`、顏色寫死 token、不吃系統 active 狀態；置中於頂端列。
- 對應解法：① 未選 `ink` 字＝看得清楚｜② 明確珊瑚填＝失焦/開 sheet 仍顯示 active｜③ 15 semibold＝層級對。

---

## 5. 元件配色（checkbox / radio / 剪枝 / 進度 / 欄位 / stepper）

| 元件 | 狀態 | 顏色 |
|---|---|---|
| **搜尋框 / 輸入欄**（選範圍搜尋、匯入表欄位） | 底 | `panelAlt` `#EDE5D0`（取代系統 `.textBackgroundColor` 深底） |
| | 框線 | `ink` `#2B2A8C` 1.5px（手感） |
| | 文字 / placeholder | `ink` / `inkSoft` |
| **Checkbox**（尺寸複選、自動掃描、未來選範圍多選） | 未選 | 底透明、框 `ink` `#2B2A8C` 1.5px、radius 4 |
| | 已選 | 底 `accent` `#F05A38` 填、勾 `#FFFFFF`(onAccent)、框 `accent` |
| **Radio**（空位篩選等單選） | 未選 | 外圈 `ink` `#2B2A8C` 1.5px、內空 |
| | 已選 | 外圈 `accent` `#F05A38` ＋ 內實心點 `accent` |
| **剪枝 ✂︎**（加入剪枝清單） | 未加入 | `inkSoft` `#6E6DA8` |
| | 已加入清單 / 執行中 | `warning` `#F0932B`（橘＝排隊/進行中） |
| **已剪枝 ✅**（`checkmark.seal.fill`「已精簡」） | — | `success` `#3E8E5A`（綠＝完成） |
| **每點等待 Stepper 上下鈕** | 底 | `panelAlt` `#EDE5D0` |
| | 箭頭 | `ink` `#2B2A8C`；按下/hover `accent` |
| **進度條**（巡座標/剪枝 `ProgressView(value:)`） | 軌道 | `ink` @ 15%（或 `panelAlt`） |
| | 進度填色 | `accent` `#F05A38` 珊瑚 |

- **Stepper**：grep 確認**仍在程式裡**（`LoopScanBox`/`PruneBox`/`MapSelectView` 的 `Stepper("\(loopWait)s"…)`），**沒被拔掉**；請 peer 確認 C 皮下是否仍清楚可見（原生 Stepper 套皮後可能偏淡），必要時換自訂 +/− 鈕。
- 不定量的 spinner（`ProgressView()`）tint 用 `accent`。

## 6. 選範圍：多選 ＋ 可選第二層（✅ 2026-10-11 已完成，`AppState+Selection.swift`）

> 以下是當時的需求與建議；實際做法見 `docs/COORD_TABLES.md` 第 3 節。

> 動到**選取模型**（`selectedRegion` 單一 → 選取集合）、`startCoordScan`、`BuiltinRegions`，不只皮層。**需 peer 與「座標表生成」session 協作**，不是單純套皮。

現況：小地區**單選**（radio）；「整區」把某大地區全部串成一個範圍。使用者要：

1. **多選**：可同時勾選多個小地區（跨大地區也行）；掃描時把所有選取座標依序串起來跑（去重、保留順序）。
2. **可選第二層**：大地區（例「大阪府」）本身可當一個可勾選單位（勾它＝納入其所有小地區），可與個別小地區混選。

建議互動：
- 小地區與大地區列**改用 checkbox（多選）**，取代現在的單選圓鈕；沿用 §5 的 checkbox 配色。
- 大地區 checkbox 做**三態**：全不選／部分子項（半選 dash）／全選；勾大地區＝勾其所有子項。
- 頂端顯示「已選 N 區 · M 點」；「開始巡座標掃描」用選取集合的**聯集**。
- 原「整區」快速鍵可保留（等同勾滿該大地區）。
- 實作：`selectedRegion` 改成集合（`Set<Region.id>` 或 `[Region]`）；`startCoordScan` 串接所有選取座標。
