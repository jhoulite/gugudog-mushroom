import Foundation

// MARK: - 結果庫位置（App 專屬，和使用者個人截圖資料夾分開）
//
// 設計原則（見 docs/RESULTS_LIBRARY.md）：
//   App 不把任何東西寫進使用者的截圖資料夾。所有「掃到菇」的輸出都進這個結果庫：
//   ~/Pictures/咕咕狗撿菇/
//     ├─ history.json            ← 歷史索引（未來「歷史掃到菇」頁面讀這個）
//     ├─ scan_<範圍>_<時間>/      ← 巡座標掃描每次一個子夾（符合截圖 + kept_coords.txt）
//     └─ static_<時間>/          ← 「掃描現有截圖」每批符合截圖的副本
//
// 位置集中在這裡，未來要讓使用者自訂只改這一處。
enum ResultsLibrary {

    /// 結果庫根目錄。
    static var root: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/咕咕狗撿菇", isDirectory: true)
    }

    /// 歷史索引檔。
    static var indexURL: URL { root.appendingPathComponent("history.json") }

    /// 垃圾桶：結果清單「全部清除」時把截圖移到這裡；App 關閉（與下次啟動清殘留）時整個刪除。
    static var trashDir: URL { root.appendingPathComponent(".trash", isDirectory: true) }

    /// 永久刪除垃圾桶（App 關閉／啟動時呼叫）。
    static func emptyTrash() {
        try? FileManager.default.removeItem(at: trashDir)
    }

    /// 確保根目錄存在，回傳之。
    @discardableResult
    static func ensureRoot() -> URL {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// 建一個這次掃描用的子資料夾：`<prefix>_<時間戳>/`。
    static func newRunDir(prefix: String) -> URL {
        let safe = sanitize(prefix)
        let dir = root.appendingPathComponent("\(safe)_\(stampFormatter.string(from: Date()))", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 把字串清成只剩安全字元（當資料夾/檔名用；中文等非英數一律換底線）。
    static func sanitize(_ s: String) -> String {
        let cleaned = s.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
        return cleaned.isEmpty ? "scan" : cleaned
    }

    static let stampFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmmss"; return f
    }()
}

// MARK: - 歷史紀錄（一筆 = 一張「掃到符合菇」的截圖）

struct HistoryRecord: Codable, Identifiable {
    let id: String              // UUID
    let coord: String?          // "lat, lon"（巡座標一定有；現有截圖從檔名解析，可能 nil → 不能匯出座標表）
    let sizes: [ScanSize]       // 這張符合的尺寸
    let count: Int              // 符合的菇數量
    let attacked: Bool          // 至少一顆有人打
    let free: Int?              // 最多空位（讀得到才有；5=完全沒人打）
    let people: Int?            // 人數 N（讀得到才有）
    let source: String          // 來源（範圍名 / 資料夾名）
    let mode: String            // "巡座標" / "現有截圖"
    let foundAt: Date
    let imagePath: String       // 結果庫內圖片絕對路徑

    var sizesLabel: String { sizes.map(\.label).joined(separator: "+") }
    /// 空位摘要（給未來頁顯示）。
    var slotLabel: String {
        if let f = free { return f >= 5 ? "沒人打（\(f) 空位）" : "還有 \(f) 空位" }
        return attacked ? "有人打" : "沒人打"
    }
}

// MARK: - 歷史索引儲存（持久化 history.json；未來「歷史掃到菇」頁面的資料來源）

@MainActor
final class HistoryStore: ObservableObject {
    /// 最新的在最前面。
    @Published private(set) var records: [HistoryRecord] = []

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted]; return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()

    /// 索引檔位置（預設結果庫的 history.json；測試可注入別的路徑）。
    private let indexURL: URL

    init(indexURL: URL = ResultsLibrary.indexURL) {
        self.indexURL = indexURL
        load()
    }

    var count: Int { records.count }

    func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let recs = try? Self.decoder.decode([HistoryRecord].self, from: data) else {
            records = []; return
        }
        records = recs
    }

    private func save() {
        try? FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        guard let data = try? Self.encoder.encode(records) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    /// 新增一筆（最新在前）。
    func add(_ r: HistoryRecord) {
        records.insert(r, at: 0)
        save()
    }

    /// 刪除指定紀錄（預設連同圖片檔一起刪）。供未來頁「手動清除」用。
    func delete(ids: Set<String>, removeFiles: Bool = true) {
        if removeFiles {
            for r in records where ids.contains(r.id) {
                try? FileManager.default.removeItem(atPath: r.imagePath)
            }
        }
        records.removeAll { ids.contains($0.id) }
        save()
    }

    /// 清空全部。供未來頁「全部清除」用。
    func clear(removeFiles: Bool = true) {
        if removeFiles {
            for r in records { try? FileManager.default.removeItem(atPath: r.imagePath) }
        }
        records.removeAll()
        save()
    }

    /// 取指定紀錄的座標字串（去重、保留順序；nil 座標略過）。供未來頁「存到座標表」用。
    func coords(for ids: Set<String>) -> [String] {
        var seen = Set<String>(); var out: [String] = []
        for r in records where ids.contains(r.id) {
            if let c = r.coord, seen.insert(c).inserted { out.append(c) }
        }
        return out
    }
}
