# app/design — UI 風格設計

App 的視覺風格探索與選定。規格見 `../DESIGN_DIRECTIONS.md`，字級與色碼見 `TYPE_COLOR_SPEC.md`。最後更新 2026-12-27。

## ✅ 選定方向：C 塗鴉本（Sketchbook）— 2026-10-08

使用者（前介面設計師）從 4 個候選中選定 **C 塗鴉本**；**A 田野圖鑑**保留為備案。

- **C 塗鴉本**：筆記本紙底、靛藍墨線、珊瑚點綴；框線走**手繪感**（mockup 用 rough.js，App 用原生 `RoughRoundedRect`；細微抖動＋粗細不一）；貼紙徽章（微旋轉）、圓體標題、蓋章感按鈕。
- ⚠️ **mascot 小狗由使用者自己畫**（本人是設計師，狗狗要親手畫）→ mockup 內是佔位，App 裡還沒放。App 圖示是另一件事，已用使用者提供的狗狗特寫（`../icon/`）。
- **A 田野圖鑑（備案）**：奶油紙＋燒橘＋New York 襯線＋精準細框。

## 檔案

- `TYPE_COLOR_SPEC.md` — 字級表、色碼表、元件配色。
- `style_mockup.html` — **A/C 兩風格的完整介面 mockup**（HTML 設計稿）。線上可編輯版 Artifact：
  https://claude.ai/artifact/Q7TMFjXHT6j9bGxxwLqQxR
  - 每個風格是「固定外觀的 App 視窗截圖」（不隨檢視者深淺色翻轉）；外層頁面才隨深淺色。
  - 字體用 macOS 系統字（`ui-serif`=New York、`ui-rounded`=SF Rounded、`ui-monospace`=SF Mono），與 SwiftUI App 一致。
  - C 的手繪框線用 rough.js（jsDelivr CDN），載入失敗會退回靛藍虛線框。
- `preview/ThemePreview.swift` + `preview/RenderMain.swift` — **用 SwiftUI `ImageRenderer` 離線把風格渲染成 PNG** 的工具（最早的 4 風格預覽就是這樣出的，不開 GUI、不碰 App 本體）。
- `preview/preview_*.png` — 4 風格的 SwiftUI 渲染預覽（fieldGuide / lab / sketch / editorial）。

### 重新渲染 SwiftUI 預覽 PNG

```bash
cd ../Sources/GuguDogMushroom
swiftc -O Theme.swift ThemedComponents.swift \
  ../../design/preview/ThemePreview.swift ../../design/preview/RenderMain.swift \
  -o /tmp/render_previews
/tmp/render_previews <輸出資料夾>
```

## App 裡的實作

- `../Sources/GuguDogMushroom/SketchSkin.swift` — **C 塗鴉本的皮**：`.sketchSkin()`、色票 `CC`、手繪框與自訂元件。
- `../Sources/GuguDogMushroom/Theme.swift` — `AppTheme`（4 風格）+ `ThemeTokens`（各風格完整配色/字體/度量）+ 透過 `@Environment(\.theme)` 傳遞。
- `../Sources/GuguDogMushroom/ThemedComponents.swift` — 吃 token 的共用元件。主畫面實際用到 `ThemedBadge`、`StatusChip`，其餘給預覽工具用。

## 狀態

✅ C 塗鴉本已於 2026-10-11 套進 App。還沒做的只剩介面裡的 mascot 小狗，等使用者畫好再放。
