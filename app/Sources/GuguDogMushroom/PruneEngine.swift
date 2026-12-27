import Foundation

/// 串流執行 engine/prune_coords.sh（座標剪枝），逐行把 stdout 回呼出來。
/// 回呼都派送到 main queue。prune_coords 先寫 <out>.partial、整份跑完才改名成 <out>。
final class PruneEngine {
    private var process: Process?
    private var buffer = Data()

    var isRunning: Bool { process?.isRunning ?? false }

    func start(engineDir: String,
               coordsFile: String,
               outFile: String,
               wait: Int,
               onLine: @escaping (String) -> Void,
               onExit: @escaping (Int32) -> Void) throws {

        let script = URL(fileURLWithPath: engineDir).appendingPathComponent("prune_coords.sh")
        guard FileManager.default.fileExists(atPath: script.path) else {
            throw EngineError(message: "找不到 prune_coords.sh：\(script.path)")
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path, coordsFile, "--wait", String(wait), "--out", outFile]

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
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
