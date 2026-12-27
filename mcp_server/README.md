# mushroom-detector MCP server

讓 Claude 用自然語言分析截圖、查歷史、校準並評估偵測設定。走 stdio，在本機執行。

## 安裝
```bash
cd mcp_server && uv venv --python 3.12 .venv && uv pip install --python .venv/bin/python -r requirements.txt
```
在專案根目錄註冊到 Claude Code：
```bash
claude mcp add mushroom-detector -- "$PWD/mcp_server/.venv/bin/python" "$PWD/mcp_server/server.py"
```
另需 `engine/venv`（見 `engine/README.md`）；影像處理在那個環境執行，兩邊套件互不影響。

## 工具
| 工具 | 用途 | 會改檔案？ |
|---|---|---|
| `analyze_screenshot` | 分析一張截圖 | 否 |
| `annotate_screenshot` | 回傳畫上偵測圈的圖，讓模型親自核對 | 否 |
| `scan_folder` | 分析資料夾並依尺寸、空位篩選 | 否 |
| `search_history` | 查詢 App 的歷史紀錄與統計 | 否 |
| `get_profile` | 看使用中與候選設定 | 否 |
| `calibrate` | 用某月樣本產生候選設定 | 只寫候選檔 |
| `run_evaluation` | 跑評估集並和基準比較 | 否 |
| `apply_candidate_profile` | 套用候選設定並收進圖鑑，先備份 | 是 |
| `list_event_mushrooms` | 列出活動菇圖鑑 | 否 |
| `switch_event_mushroom` | 用名稱或月份切換活動菇，先備份 | 是 |

## 設計取捨
- **校準不會直接生效**：先產生候選、評估、使用者同意，再套用。
- **路徑白名單**：只能讀專案圖片與 App 結果庫，會擋 `..` 和符號連結。個人截圖資料夾要用 `MUSHROOM_MCP_ROOTS` 明確開放。
- **不提供定位或操作遊戲的工具**。

## 測試
```bash
cd mcp_server/tests && ../.venv/bin/python -m unittest test_server
```
包含真的啟動 server 行程、走 stdio 的測試。
