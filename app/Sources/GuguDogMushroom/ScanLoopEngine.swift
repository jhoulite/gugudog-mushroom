import Foundation

/// 串流執行 engine/scan_coords.sh（巡座標掃描），逐行把 stdout 回呼出來。
/// 回呼都派送到 main queue。
final class ScanLoopEngine {
    private var process: Process?
    private var buffer = Data()

    var isRunning: Bool { process?.isRunning ?? false }

    func start(engineDir: String,
               coordsFile: String,
               wantGiant: Bool,
               wantNormal: Bool,
               slot: String,          // "noone" | "any"
               wait: Int,
               outdir: String,
               onLine: @escaping (String) -> Void,
               onExit: @escaping (Int32) -> Void) throws {

        let script = URL(fileURLWithPath: engineDir).appendingPathComponent("scan_coords.sh")
        guard FileManager.default.fileExists(atPath: script.path) else {
            throw EngineError(message: "找不到 scan_coords.sh：\(script.path)")
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        var args = [script.path, coordsFile]
        if wantGiant && wantNormal { args.append("--both") }
        else if wantGiant { args.append("--giant") }
        else { args.append("--normal") }
        args += ["--slot", slot, "--wait", String(wait), "--outdir", outdir]
        p.arguments = args

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe          // set_gps 等進度訊息走 stderr，一起收
        buffer = Data()

        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            guard let self = self else { return }
            let d = h.availableData
            if d.isEmpty { return }
            self.buffer.append(d)
            while let nl = self.buffer.firstIndex(of: 0x0A) {
                let start = self.buffer.startIndex
                let lineData = self.buffer.subdata(in: start..<nl)
                self.buffer.removeSubrange(start...nl)
                if let line = String(data: lineData, encoding: .utf8) {
                    DispatchQueue.main.async { onLine(line) }
                }
            }
        }

        p.terminationHandler = { [weak self] proc in
            if let self = self, !self.buffer.isEmpty,
               let line = String(data: self.buffer, encoding: .utf8) {
                DispatchQueue.main.async { onLine(line) }
            }
            pipe.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async { onExit(proc.terminationStatus) }
        }

        process = p
        try p.run()
    }

    func stop() {
        process?.terminate()
    }
}
