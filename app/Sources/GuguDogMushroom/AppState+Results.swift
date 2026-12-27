import Foundation

// MARK: - 掃描結果清單：全部清除（截圖移到垃圾桶，App 關閉時刪除）
//
// 「掃描結果」標題尾端的「全部清除」鈕走這裡。設計：
//   - 把目前清單裡每張截圖移到結果庫的垃圾桶 ~/Pictures/咕咕狗撿菇/.trash/
//   - 清空右側清單（results / scannedCount 歸零）
//   - 垃圾桶在 App 關閉時（AppDelegate.applicationWillTerminate）與下次啟動時整個刪除
//     → 所以是「先進垃圾桶、關 App 才真的刪」，本次 session 內還留著（給一點反悔空間）。
// 只動結果清單，不碰 history.json（歷史是另一個獨立功能、有自己的清除）。
extension AppState {

    /// 清空掃描結果清單：截圖移到結果庫垃圾桶（App 關閉時刪除），清單歸零。
    func clearResults() {
        guard !results.isEmpty else { return }
        let fm = FileManager.default
        let trash = ResultsLibrary.trashDir
        try? fm.createDirectory(at: trash, withIntermediateDirectories: true)

        var moved = 0
        for item in results {
            guard fm.fileExists(atPath: item.url.path) else { continue }
            // 檔名碰撞（不同 run 子夾可能同名 <lat>_<lon>.png）→ 加序號
            var dest = trash.appendingPathComponent(item.url.lastPathComponent)
            let base = item.url.deletingPathExtension().lastPathComponent
            let ext = item.url.pathExtension
            var n = 1
            while fm.fileExists(atPath: dest.path) {
                dest = trash.appendingPathComponent(ext.isEmpty ? "\(base)_\(n)" : "\(base)_\(n).\(ext)")
                n += 1
            }
            do { try fm.moveItem(at: item.url, to: dest); moved += 1 }
            catch { /* 移不動（已被刪等）就略過，不影響清單清除 */ }
        }

        let count = results.count
        results = []
        scannedCount = 0
        log("已清除結果清單：\(count) 筆（截圖移到垃圾桶 \(moved) 張，App 關閉時刪除）")
    }
}
