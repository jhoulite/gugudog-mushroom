"""用 engine/detect.py 跑一批圖。stdin：JSON 路徑陣列；stdout：{路徑: 分析結果}。
設定檔由環境變數 MUSHROOM_PROFILE 決定，所以每份設定各跑一個行程。"""
import json
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "engine"))
import detect

json.dump({p: detect.analyze(p) for p in json.load(sys.stdin)}, sys.stdout, ensure_ascii=False)
