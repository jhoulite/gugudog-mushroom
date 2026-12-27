import Foundation

/// 一個可掃描的地理範圍（小地區，例：砂川市）。座標來源可能是硬編碼(測試子集)或檔案(各市座標表)。
/// 三層分類：country(國家) → bigRegion(大地區) → name(小地區)。
struct Region: Identifiable, Hashable {
    let id: String
    let name: String            // 小地區顯示名（砂川市 / 台北市中心…）
    let country: String         // 國家（日本 / 測試）
    let bigRegion: String       // 大地區（北海道 / 大阪府 / 台灣）
    let aliases: [String]       // 搜尋別名（拼音/代碼/大地區名）
    let inlineCoords: [String]? // 硬編碼座標（測試子集用）
    let filePath: String?       // 座標檔路徑（各市座標表用；優先指向剪枝後的檔）
    let count: Int              // 點數
    let pruned: Bool            // 座標是否已經過剪枝精簡
    var timeZoneID: String? = nil   // 時區（IANA，例 Australia/Brisbane）；同國多時區時用來顯示各大地區當地時間
    var sourcePath: String? = nil   // 原始（未剪枝）座標檔：剪枝一律從這份重剪
    var prunePath: String? = nil    // 剪枝產出的精簡表路徑（存在時 filePath 就指向它）
    var sourceCount: Int? = nil     // 原始座標點數（有精簡版時才和 count 不同）
    var members: [Region]? = nil    // 多選合成的範圍：包含的小地區（座標到掃描時才讀，依序串接、去重）

    /// 有原始座標檔、也知道精簡表該放哪，才能在 App 裡剪枝（測試子集、整區合併範圍不行）。
    var canPrune: Bool { sourcePath != nil && prunePath != nil }

    var count_: Int { count }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return true }
        if name.lowercased().contains(q) { return true }
        if bigRegion.lowercased().contains(q) || country.lowercased().contains(q) { return true }
        return aliases.contains { $0.lowercased().contains(q) }
    }

    /// 讀出座標清單（硬編碼優先；否則從檔案讀，一行一組 "緯度, 經度"）。
    func loadCoords() -> [String] {
        if let ms = members {
            var seen = Set<String>(); var out: [String] = []
            for m in ms { for c in m.loadCoords() where seen.insert(c).inserted { out.append(c) } }
            return out
        }
        if let c = inlineCoords { return c }
        guard let p = filePath,
              let t = try? String(contentsOfFile: p, encoding: .utf8) else { return [] }
        return t.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && $0.rangeOfCharacter(from: .decimalDigits) != nil }
    }
}

/// 城市/地區總表：內建測試子集 + 從 `reference/grids/*_cities_road1km[_pruned]/` 掃描出的各市座標表。
enum RegionCatalog {

    /// 大地區目錄前綴 → (國家, 大地區顯示名)。新增地區在此加一行即可
    /// （對應 reference/grids/<前綴>_cities_road1km[_pruned]/）。
    static let bigRegionMap: [String: (country: String, name: String)] = [
        "hokkaido": ("日本", "北海道"),
        "osaka":    ("日本", "大阪府"),
        "kyoto":    ("日本", "京都府"),
        "tokyo":    ("日本", "東京都"),
    ]

    /// 內建測試子集（硬編碼，從台灣本島座標切出）。
    static let testRegions: [Region] = [
        Region(id: "taipei_test", name: "台北市中心（試用）", country: "測試", bigRegion: "台灣",
               aliases: ["taipei", "taibei", "臺北", "北市", "tp"],
               inlineCoords: [
                "25.058, 121.523", "25.058, 121.531", "25.058, 121.539", "25.058, 121.547",
                "25.058, 121.555", "25.058, 121.563", "25.050, 121.523", "25.050, 121.531",
                "25.050, 121.539", "25.050, 121.547", "25.050, 121.555", "25.050, 121.563",
                "25.042, 121.523", "25.042, 121.531", "25.042, 121.539", "25.042, 121.547",
                "25.042, 121.555", "25.042, 121.563", "25.034, 121.523", "25.034, 121.531",
                "25.034, 121.539", "25.034, 121.547", "25.034, 121.555", "25.034, 121.563",
               ], filePath: nil, count: 24, pruned: false),
        Region(id: "kaohsiung_test", name: "高雄市中心（試用）", country: "測試", bigRegion: "台灣",
               aliases: ["kaohsiung", "gaoxiong", "高雄", "雄", "kh"],
               inlineCoords: [
                "22.634, 120.283", "22.634, 120.291", "22.634, 120.299", "22.634, 120.307",
                "22.634, 120.315", "22.634, 120.323", "22.626, 120.283", "22.626, 120.291",
                "22.626, 120.299", "22.626, 120.307", "22.626, 120.315", "22.626, 120.323",
                "22.618, 120.283", "22.618, 120.291", "22.618, 120.299", "22.618, 120.307",
                "22.618, 120.315", "22.618, 120.323", "22.610, 120.283", "22.610, 120.291",
                "22.610, 120.299", "22.610, 120.307", "22.610, 120.315", "22.610, 120.323",
                "22.602, 120.283", "22.602, 120.291", "22.602, 120.299", "22.602, 120.307",
                "22.602, 120.315", "22.602, 120.323",
               ], filePath: nil, count: 30, pruned: false),
    ]

    /// 掃描 gridsDir（reference/grids），組出完整 Region 清單（測試子集 + 各市座標表）。
    /// 每市若有剪枝後檔（`*_pruned/同名`）則優先採用並標記 pruned。
    static func load(gridsDir: String) -> [Region] {
        var out: [Region] = []   // grids 的國家(日本…)排前面，測試子集排最後
        let fm = FileManager.default
        for (prefix, meta) in bigRegionMap {
            let origDir = (gridsDir as NSString).appendingPathComponent("\(prefix)_cities_road1km")
            let prunedDir = (gridsDir as NSString).appendingPathComponent("\(prefix)_cities_road1km_pruned")
            guard let files = try? fm.contentsOfDirectory(atPath: origDir) else { continue }
            for f in files.sorted() where f.hasSuffix(".txt") && !f.hasPrefix("_") {
                let stem = (f as NSString).deletingPathExtension
                let parts = stem.split(separator: "_").map(String.init)
                let code = parts.first ?? stem
                let cityName = parts.count >= 2 ? parts[1] : stem
                let romaji = parts.count >= 3 ? parts[2] : ""
                let prunedPath = (prunedDir as NSString).appendingPathComponent(f)
                let hasPruned = fm.fileExists(atPath: prunedPath)
                let path = hasPruned ? prunedPath : (origDir as NSString).appendingPathComponent(f)
                let origPath = (origDir as NSString).appendingPathComponent(f)
                out.append(Region(
                    id: "\(prefix)_\(code)", name: cityName, country: meta.country, bigRegion: meta.name,
                    aliases: [romaji, code, meta.name].filter { !$0.isEmpty },
                    inlineCoords: nil, filePath: path, count: countLines(path), pruned: hasPruned,
                    sourcePath: origPath, prunePath: prunedPath,
                    sourceCount: hasPruned ? countLines(origPath) : nil))
            }
        }
        out += loadTowns(gridsDir: gridsDir)
        out += testRegions
        return out
    }

    /// 城鎮座標表：`reference/grids/<資料夾>/<城市子資料夾>/<城鎮>.txt`，清單在 `<資料夾>/_catalog.tsv`
    /// 剪枝後的精簡表放 `<資料夾>_pruned/<城市子資料夾>/<同名>`，存在就優先採用並標「已精簡」。
    /// （欄位 region_dir、region_name、tz、file、town、points；由 scripts/make_*_towns.py 產生）。
    /// 三層分類對應：國家 → 城市(region_name) → 城鎮(town)。新增國家在此加一行。
    static let townCountryMap: [(dir: String, country: String)] = [
        ("taiwan_towns", "台灣"),
        ("germany_towns", "德國"),
        ("australia_towns", "澳洲"),
    ]

    static func loadTowns(gridsDir: String) -> [Region] {
        var out: [Region] = []
        for (dir, country) in townCountryMap {
            let root = (gridsDir as NSString).appendingPathComponent(dir)
            let catalog = (root as NSString).appendingPathComponent("_catalog.tsv")
            guard let text = try? String(contentsOfFile: catalog, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline).dropFirst() {
                let c = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard c.count >= 6 else { continue }
                let stem = ((c[3] as NSString).lastPathComponent as NSString).deletingPathExtension
                let code = stem.split(separator: "_").first.map(String.init) ?? stem
                let origPath = (root as NSString).appendingPathComponent(c[3])
                let prunedPath = (gridsDir as NSString).appendingPathComponent("\(dir)_pruned/\(c[3])")
                let hasPruned = FileManager.default.fileExists(atPath: prunedPath)
                let origCount = Int(c[5]) ?? 0
                out.append(Region(
                    id: "\(dir)_\(c[0])_\(code)", name: c[4], country: country, bigRegion: c[1],
                    aliases: [c[0], stem], inlineCoords: nil,
                    filePath: hasPruned ? prunedPath : origPath,
                    count: hasPruned ? countLines(prunedPath) : origCount, pruned: hasPruned,
                    timeZoneID: c[2].isEmpty ? nil : c[2],
                    sourcePath: origPath, prunePath: prunedPath, sourceCount: hasPruned ? origCount : nil))
            }
        }
        return out
    }

    static func search(_ query: String, in regions: [Region]) -> [Region] {
        regions.filter { $0.matches(query) }
    }

    static func countLines(_ path: String) -> Int {
        guard let t = try? String(contentsOfFile: path, encoding: .utf8) else { return 0 }
        return t.split(whereSeparator: \.isNewline)
                .filter { $0.rangeOfCharacter(from: .decimalDigits) != nil }.count
    }
}
