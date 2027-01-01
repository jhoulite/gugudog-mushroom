# 階段 2：自動巡座標（取代 Surroga）— 實測筆記

> 這份記錄「設定位」這段**實測踩坑**得到的可用流程與坑，給下個 session / 寫掃描迴圈用，別重新推導。
> 最後更新：2026-12-27。
>
> ⚠️ **定位方式已更新（2026-10-07）**：改用 **ADB `cmd location` 測試供應器**（`loc_setup.sh` + `loc_move.sh`），
> **不再需要 GPS飛粒菇**，每點約 14s（原本飛粒菇 ~22s）。見「## 1.5 快速定位」。
> **第 2～5 節是舊的飛粒菇做法**（`set_gps.sh`），只保留作紀錄/備援，一般情況不用讀。

---


> ⚠️ **2027-01-01 起改用 Android Studio 模擬器**（虛擬手機 `GuguDog_Pixel2`）。BlueStacks 更新後，皮克敏走完 logo 就黑畫面，已移除。
> 改定位、擷圖的做法不變，只換了 adb 和裝置（見 `engine/device.sh`）；虛擬手機的設定見 `docs/STARTUP_CHECK.md`。下文提到 BlueStacks、`hd-adb`、127.0.0.1:5555、`BS_ADB` 的都是舊環境紀錄。

## 0. 一句話

**完整巡座標迴圈已串好且驗證**：`engine/scan_coords.sh <coords.txt>` 對每個座標 設定位→截圖→確認畫面→辨識→符合存檔、沒菇刪點。
底層定位 = `engine/loc_move.sh <lat> <lon>`（ADB cmd location，**不用飛粒菇**），每點約 **14 秒**。
檔案：`loc_setup.sh`、`loc_move.sh`、`scan_coords.sh`、`scan_filter.py`、`screen_state.py`、`pikmin_ready.py`（`set_gps.sh`、`winbounds`=舊飛粒菇法，備援）。

---

## 1. 環境事實

- **GPS App**（舊做法才用）：GPS飛粒菇，package = `com.r793030.gpsverygood`，主 Activity `.MainActivity`。
- **BlueStacks ADB**：**已開**。內建 adb = `/Applications/BlueStacks.app/Contents/MacOS/hd-adb`；emulator 連接埠 **127.0.0.1:5555**（Android 13；解析度現為 **1440×2560**，2026-10-21 前是 1080×1920）。
  - 連線：`hd-adb connect 127.0.0.1:5555` → `hd-adb -s 127.0.0.1:5555 ...`
- **BlueStacks 視窗**（舊做法才需要）：擁有者名 `BlueStacks`；實測在螢幕 (3102,34)、**528×914 點**（Retina 2x → 截圖 1056×1828 px）。**會移動，要動態取**（`engine/winbounds`）。
- **冷啟動**：開 BlueStacks 視窗約 3s 出現、約 10s 載好。
- **Pikmin Bloom**：package `com.nianticlabs.pikmin`，主 Activity `com.nianticproject.ichigo.IchigoUnityPlayerActivity`。

---

## 1.5 快速定位（ADB `cmd location`，取代飛粒菇）★現用

**不用 GPS飛粒菇、不用剪貼簿、不用彈窗。** 用 Android 內建 `cmd location` 測試供應器直接灌座標。

### 一次性設定（每次 BlueStacks 重開後）：`loc_setup.sh`
```
adb shell appops set com.android.shell android:mock_location allow
# gps / network / fused 三個都要建（Pikmin 讀 fused！）
adb shell cmd location providers add-test-provider <gps|network|fused>
adb shell cmd location providers set-test-provider-enabled <p> true
```

### 每點設位：`loc_move.sh <lat> <lon> [等待秒數]`（純等待版，實測 5 連點全對，~14s/點）
```
1) 三個供應器都 set-test-provider-location <p> --location lat,lon --accuracy 1
2) 留在 Pikmin 內等待 <等待秒數>（預設 11、下限 10），期間每 2 秒重送一次座標：
   Pikmin 前景時約每 5~8 秒自己輪詢系統定位、地圖自動跳過去+recenter、菇標記載好。
   ★ 不回 BlueStacks 桌面、不背景→前景 toggle、不呼叫 open -a BlueStacks → 完全不搶 macOS 焦點，可邊掃邊做別的事。
```
> 2026-10-13 改為純等待版（之前是 ADB home→relaunch toggle，~12s/點，但會短暫把 Pikmin 切到桌面）。toggle 版的備份檔已不存在，要用得重寫。

### 這段的關鍵坑（都踩過）
1. **一定要含 `fused` 測試供應器 + `--accuracy 1`**。BlueStacks 自己會注入一個「真 GPS」(hAcc=1.0, 有衛星數)，
   Pikmin 讀的是 fused，若只設 gps/network、或精度差(hAcc=100)，fused 會採 BlueStacks 的真 GPS → 位置不會變。
   （BlueStacks 偶爾會「收回」gps 測試供應器 → loc_move 偵測 fused 不符時會自動重搶。）
2. **純等待的收斂時間下限 ~9 秒**。實測逐秒追蹤：t=6s 畫面常還「延遲一拍」（停在上一個點，甚至顯示上一點的菇）→
   連續掃描會漏點；**t≥9s 才穩定正確**（5 連點在 t=9/12/15s 都對上 ground truth）。故 loc_move 等待下限鎖 10s、預設 11s。
   先前誤以為「純等待不可靠、必須 toggle」是因為當時只等 3~4 秒（太短）。
3. **不需要 onResume／不用背景→前景**。Pikmin 前景時會自己輪詢定位把畫面更新過去，只要等夠久（見上）即可。
   （`adb emu geo fix`、串流灌仍無效；真正有效的是 set-test-provider-location + 等 Pikmin 自己輪詢。）
4. **移動後 Pikmin 更新定位時會自動把視角 recenter 到新位置**，但**前提是地圖本來就置中**。地圖被拖開（右下出現「準心」鈕）時
   不會跟著座標走（實測等 30 秒也不動），按準心鈕才會跳過去。掃描和剪枝已會自動處理（2026-12-26）。
5. **`loc_setup.sh` 重建供應器後，遊戲會漏接第一次設位**：只送一次的話等 60 秒也不動，但 `dumpsys` 的 fused 已經是新座標、腳本也回 OK。
   所以等待期間要重送；驗證要看截圖，不能只看 `dumpsys`（2026-12-26 實測）。
6. **截圖前要等菇標記載好**（遠跳 ~6s；相鄰點有快取較快）。用 `adb dumpsys location | grep fused` 可看 provider 座標（但不代表遊戲畫面有動，見第 5 點）。
7. `adb emu geo fix` **無效**（BlueStacks 不是標準 AVD，沒 emulator console）。

---

## 2. 【舊】設 GPS 的可用配方（set_gps.sh 做的事）

視窗相對座標（點；校準於 528×914 視窗）：

| 動作 | 視窗相對 (x,y) | 說明 |
|------|---------------|------|
| 停止 | (421, 857) | 固定定位中→待機；待機時點此無害 |
| 貼上 | (425, 663) | 讀 Android 剪貼簿填入欄位（會整個取代） |
| 開始固定定位 | (248, 814) | 待機時按；套用欄位座標為固定點（也是「更新固定位置」鈕的位置） |
| 知道了 | (406, 552) | 權限彈窗右下 |
| 返回模擬器首頁 | (513, 850) | 右下導覽列 ⌂（階段 2-1 用） |
| 開 GPS飛粒菇圖示 | (413, 381) | 首頁上的圖示（腳本改用 adb am start 更穩） |

**順序（關鍵）**：
```
adb am start com.r793030.gpsverygood/.MainActivity   # 前景化（不管之前在哪）
停止                                                  # 先停！（停止會重置欄位內部值）
pbcopy "lat, lon"  →  焦點循環同步  →  貼上           # 停止後才貼
開始固定定位  →（有時跳權限彈窗→知道了→再開始）→ 直到「固定定位中」
驗證：① 畫面「停止」鈕在不在（=真的固定定位中）② adb 比對座標正確
```

**驗證真實狀態 = 看畫面「停止」鈕（粉紅膠囊）在不在。** 截 BlueStacks 視窗，取停止鈕區域
（px `img[1686:1746, 790:900]`，2x 視窗）平均色：`r>200 且 r-b>15` = 粉紅 = 固定定位中；偏白 = 待機。

---

## 3. 【舊】飛粒菇踩過的坑

1. **剪貼簿：`pbcopy` → App「貼上」要「真正的焦點循環」才同步。**
   BlueStacks 的 Mac→Android 剪貼簿同步，要 **BlueStacks 真的失焦再得焦**才會把 Mac 剪貼簿帶進 Android。
   做法：`pbcopy` → `osascript tell Finder to activate`（切走）等 ~2s → `open -a BlueStacks`（切回）等 ~2.5s → 再按「貼上」。
   - ⚠️ 光 `open -a BlueStacks`（它已是前景時）**沒用**，不構成焦點轉移。
   - ⚠️ 只成功同步「第一次」然後卡住 = 沒做真正的焦點循環。

2. **「停止」必須在「貼上」之前。** 停止會把欄位內部值重置回目前固定點；若先貼再停，貼的值被洗掉。

3. **權限彈窗「模擬位置權限需要重新確認」是「有時」才跳**（不是每次）。跳了就要「知道了」關掉、再按一次「開始固定定位」。
   → 迴圈別寫死「按兩次」；要「按開始 → 檢查是否固定定位中 → 沒有就知道了 → 再按」直到確認。

4. **不能看 GPS App 的地圖/中心判斷成功。** 它的「中心」是地圖視角，不一定跟著固定點；定位針也可能停在舊視角。

5. **⚠️ `adb last mock location` 不能當「是否固定定位中」的判準（會假陽性）。**
   停止（待機）之後它仍會留著最後一次的座標值；甚至「開始固定定位」跳了彈窗、實際停在待機時，
   last-mock 也可能已是目標值。**曾因此讓 set_gps 回報成功、但畫面其實停在「待機」。**
   → 真實狀態一律看**畫面「停止」鈕在不在**（見第 2 節）；adb 只拿來**比對座標正確性**。
   （若要用 adb 判 active，可比對 mock 的 `et=` 時間戳有沒有持續前進，但較慢。）

6. **外部注入文字都沒用**（只改顯示、不改 App 內部座標；App 像是 Flutter）：
   - `adb shell input text` / 逐鍵 keyevent → 欄位顯示對、但「開始定位」仍用舊內部值。
   - cliclick 打字 → 被 Android 輸入法吃成中文亂碼。
   - BlueStacks Cmd+V → 無效。
   - `adb shell cmd clipboard set-text` → 這版「No shell command implementation」。
   → **唯一可行：焦點循環同步剪貼簿 + App 自己的「貼上」鈕。**

7. **腳本別假設 GPS飛粒菇已開在定位畫面** → 一律先 `adb am start` 前景化。

---

## 4. 【舊】set_gps.sh 用法

```bash
engine/set_gps.sh <lat> <lon>
# 成功：stdout 印 "OK <lat> <lon>"、exit 0；失敗 "FAIL ..."、exit≠0
# 進度/驗證訊息走 stderr
```
- 需求：BlueStacks 執行中、ADB 已開、`cliclick`、**venv(cv2)**（判斷停止鈕）、螢幕錄製+輔助使用權限。
- 內含 adb 連線、動態取視窗座標（`winbounds`）、焦點循環同步、「開始→檢查停止鈕→彈窗知道了→再開始」直到**固定定位中**，再用 adb **比對座標**（小數第 3 位），最多重試 3 輪。成功=「畫面固定定位中 且 座標正確」。
- 可用環境變數覆寫：`BS_ADB`（adb 路徑）、`BS_ADB_DEV`（裝置）。

---

## 5. 【舊】飛粒菇的效能

- 每點設 GPS 約 **15 秒**（焦點循環 ~4.5s + 狀態截圖檢查 + 各步 sleep）。比純 adb 驗證多 ~4s，換到「保證真的固定定位中、不假陽性」。
- 之後還要：開 Pikmin Bloom → 等載入 → 截圖 → detect.py 辨識，所以比現用做法慢很多。
- 驗證雙保險：**畫面停止鈕**（真的在固定定位中）+ **adb dumpsys**（座標正確）。

---

## 6. 完整巡座標迴圈（✅ 已串好、已驗證）

`engine/scan_coords.sh <coords.txt> [選項]` → 對每個座標：
```
loc_move.sh <lat> <lon>（純等待版）                   # ADB 設位 + 留在 Pikmin 內等它自己更新
 → adb exec-out screencap 擷取 Android 畫面            # ★不再用 winid+screencapture 抓 Mac 視窗
 → 確認畫面是置中的地圖（screen_state.map_problem）    # 不是 → pikmin_ready.py --fix-map 後重截；仍不行就保留座標
 → scan_filter.py（內部用 detect.analyze）篩尺寸+空位    # MATCH / NO（detect 內部先縮到 1080 寬再偵測）
 → 符合就把截圖存成 <lat>_<lon>.png → 下一點
```
選項：`--giant|--normal|--both`、`--slot noone|free2|any`、`--wait N`(預設 11，低於 10 會當成 10)、`--outdir DIR`、`--start N`、`--limit N`(續掃/小批測試用)。
每點約 **14 秒**，1,000 點約 4 小時，請從小範圍開始。

> ⚠️ **2026-10-21 修正（BlueStacks Air 解析度/擷圖）**：使用者換成 BlueStacks Air、Android 解析度改成 **1440×2560**，
> 且 Mac 視窗縮到 552px。舊版用 `screencapture -l<winid>` 抓到的是 552px 含外框的小圖 → 菇體像素 < detect 門檻 → **全部漏抓**（看起來像偵測壞了）。
> 兩個修正：①`scan_coords.sh` 改用 **adb screencap**（Android 原生畫面、無外框、不需 macOS 螢幕錄製權限）；
> ②`detect.py` 內部**先把畫面等比例縮到 1080 寬**（`CANON_W`）再偵測——所有面積門檻(MIN_ORANGE/GIANT_AREA/上下限)都是對 1080 調的，
> 不同解析度不先正規化就會漏抓或尺寸誤判(一般↔巨大)。兩修正讓偵測與 BlueStacks 解析度/視窗大小無關。
> ⚠️ 偵測仍需地圖**縮到最小**；放大時菇體過大一樣會漏（詳見下方坑）。

### Pikmin Bloom：到達「俯視地圖」與迴圈機制
- package `com.nianticlabs.pikmin`；啟動 `adb monkey -p com.nianticlabs.pikmin -c android.intent.category.LAUNCHER 1`。
- **冷啟動約 20s** → 進「首頁儀表板」（探險/步數/行事曆）。
- 到偵測要的俯視地圖：**點羅盤鈕 → 進 3D 步行視角 → 點地圖切換鈕 → 「鳥瞰風景」俯視地圖**。Android 座標（1440×2560）：羅盤 (719,2420)、地圖鈕 (790,2414)、步行鈕 (650,2414)、準心鈕 (1300,2419)、指北針 (1300,168)，定義在 `engine/screen_state.py`。
- ⚠️ 從步行切到地圖時，**預設不是最小縮放**，要再縮一次。
- ✅ **俯視地圖會保持**：換座標時地圖自動跟過去，不用每點重切（前提是地圖置中）。
- 地圖不用再手動切：App 啟動檢查會調好，掃描途中跑掉也會自動調回（見 `docs/STARTUP_CHECK.md`）。

### 這段的坑
- **⚠️ 擷圖改用 `adb exec-out screencap`**（Android 原生、解析度無關、無外框、不需螢幕錄製權限）。舊的 `screencapture -l<winid>` 抓 Mac 視窗，在 BlueStacks Air 小視窗下會漏抓（見上 2026-10-21 修正）。detect.py 內部會先縮到 1080 寬正規化。
- **⚠️ 縮放(zoom)會影響偵測**：detect 的面積門檻是對「標準鳥瞰縮放」調的；地圖放大 → 菇帽過大超過上限 → 漏抓。啟動檢查會把地圖縮到最小。掃描途中不直接量縮放，但手動縮放會讓準心鈕出現，所以會被當成沒置中而調回；**縮放後又自己按了準心鈕就不會被發現**，掃描時別去動地圖。
- **detect 只看得到「實心紅點(可打)」的活動菇**；被打/計時中的菇徽章是半圓計時，不是實心紅點 → 偵測不到 → 回報「無活動菇」。所以「無活動菇」= **沒有可打的**（不代表那裡完全沒菇）。
- 遊戲偶發彈窗（每日獎勵、「你還沒使用免費探測器」等）會蓋住地圖 → 該點沒掃到，但**座標會保留**，結束時會提醒有幾點沒掃到（2026-12-26 前會被誤判成沒菇而刪掉）。目前不會自動關彈窗。

### 還可優化
- 遊戲彈窗自動關閉。
- 框選範圍只留馬路附近的點（內建座標表已經做了）。
- 已完成：接進 App UI、人數 N 的 OCR。
