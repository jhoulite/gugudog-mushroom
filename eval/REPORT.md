# 偵測評估報告

由 `run_eval.py --update-baseline` 產生，請勿手改。樣本限制見 [README](README.md)。

| 組別 | 圖 | 活動菇 | 抓到 | 漏抓 | 誤報 | 精確率 | 召回率 | 尺寸 | 人數 | 畫面判斷 |
|---|---|---|---|---|---|---|---|---|---|---|
| 2026-10/field | 10 | 7 | 5 | 2 | 2 | 71% | 71% | 100% | 100% | 80% |
| 2026-10/reference | 4 | 6 | 4 | 2 | 1 | 80% | 67% | 100% | 50% | 100% |
| 2026-11/calibration | 3 | 10 | 8 | 2 | 0 | 100% | 80% | 100% | 100% | 100% |
| 2026-12/calibration | 2 | 4 | 4 | 0 | 0 | 100% | 100% | 100% | 100% | 100% |
| 2026-12/field | 3 | 9 | 9 | 0 | 0 | 100% | 100% | 100% | 89% | 100% |
| 2027-01/calibration | 2 | 9 | 8 | 1 | 0 | 100% | 89% | 100% | 100% | 100% |
| 2027-01/field | 4 | 7 | 7 | 0 | 0 | 100% | 100% | 100% | 86% | 100% |

整張圖是否該回報（tp 正確回報／fp 不該報卻報／fn 該報沒報／tn 正確略過）：

- 2026-10/field，沒人打：tp 5、fp 1、fn 0、tn 3
- 2026-10/field，≥2 空位：tp 5、fp 1、fn 0、tn 3
- 2026-10/reference，沒人打：tp 1、fp 0、fn 1、tn 2
- 2026-10/reference，≥2 空位：tp 1、fp 0、fn 1、tn 2
- 2026-11/calibration，沒人打：tp 2、fp 0、fn 0、tn 0
- 2026-11/calibration，≥2 空位：tp 3、fp 0、fn 0、tn 0
- 2026-12/calibration，沒人打：tp 2、fp 0、fn 0、tn 0
- 2026-12/calibration，≥2 空位：tp 2、fp 0、fn 0、tn 0
- 2026-12/field，沒人打：tp 2、fp 0、fn 0、tn 1
- 2026-12/field，≥2 空位：tp 2、fp 0、fn 0、tn 1
- 2027-01/calibration，沒人打：tp 2、fp 0、fn 0、tn 0
- 2027-01/calibration，≥2 空位：tp 2、fp 0、fn 0、tn 0
- 2027-01/field，沒人打：tp 2、fp 0、fn 0、tn 1
- 2027-01/field，≥2 空位：tp 2、fp 0、fn 0、tn 1

失敗案例：

- oct_02_popup: 畫面判斷錯，應為 other，偵測為 map
- oct_04: 漏抓 normal 人數1 @(893,444)
- oct_05: 誤報 normal @(281,532)
- oct_06: 漏抓 normal 人數1 @(898,1648)
- oct_08_walkview: 畫面判斷錯，應為 other，偵測為 map
- oct_08_walkview: 誤報 normal @(444,324)
- oct_11: 漏抓 giant 人數4 @(915,1371)
- oct_12: 誤報 normal @(541,1439)
- oct_12: 人數錯，應為 0，偵測為 None @(398,976)
- oct_12: 人數錯，應為 0，偵測為 None @(447,992)
- oct_13: 漏抓 normal 人數4 @(232,1689)
- nov_03: 漏抓 normal 人數4 @(356,869)
- nov_03: 漏抓 normal 人數1 @(419,1164)
- dec_02: 人數錯，應為 8，偵測為 None @(978,1158)
- jan_04: 漏抓 normal 人數0 @(275,1740)
- jan_02: 人數錯，應為 5，偵測為 None @(833,815)
