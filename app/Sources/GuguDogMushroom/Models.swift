import Foundation

// MARK: - 頂端模式（框選找菇 / 大範圍搜尋）

enum AppMode: String, CaseIterable, Identifiable {
    case boxSelect      // 框選找菇：地圖拉矩形框選範圍（地圖功能開發中）
    case rangeSearch    // 大範圍搜尋：城市/地區清單選範圍 → 巡座標掃描
    var id: String { rawValue }
    var label: String {
        switch self {
        case .boxSelect:   return "框選找菇"
        case .rangeSearch: return "大範圍搜尋"
        }
    }
}

// MARK: - 篩選條件

enum ScanSize: String, Codable, CaseIterable, Identifiable {
    case giant, normal
    var id: String { rawValue }
    var label: String { self == .giant ? "巨大" : "一般" }
}

enum SlotFilter: String, CaseIterable, Identifiable {
    case noOne      // 沒人打 N=0
    case twoPlus    // ≥2 空位 N≤3（需人數 OCR，階段後續）
    case any        // 全部顯示（含有人打）
    var id: String { rawValue }
    var label: String {
        switch self {
        case .noOne:   return "沒人打 (N=0)"
        case .twoPlus: return "≥2 空位 (N≤3)"
        case .any:     return "全部顯示"
        }
    }
    /// 已實作人數 N 的 OCR（讀綠泡泡數字），各篩選皆可用；無待辦提示。
    var pendingNote: String? { nil }
}

// MARK: - detect.py --json 解析結構

struct Mushroom: Codable, Identifiable {
    let size: ScanSize
    let attacked: Bool
    let people: Int?            // 人數 N（null = 有人打但數字讀不出）
    let free: Int?             // 空位 = 5 − N（null = 不確定）
    let peopleWhite: Int
    let capArea: Int
    let x: Int
    let y: Int
    let r: Int

    var id: String { "\(x)-\(y)-\(capArea)" }

    init(size: ScanSize, attacked: Bool, people: Int? = nil, free: Int? = nil,
         peopleWhite: Int, capArea: Int, x: Int, y: Int, r: Int) {
        self.size = size; self.attacked = attacked; self.people = people; self.free = free
        self.peopleWhite = peopleWhite; self.capArea = capArea; self.x = x; self.y = y; self.r = r
    }

    enum CodingKeys: String, CodingKey {
        case size, attacked, people, free, x, y, r
        case peopleWhite = "people_white"
        case capArea = "cap_area"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        size = try c.decode(ScanSize.self, forKey: .size)
        attacked = try c.decode(Bool.self, forKey: .attacked)
        people = try c.decodeIfPresent(Int.self, forKey: .people)
        free = try c.decodeIfPresent(Int.self, forKey: .free)
        peopleWhite = try c.decodeIfPresent(Int.self, forKey: .peopleWhite) ?? 0
        capArea = try c.decode(Int.self, forKey: .capArea)
        x = try c.decode(Int.self, forKey: .x)
        y = try c.decode(Int.self, forKey: .y)
        r = try c.decode(Int.self, forKey: .r)
    }
}

struct ImageAnalysis: Codable, Identifiable {
    let file: String
    let status: String          // map / nomap / skip
    let reason: String
    let mushrooms: [Mushroom]
    var id: String { file }
}

struct DetectOutput: Codable {
    let folder: String
    let results: [ImageAnalysis]
}

// MARK: - 顯示用結果列（套用篩選後，每個符合的檔案一列）

struct ResultItem: Identifiable {
    let id: String              // 檔案完整路徑
    let url: URL
    let fileName: String
    let coord: String?          // 從檔名解析到的座標（舊流程會用座標命名）
    let mushrooms: [Mushroom]   // 這個檔案裡「符合篩選」的菇

    var sizesPresent: [ScanSize] {
        ScanSize.allCases.filter { s in mushrooms.contains { $0.size == s } }
    }
    var attackedCount: Int { mushrooms.filter(\.attacked).count }
    var freeCount: Int { mushrooms.count - attackedCount }

    /// 這列菇的「空位」摘要文字（有讀到人數 N 就顯示空位數，否則退回有/沒人打）。
    var slotSummary: String {
        let frees = mushrooms.compactMap(\.free)
        if attackedCount == 0 {
            if let f = frees.max() { return "沒人打（\(f) 空位）" }
            return "沒人打"
        }
        // 有人打的菇：若讀得到空位就報最多的空位數
        let attackedFrees = mushrooms.filter(\.attacked).compactMap(\.free)
        if let f = attackedFrees.max(), f > 0 { return "有人打・還有 \(f) 空位" }
        return "有 \(attackedCount) 顆有人打"
    }
    /// 是否「完全沒人打」（決定顯示綠勾還是橘色人像）。
    var allFree: Bool { attackedCount == 0 }
}

// MARK: - 自訂座標表（匯入 .txt，供階段 2 巡座標用）

struct CoordTable: Codable, Identifiable {
    var id: String { path }
    var name: String            // 地區名（小地區顯示名）
    var path: String
    var count: Int
    var country: String         // 國家（最高分類層級；匯入時使用者輸入）
    var tzOffset: Int           // 該國家的 GMT 偏移秒數（用來顯示當地時間）

    init(name: String, path: String, count: Int, country: String = "自訂", tzOffset: Int = 8 * 3600) {
        self.name = name; self.path = path; self.count = count
        self.country = country; self.tzOffset = tzOffset
    }
    enum CodingKeys: String, CodingKey { case name, path, count, country, tzOffset }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        path = try c.decode(String.self, forKey: .path)
        count = try c.decode(Int.self, forKey: .count)
        country = try c.decodeIfPresent(String.self, forKey: .country) ?? "自訂"   // 向後相容舊存檔
        tzOffset = try c.decodeIfPresent(Int.self, forKey: .tzOffset) ?? 8 * 3600
    }
}

/// 時區選項（GMT 偏移），供匯入時選擇。
struct TZOption: Identifiable, Hashable {
    let hours: Int
    var id: Int { hours }
    var seconds: Int { hours * 3600 }
    var label: String { hours >= 0 ? "GMT+\(hours)" : "GMT\(hours)" }
    static let all: [TZOption] = (-12...14).map { TZOption(hours: $0) }
}
