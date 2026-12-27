# 咕咕狗撿菇 — UI 風格設計方向

> ## ✅ 選定結果（2026-10-08）
> 使用者（前介面設計師）選定 **C 塗鴉本（Sketchbook）**；**A 田野圖鑑**留備案。
> - C 框線走**手繪感**（rough.js，`roughness 0.85`）；**mascot 小狗由使用者自己畫**。
> - token 地基已建：`Sources/GuguDogMushroom/Theme.swift` + `ThemedComponents.swift`。
> - mockup 與渲染工具存於 `app/design/`；線上稿：https://claude.ai/artifact/Q7TMFjXHT6j9bGxxwLqQxR
> - ✅ **已實作（2026-10-11）**：C 塗鴉本已正式套進 App——全域皮 `SketchSkin.swift` ＋ `ContentView`/`HistoryView`/`MapSelectView`，含自訂 segmented、`readingBg` 閱讀區底、自訂 checkbox/radio/stepper、進度條、多選選範圍等。手繪框採原生 `RoughRoundedRect` Shape（非 rough.js）。字級/色碼最終值與元件配色見 `app/design/TYPE_COLOR_SPEC.md`（§1 字級 15/11、§2 色碼、§4~§6 元件）。**介面裡的 mascot 小狗仍待使用者提供**（App 內沒有放佔位）。
> - App 圖示另外做，2026-12-26 定案為使用者提供的狗狗特寫（`app/icon/`）。
> - 以下為 2026-10-08 的原始 4 風格規格，保留作參考（尤其 C 的細節，及 A 備案）。**其中這些最後沒做**：App 內的風格切換、`AppState.theme`、另外 3 種風格套進 App、8 張截圖交付。

> 由「APP UI 設計與風格選擇」session 產出。目的：把目前功能完整但樣式樸素的 SwiftUI 介面，
> 重新設計成 **4 個可切換的完整風格**，使用者之後會看實機截圖選一個。
> **只做視覺皮層，不動任何功能／邏輯／binding／引擎呼叫。** 所有現有行為必須 100% 保留。

參考圖來源歸納：
- 暖色編輯風（圖1 MINDPALACE／圖2 Litverse／圖3 CLASSICS）→ 奶油紙底、燒橘強調、襯線標題＋等寬數據。
- 植物/菇地圖圖鑑（圖5）→ 就是我們的場景：地圖 chrome、等寬標籤、自然感標籤列。
- 實驗室藍圖（圖6 333 Lab）→ 灰紙、全等寬、綠色技術註記、座標代碼、對位記號。
- 手繪塗鴉（圖4 gnome／圖7 Jackie）→ 墨線塗鴉、格線/筆記本紙、俏皮等寬字。
- 雜誌編排（圖8 JAN／圖9 TETRAD）→ 卡其底、細黑線分隔、高對比襯線、數字強調。

---

## 0. 實作架構（重要，先讀）

**不要把 ContentView 複製 4 份。** 用一套 theme token 系統，一棵 view tree 讀 token：

1. 新增 `Theme.swift`：
   ```swift
   enum AppTheme: String, CaseIterable, Identifiable, Codable {
       case fieldGuide   // A 田野圖鑑
       case lab          // B 實驗室標本
       case sketch       // C 咕咕狗塗鴉本
       case editorial    // D 編輯部排版
       var id: String { rawValue }
       var label: String { … }   // 「田野圖鑑 / 實驗室 / 塗鴉本 / 編輯部」
   }

   struct ThemeTokens {
       // 顏色
       let canvas, panel, panelAlt, ink, inkSoft, border: Color
       let accent, accentSoft, success, warning: Color
       // 字體（用 helper 回傳 Font，見各風格）
       // 度量
       let radius: CGFloat        // 卡片圓角
       let borderWidth: CGFloat
       let badgeShape: BadgeShape // .capsule / .tag / .sticker / .hairline
       // …可依需要擴充
   }
   ```
   提供 `static func tokens(for: AppTheme) -> ThemeTokens`，與字體 helper：
   `display(_:) / heading(_:) / body(_:) / mono(_:) / label(_:)`（回 `Font`）。

2. `AppState` 加 `@Published var theme: AppTheme`，用 `UserDefaults` 持久化（key `ui.theme`，預設 `.fieldGuide`）。
   透過 `environment` 或 `EnvironmentObject` 讓所有元件拿得到 `state.theme` / tokens。

3. **頂端列右側加一個「風格」切換**（小 Picker 或 Menu，綁 `state.theme`）。
   讓使用者能即時切換 4 風格並各自截圖——這是這次交付的核心流程。切換要即時反映、不需重啟。

4. 把現有的共用 chrome 抽成「吃 theme token」的元件，全部 4 風格共用同一組元件、只是 token 不同：
   | 現有 | 改成 |
   |------|------|
   | `GroupBox("標題")` | `ThemedCard(title:)`（含 themed section header） |
   | 頂端 `Picker(.segmented)` 模式切換 | `ThemedTabBar`（themed segmented） |
   | `Toggle`（尺寸複選） | `ThemedCheck` |
   | `Picker(.radioGroup)`（空位） | `ThemedRadio` / themed segmented |
   | `Button(.borderedProminent)` | `PrimaryButton` |
   | 其它小 `Button` | `SecondaryButton` / text button |
   | 尺寸 Capsule 徽章 | `ThemedBadge(size:)` |
   | 空位 `Label`（綠勾/橘人） | `StatusChip`（success/warning） |
   | 縮圖外框 | `ThemedThumbFrame` |
   | 結果標題＋計數 | themed heading |
   | `LogView` | themed console |
   | 空狀態 mushroom icon | themed 空狀態插圖 |
   | 視窗底色 | `tokens.canvas` |

5. **字體全部用 macOS 內建、不綁外部字型**（綁不到會整個壞）：
   - 襯線：`Font.system(.title, design: .serif)`（New York）；D 的高對比可用 `.custom("Didot", size:)`（macOS 內建）。
   - 等寬：`Font.system(design: .monospaced)`（SF Mono）。
   - 圓體/手感：`Font.system(design: .rounded)`。
   - ⚠️ 手寫英文字型（Noteworthy/Bradley Hand）**只對拉丁字有效，中日文會 fallback**。C 風格的中文標題一律用 `.rounded`，手寫字型只用在純英文點綴（例如右上角裝飾字）。

6. **每個風格都要做完整**（不是只換底色）：卡片、徽章、按鈕、tab、縮圖框、log、空狀態都要到位，
   否則切過去會看起來半成品。寧可 4 個都紮實，也不要加第 5 個。

---

## A. 田野圖鑑 Field Guide（🌿 推薦預設，最貼主題）

> 參考圖 1 / 2 / 3 / 5。暖色奶油紙＋燒橘，像一本「採菇田野筆記」。因為 App 本來就是在地圖上找菇，
> 這個方向最切題也最耐看，建議設為預設 `.fieldGuide`。

**氛圍**：類比感、紙本圖鑑、溫暖、可靠。
**配色**
| token | hex |
|-------|-----|
| canvas | `#EFE6D0` |
| panel | `#F6EFDD` |
| panelAlt | `#E7DBBE` |
| ink | `#241E14` |
| inkSoft | `#6B5E46` |
| border | `#CBB98C` |
| accent（橘） | `#DC5A1E` |
| accentSoft | `#F2D9C0` |
| success（橄欖綠=沒人打/有空位） | `#5E6E39` |
| warning（赭=有人打） | `#C6841F` |

**字體**：標題＝襯線（New York/Georgia），可小標題小型大寫字距放寬；資料（座標、點數、檔名、進度）＝等寬；內文＝系統。
**度量**：卡片圓角 8、邊框 1px 暖棕 `border`。section header 用襯線小標＋底部一條 `border` 細線。
**元件細節**
- `ThemedCard`：`panel` 底、1px `border`、圓角 8；標題襯線 13–15pt bold、ink。
- `ThemedBadge`：膠囊，巨大＝`accentSoft`底/`accent`字，一般＝`success` 20% 底/`success`字。
- `PrimaryButton`：實心 `accent`、白字、圓角 6；hover 稍深。
- `StatusChip`：沒人打＝橄欖綠圓點＋「沒人打（N 空位）」；有人打＝赭色人像。
- 縮圖框：1px 暖棕細框、圓角 6。
- 頂端 tab：膠囊底 `panelAlt`，選中膠囊 `accent`＋白字。
- Log：`panel` 稍深底、等寬 `inkSoft` 字。
- 空狀態：襯線一句「選一個資料夾，按『開始掃描』。」＋線描菇插圖（SF Symbol `mushroom` 染 `inkSoft` 即可）。

---

## B. 實驗室標本 Lab Schematic（🔬 最有個性、最 techy）

> 參考圖 6（333 Lab）。灰紙＋全等寬＋綠色技術註記。把「找到的每顆菇」當成一份**標本紀錄**，
> 配座標代碼、對位記號、括號裝飾。資料密度高、工程感強。

**氛圍**：實驗儀器、野外調查、精密、冷靜。
**配色**
| token | hex |
|-------|-----|
| canvas | `#E7E7E3` |
| panel | `#F0F0EC` |
| panelAlt | `#DBDBD5` |
| ink | `#1A1C19` |
| inkSoft | `#5C6159` |
| border | `#9FA69B`（髮絲線） |
| accent（技術綠） | `#2F6E45` |
| accentSoft | `#D4E4D8` |
| success | `#2F6E45` |
| warning（警示橘=巨大/滿人） | `#C85A26` |

**字體**：**全等寬**（SF Mono）。標籤一律大寫、字距放寬 0.5–1pt。數字是主角。
**度量**：卡片圓角 2–3、**1px 髮絲框**；四角加「對位小刻度」（像 ⌐ 角標）或 `[ ]` 括號；分隔用等寬虛線 `─ ─ ─`。
**元件細節**
- `ThemedCard`：`panel`、髮絲框、標題 `[ 區塊名 ]` 大寫等寬，右上角可放一組假代碼如 `TX-03`。
- 每顆菇/每列結果給一個**標本代碼**：`MH-01`、尺寸 `GIANT/NORMAL`、空位 `FREE·3`，全大寫 tag（方角、1px 框）。
- `ThemedBadge`：方角 tag，巨大＝`warning` 框/字，一般＝`accent` 框/字。
- `PrimaryButton`：`accent` 框線按鈕（或實心綠小圓角）、文字大寫 `▸ START SCAN`。
- `StatusChip`：`FREE 5` 綠、`BUSY N≥5` 橘；用等寬。
- 縮圖：轉**灰階＋顆粒/半調**感（可用 grayscale + 疊一層很淡的雜訊/掃描線 overlay），1px 髮絲框，左上角貼代碼。
- 頂端 tab：方框分段、選中反白（ink 底白字）。
- 進度：做成儀表讀數 `PROGRESS 12/240 · PRUNED 5 · CUR 25.033,121.565`，全等寬。
- Log：偏深底（`#1A1C19` 的 8–10% 或直接深灰）＋綠色等寬字，像 terminal。
- 空狀態：`// NO SPECIMEN LOGGED` 等寬註解風。

---

## C. 咕咕狗塗鴉本 Sketchbook（✏️ 俏皮、個人化，吃 App 的名字哏）

> 參考圖 4 / 7。手繪墨線＋筆記本紙。App 叫「咕咕狗撿菇」——這風格就放一隻**塗鴉小狗**叼著菇的 mascot。
> 暖紙底＋靛藍墨線＋珊瑚色點綴，友善、像自己的採菇手帳。個人使用的 App 很適合。

**氛圍**：手帳、俏皮、親切、個人。
**配色**
| token | hex |
|-------|-----|
| canvas | `#F1EBDA`（疊很淡的點陣/方格 overlay，像筆記本） |
| panel | `#FBF8EF` |
| panelAlt | `#EDE5D0` |
| ink（靛藍墨） | `#2B2A8C` |
| inkSoft | `#6E6DA8` |
| border | `#2B2A8C`（約 1.5px，手感；可用 dashed 或微圓不規則） |
| accent（珊瑚） | `#F05A38` |
| success | `#3E8E5A` |
| warning | `#F0932B` |

**字體**：中文標題＝`.rounded` bold（手感圓體）；內文/資料＝等寬；純英文點綴可用手寫字型。
**度量**：卡片圓角 14、墨線框（1.5px，靛藍）；分隔用**手繪虛線**；允許元素輕微旋轉（±1–2°）做貼紙感。
**元件細節**
- `ThemedCard`：`panel`、靛藍 1.5px 框、大圓角 14；標題旁放小塗鴉 icon（菇/狗/放大鏡）。
- `ThemedBadge`：**貼紙/紙膠帶感**——巨大＝珊瑚底白字、一般＝綠底白字，輕微旋轉。
- `PrimaryButton`：圓角 12、珊瑚實心白字 或 靛藍粗框；按下去像蓋章。
- `StatusChip`：手繪勾勾（沒人打）／小人塗鴉（有人打）。
- 縮圖框：手繪不規則框、圓角 12。
- 頂端 tab：圓角膠囊、選中珊瑚底。
- 空狀態／頂端：**塗鴉小狗叼菇** mascot（用 SwiftUI `Path`/SF Symbols 組，或簡單 inline SVG-like 線條；不用外部素材）＋一句「咕咕狗還沒撿到菇，選個資料夾開工！」
- Log：方格紙底＋靛藍等寬字。

---

## D. 編輯部排版 Editorial（📰 精緻、留白、高級感）

> 參考圖 8 / 9。卡其底＋奶油卡片＋**細黑髮絲線**分隔＋高對比襯線。數字（座標/點數）放大當主角。
> 克制、留白多、像設計雜誌或精品目錄。想要「這 App 看起來很貴」選這個。

**氛圍**：雜誌、精品目錄、精緻、克制。
**配色**
| token | hex |
|-------|-----|
| canvas | `#C9BC9A`（卡其畫布） |
| panel | `#F4EFE3`（奶油卡片） |
| panelAlt | `#E9E1CE` |
| ink | `#15110B` |
| inkSoft | `#5A5342` |
| border | `#15110B`（**1px 高對比細黑線**，低不透明度亦可） |
| accent（牛血紅，極克制） | `#7E2E1C` |
| accentSoft | `#E7D8CC` |
| success | `#4A5E3A` |
| warning | `#9A5A1E` |

**字體**：標題＝**高對比襯線**（Didot/New York）放大；標籤＝小型大寫、字距大；資料可用等寬但壓小。
**度量**：圓角 2（近直角）；**用 1px 細黑線分隔區塊**（不是卡片陰影），留白大、padding 足。
**元件細節**
- `ThemedCard`：奶油 `panel`、細黑框或乾脆無框只靠細線分隔；標題大襯線、下方一條細黑線。
- 座標/點數做**編輯式數字強調**（例：座標用較大襯線或等寬，點數放大）。
- `ThemedBadge`：**髮絲外框**小 tag、小型大寫（`GIANT` / `NORMAL`）。
- `PrimaryButton`：細黑框/文字按鈕（底線 hover，參考圖 3「Shop Now →」、圖 8 底線）；主要 CTA 可填牛血紅。
- `StatusChip`：小型大寫文字＋細線，沒人打＝綠字、有人打＝warning 字。
- 縮圖框：1px 細黑框、直角。
- 頂端 tab：細線分段、選中加底線或填 ink。
- Log：奶油底、壓小的等寬 inkSoft。
- 空狀態：大留白＋一句襯線「尚無結果」。

---

## 交付與截圖要求（請回傳給本 session）

1. 4 個風格都實作完、可在頂端「風格」切換即時套用。
2. **每個風格各截 2 張**（共 8 張）：
   - (a) **大範圍搜尋**模式：左側「選範圍」有展開的地區清單＋「巡座標掃描」，**右側結果面板請放幾筆假資料/或真的掃到的結果**（縮圖＋座標＋尺寸徽章＋空位 chip），這樣才看得出徽章/chip/縮圖的樣式。
   - (b) **框選找菇**模式：顯示地圖佔位卡＋尺寸/空位篩選。
   - 若右側難有真實結果，可暫時塞 2–3 筆 mock `ResultItem` 僅供截圖（截完可移除）。
3. 視窗維持可用大小（≥ 940×620）。深淺色都以 token 控制、不要靠系統 dark mode。
4. **把 8 張截圖回傳給「APP UI 設計與風格選擇」session**（用 SendMessage，附每張對應哪個風格＋哪個模式）。
5. 編譯方式：`cd app && ./build_app.sh && open GuguDogMushroom.app`（或 `swift build && swift run`）。

有任何 token/元件不確定的地方，直接問本 session，不要自行大改功能。
