import Foundation

// MARK: - 「前往」：把一個座標透過 ADB 傳到 BlueStacks，達成位移
//
// 給「掃描結果」清單每列的「前往」鈕用。底層就是巡座標掃描在用的 engine/loc_move.sh
// （ADB cmd location 測試供應器，不用飛粒菇），純等待版約 14 秒：設 fused/gps/network 位置 →
// 驗證蓋過真 GPS → 留在 Pikmin 內等它自己輪詢更新定位+recenter（不回桌面、不切背景、不搶 macOS 焦點）。
// 收斂需 ≥9s，故 loc_move 等待下限 10s（細節見 PHASE2.md「1.5 快速定位」）。
// 前置同巡座標掃描：BlueStacks+Pikmin 開著、ADB 可連。BlueStacks 偶爾會「收回」測試供應器，
// 此時 loc_move 會回 FAIL → 自動跑一次 loc_setup.sh 重建供應器再重試（同 scan_coords 的前置）。
extension AppState {

    /// 把座標字串（"lat, lon"）傳到 BlueStacks。非阻塞：背景跑 loc_move.sh，完成後回報。
    func goTo(_ coord: String) {
        guard !isTeleporting else { return }
        if deferUntilStartupCheckDone("前往 \(coord)", { [weak self] in self?.goTo(coord) }) { return }

        // 解析 "lat, lon"
        let parts = coord.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, Double(parts[0]) != nil, Double(parts[1]) != nil else {
            log("⚠️ 無法解析座標：\(coord)")
            return
        }
        let lat = parts[0], lon = parts[1]

        let dir = engineDir
        let move = URL(fileURLWithPath: dir).appendingPathComponent("loc_move.sh")
        let setup = URL(fileURLWithPath: dir).appendingPathComponent("loc_setup.sh")
        guard FileManager.default.fileExists(atPath: move.path) else {
            log("⚠️ 找不到 loc_move.sh：\(move.path)（請到「引擎設定」確認 engine 資料夾）")
            return
        }

        isTeleporting = true
        teleportingCoord = coord
        log("📍 前往 \(coord) …（透過 ADB 設定位、等 Pikmin 更新，約 14 秒）")

        Task.detached {
            // 跑一支 bash 腳本、收 stdout+stderr
            func run(_ script: String, _ args: [String]) -> (status: Int32, output: String) {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/bash")
                p.arguments = [script] + args
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                do {
                    try p.run()
                    let d = pipe.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    return (p.terminationStatus, String(data: d, encoding: .utf8) ?? "")
                } catch {
                    return (-1, error.localizedDescription)
                }
            }
            func ok(_ r: (status: Int32, output: String)) -> Bool { r.status == 0 && r.output.contains("OK") }

            var r = run(move.path, [lat, lon])
            // fused 供應器被 BlueStacks 收回 → loc_setup 重建後重試一次
            if !ok(r), FileManager.default.fileExists(atPath: setup.path) {
                await MainActor.run { self.log("↻ 定位供應器未就緒，重建（loc_setup）後重試…") }
                _ = run(setup.path, [])
                r = run(move.path, [lat, lon])
            }

            let success = ok(r)
            let status = r.status
            let tail = r.output.split(whereSeparator: \.isNewline).last.map(String.init) ?? "(無輸出)"
            await MainActor.run {
                self.isTeleporting = false
                self.teleportingCoord = nil
                if success { self.log("✅ 已前往 \(coord)") }
                else { self.log("⚠️ 前往 \(coord) 失敗（code \(status)）：\(tail)") }
            }
        }
    }
}
