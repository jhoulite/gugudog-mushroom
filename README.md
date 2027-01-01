# 咕咕狗撿菇 GuguDog Mushroom

**A self-calibrating computer-vision tool with an evaluation harness and an MCP server.** It scans game-map screenshots from Pikmin Bloom, finds the current month's event mushrooms, reads how many players have joined, and lists the ones that are still open. SwiftUI app · Python / OpenCV · Vision OCR · MCP.

一個 macOS App：自動巡掃地圖截圖，找出「還可以打的當月活動菇」並記下位置。個人專案。

![偵測結果：圈出活動菇，標示尺寸與剩餘空位](docs/images/detection.jpg)

*偵測結果。綠色是沒人打（空位 5/5），橘紅色是有人打；左圖裡的一般菇、右圖裡的藍菇和紅菇都不是當月活動菇，正確略過。右圖的巨菇人數讀不出來，會標成「未知」，不會猜一個數字。*

## 要解決的問題

- 活動菇**每個月換一種長相**，寫死規則或固定模型，下個月就失效。
- 每次換新，手上只有**兩三張截圖**可用，不夠訓練模型。
- 掃描時會遇到彈窗、步行畫面、地圖偏移。誤判成「沒有菇」，就會把好的座標刪掉。

## 做法

```mermaid
flowchart LR
  A[選範圍<br/>框選或地區清單] --> B[逐點模擬定位<br/>並擷圖] --> C{畫面是<br/>置中的地圖？}
  C -- 不是 --> D[自動調整後重試<br/>有彈窗就保留座標] --> B
  C -- 是 --> E[OpenCV 找菇<br/>Vision OCR 讀人數] --> F[SwiftUI App<br/>結果清單與歷史]
  G[當月截圖] --> H[校準] --> I[候選設定] --> J[評估集比對] --> K{人工同意？}
  K -- 同意 --> E
```

### 1. 用兩三張截圖重新校準
[`engine/calibrate.py`](engine/calibrate.py) 從當月樣本學出顏色、鑲邊和尺寸門檻，存成設定檔，不用改程式。不訓練模型，是因為樣本太少，而且規則式的錯誤查得出原因。

### 2. 評估集：改了有沒有變好，用數字回答
[`eval/`](eval/) 有 28 張圖、52 顆標註，會和基準比較，退步就回傳失敗。

它實際擋下過一次錯誤：12 月第一次校準的候選設定，在沒看過的圖上漏抓 1 顆、誤報 3 顆，所以沒有套用。換一張樣本重算，結果幾乎相同，確認問題在演算法（例如菇柄和帽子同色，面積算錯），改用帽緣特徵重寫後才套用。

| 組別 | 圖 | 活動菇 | 抓到 | 漏抓 | 誤報 |
|---|---|---|---|---|---|
| 10 月・實際掃描 | 10 | 7 | 5 | 2 | 2 |
| 10 月・參考圖 | 4 | 6 | 4 | 2 | 1 |
| 11 月・校準用圖 | 3 | 10 | 8 | 2 | 0 |
| 12 月・校準用圖 | 2 | 4 | 4 | 0 | 0 |
| 12 月・實際掃描 | 3 | 9 | 9 | 0 | 0 |
| 1 月・校準用圖 | 2 | 9 | 8 | 1 | 0 |
| 1 月・實際掃描 | 4 | 7 | 7 | 0 | 0 |

**這些數字的限制**：樣本很少，不能當成準確率。12 月和 1 月的實際掃描圖，多數在改演算法時看過，不是全新的測試。標註由 AI 看圖完成，尚待人工複核。已知弱點是夜間地圖會漏抓有人打的菇。完整說明見 [eval/README.md](eval/README.md) 和 [eval/REPORT.md](eval/REPORT.md)。

### 3. MCP server：讓 Claude 操作，但不能自作主張
[`mcp_server/`](mcp_server/) 提供 10 個工具，可以用自然語言分析截圖、查歷史、校準和評估。

- **先評估、再同意、才套用**：校準只產生候選設定，套用是另一個標示為「有破壞性」的工具，而且會先備份。（App 裡的校準按鈕目前還是直接套用，尚未接上這個流程。）
- **限制讀取範圍**：只能讀指定資料夾，擋掉 `..` 和符號連結；個人截圖資料夾要明確開放。
- **不確定就說不確定**：讀不出的人數回傳 `null`，並提供標註圖讓模型親自核對。
- **不提供**任何改定位或操作遊戲的工具。

### 4. 不確定時，選擇不會造成損失的做法
掃描前先用按鈕圖案確認畫面（[`engine/screen_state.py`](engine/screen_state.py)）。只有確定「在地圖上，而且沒有菇或已經爆滿」才刪座標；彈窗、定位失敗、判斷異常一律保留。

## 開發方式

需求、介面設計、實機測試與驗收由我負責，程式碼和文件主要由 Claude Code 依我的指示撰寫。為了讓多個 AI session 接力開發，專案用文件維持共同的脈絡：

- [HANDOFF.md](HANDOFF.md)：進度、決策原因、踩過的坑，每個新 session 先讀這份
- [SESSION_COORDINATION.md](SESSION_COORDINATION.md)：多個 session 同時改程式時的規則
- [PHASE2.md](PHASE2.md)：掃描流程的實測筆記

## App

![咕咕狗撿菇主畫面](docs/images/app.jpg)

- **框選找菇**：在地圖上拉一個範圍掃描，可以排除海上
- **大範圍搜尋**：內建日本、台灣、德國、澳洲共 3,363 個小地區，可搜尋、可多選
- **篩選**：巨大／一般、沒人打／還有 2 個以上空位
- **結果與歷史**：縮圖、座標、尺寸、空位
- **啟動檢查**：確認環境，並把地圖調到可以掃描的狀態

介面風格「塗鴉本」的配色、字級與元件規格見 [app/design/](app/design/)。

## 安裝

需要 Apple 晶片的 Mac、macOS 13 以上、約 15 GB 可用空間。

### 1. 下載 Android Studio

皮克敏在 Android 虛擬手機裡執行，所以要先有 Android Studio：

1. 到 [Android Studio 官網](https://developer.android.com/studio)下載並安裝。
2. 打開一次，照預設值完成初次設定，就可以關掉。之後不用再開它。

另外需要 [Python 3.12 以上](https://www.python.org/downloads/)，以及 Xcode Command Line Tools（執行 `xcode-select --install`）。

### 2. 安裝咕咕狗

```bash
git clone https://github.com/jhoulite/gugudog-mushroom.git && cd gugudog-mushroom && ./setup.sh
```

[`setup.sh`](setup.sh) 會準備好所有東西：Python 環境、文字辨識工具、虛擬手機，並打包、打開 App。缺少什麼會直接告訴你，也可以重複執行。過程中會從 Google 下載 Android 系統，出現授權條款時，同意請輸入 `y`。

### 3. 在虛擬手機裡下載皮克敏

1. 在咕咕狗上方按「**開啟虛擬手機和皮克敏**」，虛擬手機會打開 Play 商店。
2. 登入你的 Google 帳號。
3. 回到咕咕狗，按「**到 Play 商店安裝皮克敏**」，在虛擬手機裡安裝 Pikmin Bloom。
4. 打開遊戲，登入並允許定位。
5. 在咕咕狗按「**重新檢查**」，看到「準備完成」就可以開始掃描。

之後每次只要打開咕咕狗，按「開啟虛擬手機和皮克敏」就好。

> 虛擬手機的設定在 [`engine/avd_config.ini`](engine/avd_config.ini)，只有記憶體、鍵盤這類硬體設定。Google 和遊戲的登入資料只存在你自己的電腦，不在這個專案裡。
>
> 活動菇每個月不同，目前校準到 1 月的「華麗蘑菇」。新的月份要先校準才掃得到。

### 只想看 App 或跑測試

不需要 Android Studio：
```bash
./setup.sh --no-phone
```
```bash
(cd engine && venv/bin/python -m unittest discover -s tests) && python3 eval/run_eval.py
```
MCP server 的安裝見 [mcp_server/README.md](mcp_server/README.md)。

## 資料夾

| 位置 | 內容 |
|---|---|
| [`engine/`](engine/) | 偵測、校準、畫面判斷、掃描腳本 |
| [`eval/`](eval/) | 評估集與報告 |
| [`mcp_server/`](mcp_server/) | MCP server |
| [`app/`](app/) | SwiftUI App 與設計文件 |
| [`reference/`](reference/) | 座標表、活動菇樣本 |
| [`docs/`](docs/) | 各功能說明；規格見 [SPEC.md](SPEC.md) |

## 資料來源

座標表由以下資料產生，使用時請遵守各自的授權：

- 道路、德國行政區界：© [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors（ODbL），經 Geofabrik、Nominatim 取得
- 日本市區町村界：[niiyz/JapanCityGeoJson](https://github.com/niiyz/JapanCityGeoJson)、[dataofjapan/land](https://github.com/dataofjapan/land)
- 台灣鄉鎮市區界：內政部，經 [kiang/taiwan_basecode](https://github.com/kiang/taiwan_basecode) 取得
- 澳洲地區界與人口：Australian Bureau of Statistics
- 陸地範圍：[Natural Earth](https://www.naturalearthdata.com/)（公眾領域）

## 聲明

非官方的個人學習專案，和 Nintendo、Niantic、Google 沒有關係，也沒有商業用途。遊戲畫面的權利屬於原權利人，這裡只保留測試與評估需要的截圖。掃描功能會模擬定位，可能違反遊戲的服務條款，帳號有被停權的風險。
