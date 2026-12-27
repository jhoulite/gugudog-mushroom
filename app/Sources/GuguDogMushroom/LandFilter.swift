import Foundation

/// 排除海上：呼叫 engine/land_filter.py（純標準庫，用 Natural Earth 陸地多邊形判點在不在陸地）。
/// 走暫存檔輸入/輸出（避免大量點時 pipe 死鎖）。只做讀取與過濾，不改原座標順序。
enum LandFilter {

    struct Result {
        let kept: [String]   // 保留在陸地上的座標（順序不變）
        let ran: Bool        // 是否真的跑過過濾（false = 缺資料/腳本/出錯，已退回未過濾）
        let note: String?    // 失敗原因（給 log）
    }

    /// 同步執行（呼叫端請放到背景 Task）。coords 為「緯度, 經度」字串。
    static func run(coords: [String], engineDir: String) -> Result {
        let fm = FileManager.default
        let geo = (engineDir as NSString).deletingLastPathComponent + "/reference/geo/ne_10m_land.geojson"
        let script = (engineDir as NSString).appendingPathComponent("land_filter.py")
        guard fm.fileExists(atPath: geo) else {
            return Result(kept: coords, ran: false, note: "找不到陸地資料：\(geo)")
        }
        guard fm.fileExists(atPath: script) else {
            return Result(kept: coords, ran: false, note: "找不到 land_filter.py：\(script)")
        }
        let venvPy = (engineDir as NSString).appendingPathComponent("venv/bin/python3")
        let python = fm.fileExists(atPath: venvPy) ? venvPy : "/usr/bin/python3"

        let tmp = NSTemporaryDirectory() as NSString
        let inPath = tmp.appendingPathComponent("boxland_in_\(UUID().uuidString).txt")
        let outPath = tmp.appendingPathComponent("boxland_out_\(UUID().uuidString).txt")
        defer {
            try? fm.removeItem(atPath: inPath)
            try? fm.removeItem(atPath: outPath)
        }
        do {
            try (coords.joined(separator: "\n") + "\n").write(toFile: inPath, atomically: true, encoding: .utf8)
        } catch {
            return Result(kept: coords, ran: false, note: "寫入暫存座標失敗：\(error.localizedDescription)")
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = [script, geo, inPath, outPath]
        let err = Pipe()
        p.standardError = err
        p.standardOutput = FileHandle.nullDevice
        do {
            try p.run()
        } catch {
            return Result(kept: coords, ran: false, note: "執行 land_filter 失敗：\(error.localizedDescription)")
        }
        _ = err.fileHandleForReading.readDataToEndOfFile()   // 排掉 stderr，避免阻塞
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let text = try? String(contentsOfFile: outPath, encoding: .utf8) else {
            return Result(kept: coords, ran: false, note: "land_filter 回傳非 0 或讀不到結果")
        }
        let kept = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return Result(kept: kept, ran: true, note: nil)
    }
}
