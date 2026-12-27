#!/usr/bin/env python3
"""活動菇偵測的 MCP server（stdio）。

刻意不提供任何改定位、操作模擬器或遊戲的工具：這裡只處理既有的截圖、設定與紀錄。
"""
import functools
import json
from typing import Annotated, Any, Literal

from mcp.server.mcpserver import Image, MCPServer
from mcp.server.mcpserver.exceptions import ToolError
from mcp.types import ToolAnnotations
from pydantic import Field

import core

mcp = MCPServer(
    "mushroom-detector",
    instructions=(
        "分析 Pikmin Bloom 地圖截圖中的活動菇。每顆菇有 5 個免費位，free = 5 − people；"
        "people 或 free 為 null 代表讀不出來，不要當成 0。偵測會漏抓和誤報，"
        "要確認時用 annotate_screenshot 親自看圖。調整偵測的順序：calibrate → "
        "run_evaluation(profile='candidate') → 向使用者說明差異並取得同意 → apply_candidate_profile。"
        "活動菇每年固定 12 種、每月一種；使用者說「活動菇換成某某」時用 switch_event_mushroom。"
    ),
)

Size = Literal["any", "giant", "normal"]
READ = ToolAnnotations(read_only_hint=True, open_world_hint=False)


def tool(annotations, **options):
    """註冊工具，並把可修正的錯誤轉成 MCP 工具錯誤。"""
    def deco(fn):
        @functools.wraps(fn)
        def wrapped(*a, **k):
            try:
                return fn(*a, **k)
            except core.UserError as e:
                raise ToolError(str(e)) from e
        return mcp.tool(annotations=annotations, **options)(wrapped)
    return deco


@tool(READ)
def analyze_screenshot(path: Annotated[str, Field(description="圖片路徑，可用專案相對路徑")]) -> dict[str, Any]:
    """偵測一張截圖裡的活動菇，回傳尺寸、人數、空位與位置（座標以寬 1080 計）。"""
    return core.analyze(path)


@tool(READ, structured_output=False)
def annotate_screenshot(path: Annotated[str, Field(description="圖片路徑，可用專案相對路徑")]) -> list[Any]:
    """回傳畫上偵測圈的圖，供你親自核對有沒有漏抓或誤報。綠圈是沒人打，橘圈是有人打。"""
    data, result = core.annotate(path)
    return [Image(data=data, format="jpeg"), json.dumps(result, ensure_ascii=False)]


@tool(READ)
def scan_folder(
    folder: Annotated[str, Field(description="資料夾路徑，不含子資料夾")],
    size: Size = "any",
    slot: Annotated[Literal["any", "noone", "free2"], Field(description="noone=沒人打；free2=至少 2 個空位")] = "any",
    limit: Annotated[int, Field(ge=1, le=core.MAX_IMAGES)] = 20,
) -> dict[str, Any]:
    """分析資料夾內的截圖，只列出有符合條件的。not_analyzed 大於 0 代表還有圖沒看。"""
    return core.scan_folder(folder, size, slot, limit)


@tool(READ)
def search_history(
    size: Size = "any",
    min_free: Annotated[int, Field(ge=0, le=5, description="至少幾個空位；讀不出空位的紀錄會排除")] = 0,
    source: Annotated[str, Field(description="來源名稱關鍵字")] = "",
    since: Annotated[str, Field(description="YYYY-MM 或 YYYY-MM-DD（UTC）")] = "",
    limit: Annotated[int, Field(ge=1, le=100)] = 20,
) -> dict[str, Any]:
    """查詢 App 過去掃到的紀錄，附月份與尺寸統計。"""
    return core.search_history(size, min_free, source, since, limit)


@tool(READ)
def get_profile() -> dict[str, Any]:
    """查看目前使用中與候選的偵測設定，以及有樣本可校準的月份。"""
    return core.profile_info()


@tool(ToolAnnotations(read_only_hint=False, destructive_hint=False, idempotent_hint=True, open_world_hint=False))
def calibrate(month: Annotated[str, Field(description="YYYY-MM")]) -> dict[str, Any]:
    """用該月樣本算出候選設定並列出差異。只寫候選檔，不影響使用中的設定。"""
    return core.calibrate(month)


@tool(READ)
def run_evaluation(
    profile: Annotated[Literal["frozen", "current", "candidate"], Field(
        description="frozen=各月凍結設定（測程式碼）；current/candidate=測該設定所屬月份")] = "frozen",
) -> dict[str, Any]:
    """在人工標註集上計算精確率、召回率與失敗案例，並和基準比較。約需 10 秒。"""
    return core.evaluate(profile)


@tool(ToolAnnotations(read_only_hint=False, destructive_hint=True, idempotent_hint=False, open_world_hint=False))
def apply_candidate_profile() -> dict[str, Any]:
    """用候選設定取代使用中的設定（先自動備份）。會影響 App 的偵測，務必先取得使用者同意。"""
    return core.apply_candidate()


@tool(READ)
def list_event_mushrooms() -> dict[str, Any]:
    """列出活動菇圖鑑：月份、名稱、外觀、是否校準過、是否使用中。"""
    return core.list_events()


@tool(ToolAnnotations(read_only_hint=False, destructive_hint=True, idempotent_hint=False, open_world_hint=False))
def switch_event_mushroom(
    name: Annotated[str, Field(description="活動菇名稱或月份，例如「奇異蘑菇」或「12月」")],
) -> dict[str, Any]:
    """把偵測切換成指定的活動菇（先備份）。使用者明確要求切換時才呼叫；沒校準過的會被拒絕。"""
    return core.switch_event(name)


if __name__ == "__main__":
    mcp.run()
