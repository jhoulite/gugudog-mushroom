import Foundation

/// 偵測「這台電腦的截圖儲存位置」。
/// macOS 把截圖位置存在 com.apple.screencapture 的 location；沒設定時系統預設存到桌面。
enum ScreenshotLocator {

    /// 系統截圖資料夾：讀 `defaults read com.apple.screencapture location`，
    /// 沒設定 / 路徑不存在 → 回退 ~/Desktop。
    static func systemLocation() -> URL {
        if let raw = readDefaultsLocation() {
            let expanded = (raw as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                return url.standardizedFileURL
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop").standardizedFileURL
    }

    /// 常見的候選資料夾（去重、只留存在的）：系統截圖位置 + 這個工作流程的 ~/Pictures/Screenshots。
    static func candidates() -> [URL] {
        var seen = Set<String>()
        var out: [URL] = []
        for u in [systemLocation(), picturesScreenshots()] {
            let p = u.standardizedFileURL.path
            if FileManager.default.fileExists(atPath: p), !seen.contains(p) {
                seen.insert(p); out.append(u.standardizedFileURL)
            }
        }
        return out
    }

    static func picturesScreenshots() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/Screenshots").standardizedFileURL
    }

    // MARK: - private

    private static func readDefaultsLocation() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        p.arguments = ["read", "com.apple.screencapture", "location"]
        let outPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }   // 鍵不存在時 defaults 會非 0
        let s = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (s?.isEmpty == false) ? s : nil
    }
}
