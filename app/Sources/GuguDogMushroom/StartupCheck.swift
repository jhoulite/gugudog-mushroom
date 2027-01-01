import Foundation

/// 啟動檢查的狀態與結果。判斷與操作都在 engine/pikmin_ready.py，這裡只負責執行並解析。
/// 設計見 docs/STARTUP_CHECK.md。
struct StartupItem: Decodable, Identifiable {
    enum State: String, Decodable { case ok, problem, unknown, skipped }
    let id: String
    let state: State
    let text: String
}

struct StartupResult: Decodable {
    let ready: Bool
    let items: [StartupItem]
    let hint: String?          // 要使用者做的事
    let openLabel: String?     // 有值＝可以按「開啟」

    enum CodingKeys: String, CodingKey {
        case ready, items, hint, openLabel = "open_label"
    }

    static func failed(_ message: String) -> StartupResult {
        StartupResult(ready: false,
                      items: [StartupItem(id: "engine", state: .problem, text: "啟動檢查無法執行")],
                      hint: message, openLabel: nil)
    }
}

enum StartupCheckState {
    case idle
    case running(String)
    case done(StartupResult)
}

enum StartupCheckEngine {
    /// 執行到結束為止（會擋住執行緒，請在背景呼叫）。open＝沒開的 App 直接打開並等它開好。
    static func run(engineDir: String, open: Bool, onProgress: @escaping (String) -> Void) -> StartupResult {
        let python = DetectEngine.pythonURL(engineDir: engineDir)
        let script = URL(fileURLWithPath: engineDir).appendingPathComponent("pikmin_ready.py")
        for url in [python, script] where !FileManager.default.fileExists(atPath: url.path) {
            return .failed("找不到 \(url.path)。\(AppState.engineHint)")
        }

        let p = Process()
        p.executableURL = python
        p.arguments = [script.path] + (open ? ["--open"] : [])
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return .failed(error.localizedDescription) }

        struct Event: Decodable { let event: String; let text: String? }
        var result: StartupResult?
        var lastOther = ""
        var buffer = Data()
        while case let d = pipe.fileHandleForReading.availableData, !d.isEmpty {
            buffer.append(d)
            while let nl = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[buffer.startIndex..<nl])
                buffer.removeSubrange(buffer.startIndex...nl)
                guard let e = try? JSONDecoder().decode(Event.self, from: line) else {
                    lastOther = String(decoding: line, as: UTF8.self)
                    continue
                }
                if e.event == "result" { result = try? JSONDecoder().decode(StartupResult.self, from: line) }
                else if let t = e.text { onProgress(t) }
            }
        }
        p.waitUntilExit()
        return result ?? .failed(lastOther.isEmpty ? "檢查程式沒有回報結果。" : lastOther)
    }
}
