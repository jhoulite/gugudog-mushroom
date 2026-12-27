import Foundation

struct EngineError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// 呼叫 engine/detect.py --json，解析結構化結果。無狀態，可在背景執行緒跑。
enum DetectEngine {

    static func pythonURL(engineDir: String) -> URL {
        URL(fileURLWithPath: engineDir).appendingPathComponent("venv/bin/python")
    }
    static func scriptURL(engineDir: String) -> URL {
        URL(fileURLWithPath: engineDir).appendingPathComponent("detect.py")
    }

    /// 回傳 (python 存在, detect.py 存在)
    static func check(engineDir: String) -> (python: Bool, script: Bool) {
        let fm = FileManager.default
        return (fm.fileExists(atPath: pythonURL(engineDir: engineDir).path),
                fm.fileExists(atPath: scriptURL(engineDir: engineDir).path))
    }

    static func analyze(folder: URL, engineDir: String) throws -> DetectOutput {
        let python = pythonURL(engineDir: engineDir)
        let script = scriptURL(engineDir: engineDir)
        let fm = FileManager.default

        guard fm.fileExists(atPath: script.path) else {
            throw EngineError(message: "找不到 detect.py：\n\(script.path)\n請到「引擎設定」確認 engine 資料夾路徑。")
        }
        guard fm.fileExists(atPath: python.path) else {
            throw EngineError(message:
                "找不到 venv Python：\n\(python.path)\n\n請先建立 venv（見 engine/README.md）：\n" +
                "  cd engine\n  python3 -m venv venv\n  ./venv/bin/python -m pip install numpy opencv-python-headless")
        }

        let proc = Process()
        proc.executableURL = python
        proc.arguments = [script.path, folder.path, "--json"]

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do { try proc.run() }
        catch { throw EngineError(message: "無法啟動 Python：\(error.localizedDescription)") }

        // 同時抽乾兩個 pipe，避免緩衝區塞滿造成死結
        let group = DispatchGroup()
        var outData = Data()
        var errData = Data()
        group.enter()
        DispatchQueue.global().async { outData = outPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter()
        DispatchQueue.global().async { errData = errPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        proc.waitUntilExit()
        group.wait()

        if proc.terminationStatus != 0 {
            let err = String(data: errData, encoding: .utf8) ?? ""
            throw EngineError(message: "detect.py 失敗（code \(proc.terminationStatus)）：\n\(err.isEmpty ? "(無錯誤訊息)" : err)")
        }
        do {
            return try JSONDecoder().decode(DetectOutput.self, from: outData)
        } catch {
            let raw = String(data: outData, encoding: .utf8) ?? ""
            throw EngineError(message: "無法解析 detect.py 輸出：\n\(String(raw.prefix(600)))")
        }
    }
}
