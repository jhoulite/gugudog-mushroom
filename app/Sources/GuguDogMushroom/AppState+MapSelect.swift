import Foundation

/// 框選找菇（boxSelect 模式）接進既有巡座標掃描的 glue。
/// 作法沿用 `selectBigRegion()`：把框選產生的座標字串包成一個 inlineCoords 的 `Region`、
/// 設為 `selectedRegion`，之後 `startCoordScan()` 原封不動就能跑（它用 region.id 命暫存檔與輸出資料夾）。
@MainActor
extension AppState {

    /// 用框選座標表設定目前範圍。`coords` 已是「緯度, 經度」字串、依掃描順序排好。
    /// 回傳建立的 `Region`（呼叫端可記 id，確認掃描時用的是這份）。
    @discardableResult
    func applyBoxSelection(coords: [String], step: Double) -> Region? {
        guard !coords.isEmpty else {
            log("框選沒有產生任何座標（範圍太小或太大）")
            return nil
        }
        // id 只用英數/底線（會拿去當 guguscan_<id>.txt 與 scan_<id>_<時間> 資料夾名）
        let id = "box_\(Self.boxStampFormatter.string(from: Date()))"
        let region = Region(
            id: id, name: "框選範圍", country: "框選", bigRegion: "地圖框選",
            aliases: [], inlineCoords: coords, filePath: nil,
            count: coords.count, pruned: false)
        selectedRegion = region
        selectedBigMembers = []
        log("框選產生座標表：\(coords.count) 點（間距 \(String(format: "%.3f", step))°，中心往外・順時針）")
        return region
    }

    private static let boxStampFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmmss"; return f
    }()
}
