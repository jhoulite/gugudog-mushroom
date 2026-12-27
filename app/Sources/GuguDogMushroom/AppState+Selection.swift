import Foundation

/// 大地區勾選框的三態：一個都沒選／部分子項／全選
enum SelectionState { case none, partial, all }

/// 選範圍多選模型（app/design/TYPE_COLOR_SPEC.md §6）。
/// 清單裡的小地區可複選、大地區可整批勾；`selectedRegion` 由勾選合成：
/// 0 區 → nil、1 區 → 那一區本身、多區 → 聯集範圍（Region.members，掃描時依清單順序串接、去重）。
/// 框選等外部直接指定 `selectedRegion` 時，勾選會自動清空（見 AppState.selectedRegion 的 didSet）。
extension AppState {

    /// 目前勾選的小地區，依清單顯示順序（國家 → 大地區 → 小地區名）
    var selectedRegions: [Region] { displayOrder(regions.filter { selectedRegionIDs.contains($0.id) }) }

    func isSelected(_ r: Region) -> Bool { selectedRegionIDs.contains(r.id) }

    /// 勾／取消勾一個小地區（多選，不影響其他勾選）
    func toggleSelection(_ r: Region) {
        var ids = selectedRegionIDs
        if ids.contains(r.id) { ids.remove(r.id) } else { ids.insert(r.id) }
        applySelection(ids)
    }

    /// 大地區三態（給勾選框顯示全選／半選／未選）
    func bigSelectionState(cities: [Region]) -> SelectionState {
        let n = cities.reduce(0) { $0 + (selectedRegionIDs.contains($1.id) ? 1 : 0) }
        return n == 0 ? .none : (n == cities.count ? .all : .partial)
    }

    /// 勾大地區：未選或半選 → 全部勾；已全選 → 全部取消。不影響其他大地區的勾選。
    func toggleBig(cities: [Region]) {
        var ids = selectedRegionIDs
        let all = cities.map(\.id)
        if bigSelectionState(cities: cities) == .all { ids.subtract(all) } else { ids.formUnion(all) }
        applySelection(ids)
    }

    func clearSelection() { applySelection([]) }

    /// 已勾幾區、幾點（點數是各區加總；真正的去重在開始掃描讀座標時）
    var selectionSummary: (regions: Int, points: Int) {
        let rs = regions.filter { selectedRegionIDs.contains($0.id) }
        return (rs.count, rs.reduce(0) { $0 + $1.count })
    }

    /// 設定勾選集合，並合成要掃的範圍 `selectedRegion`。
    func applySelection(_ ids: Set<String>, log logIt: Bool = true) {
        let valid = ids.intersection(regions.map(\.id))
        let rs = displayOrder(regions.filter { valid.contains($0.id) })
        isComposingSelection = true
        selectedRegionIDs = valid
        selectedBigMembers = rs
        selectedRegion = compose(rs)
        isComposingSelection = false
        guard logIt else { return }
        switch rs.count {
        case 0: log("取消選取範圍")
        case 1: log("已選範圍：\(rs[0].name)（\(rs[0].count) 點）")
        default: log("已選 \(rs.count) 個小地區（約 \(selectionSummary.points) 點，掃描時去重）")
        }
    }

    /// 重新載入清單後刷新勾選（精簡版路徑、點數可能變了）；框選範圍不受影響。
    func refreshSelection() {
        guard !selectedRegionIDs.isEmpty else { return }
        applySelection(selectedRegionIDs, log: false)
    }

    /// 把勾選的小地區合成一個掃描範圍。
    private func compose(_ rs: [Region]) -> Region? {
        guard let first = rs.first else { return nil }
        if rs.count == 1 { return first }
        let sameCountry = Set(rs.map(\.country)).count == 1
        let sameBig = sameCountry && Set(rs.map(\.bigRegion)).count == 1
        let country = sameCountry ? first.country : "多國"
        let big = sameBig ? first.bigRegion : "多個地區"
        let tz = Set(rs.compactMap(\.timeZoneID)).count == 1 ? first.timeZoneID : nil
        let points = rs.reduce(0) { $0 + $1.count }
        var id = "sel_\(rs.count)_\(Self.fnv1a(rs.map(\.id).sorted().joined(separator: "|")))"
        var name = "已選 \(rs.count) 個小地區"
        if sameBig {
            // 剛好是某個大地區的全部小地區 → 沿用「整區」id 與名稱（相容整區按鈕的選取判斷）
            let whole = displayOrder(regions.filter { $0.country == country && $0.bigRegion == big })
            if whole.count == rs.count {
                id = Self.bigRegionID(country: country, big: big, cities: whole)
                name = "整區（\(rs.count) 個小地區）"
            }
        }
        return Region(id: id, name: name, country: country, bigRegion: big, aliases: [],
                      inlineCoords: nil, filePath: nil, count: points, pruned: false,
                      timeZoneID: tz, members: rs)
    }

    /// 清單顯示順序：國家、大地區依在 regions 裡第一次出現的順序，小地區依名稱（同 RegionSearchBox）。
    func displayOrder(_ rs: [Region]) -> [Region] {
        var cRank: [String: Int] = [:], bRank: [String: Int] = [:]
        for r in regions {
            if cRank[r.country] == nil { cRank[r.country] = cRank.count }
            let k = r.country + "\u{1}" + r.bigRegion
            if bRank[k] == nil { bRank[k] = bRank.count }
        }
        return rs.sorted {
            (cRank[$0.country] ?? .max, bRank[$0.country + "\u{1}" + $0.bigRegion] ?? .max, $0.name)
                < (cRank[$1.country] ?? .max, bRank[$1.country + "\u{1}" + $1.bigRegion] ?? .max, $1.name)
        }
    }

    /// 穩定的短雜湊（只用英數，給暫存檔與輸出資料夾名）
    private static func fnv1a(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 36)
    }
}
