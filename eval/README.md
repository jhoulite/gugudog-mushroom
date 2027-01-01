# 偵測評估集

量測 `engine/detect.py` 抓活動菇的準確度，並在改動後檢查有沒有退步。結果見 [REPORT.md](REPORT.md)。

```bash
python3 eval/run_eval.py                      # 和基準比，退步則 exit 1
python3 eval/run_eval.py --widths 552,1440    # 加測不同解析度（約 25 秒）
python3 eval/run_eval.py --update-baseline    # 接受目前結果為新基準
python3 -m unittest discover -s eval/tests    # 指標本身的測試
```

## 組成
28 張圖、52 顆標註的活動菇。各月用各自凍結的設定評估，之後重新校準不會影響舊月份的數字。

- `field`：實際掃描的截圖，最接近真實表現，但只有 17 張。
- `reference`、`calibration`：開發或校準時用過的圖，**分數會偏樂觀**。

## 限制（引用數字前必看）
- 樣本太少，差一顆就差十幾個百分點，不適合當成「準確率」對外宣稱。
- 只測 `detect.analyze` 找菇，**不含**掃描流程的畫面判斷（`engine/screen_state.py`）。所以 `oct_02_popup`、`oct_08_walkview`（舊的 Mac 視窗截圖）仍列為失敗；現在掃描遇到同類畫面會先被擋下。
- 掃描時只保存「符合」的截圖，所以漏抓的畫面幾乎沒被收進來，召回率可能高估。
- **對圖片壓縮敏感**：`oct_14_ordinary` 重新壓成一般畫質的 webp 後，會多一個誤報（2026-12-27 發現，還沒修）。改圖請用無失真格式，並重跑評估。
- 11 月沒有校準樣本以外的圖。
- 12 月 `field` 的 3 張雖沒參與校準，但修演算法時看過，不是全新的測試。其中 2 張又和校準圖在同一地區、有重複的菇。
- 1 月 `field` 的 4 張沒參與校準，但 `jan_01`、`jan_02` 修演算法時看過；`jan_05`、`jan_06` 是改完才掃的，不過和 `jan_01` 在同一地區。
- 標註由 Claude 看圖完成，**尚待人工複核**。

## 新增案例
1. 圖放 `images/`，在 `labels.json` 加一筆。先看圖標註，再跑偵測，避免被結果影響。
2. 座標以圖寬 1080 計，標在帽子中心。`people` 是人數；被裁切或擋住、無法判斷的放 `ignore`。
3. `view`：鳥瞰地圖填 `map`，其他畫面填 `other`。
4. 跑 `--update-baseline`。優先補「沒有菇」和「有 1～3 人」的實掃畫面。
