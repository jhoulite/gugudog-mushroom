import Foundation
import CoreLocation

/// 框選的地理矩形（用兩個對角座標建立，內部正規化成 min/max）。
struct BoxRegion: Equatable {
    var minLat: Double
    var maxLat: Double
    var minLon: Double
    var maxLon: Double

    init(minLat: Double, maxLat: Double, minLon: Double, maxLon: Double) {
        self.minLat = minLat; self.maxLat = maxLat; self.minLon = minLon; self.maxLon = maxLon
    }

    init(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) {
        minLat = min(a.latitude, b.latitude);  maxLat = max(a.latitude, b.latitude)
        minLon = min(a.longitude, b.longitude); maxLon = max(a.longitude, b.longitude)
    }

    var centerLat: Double { (minLat + maxLat) / 2 }
    var centerLon: Double { (minLon + maxLon) / 2 }
    var center: CLLocationCoordinate2D { .init(latitude: centerLat, longitude: centerLon) }
    var isValid: Bool { maxLat > minLat && maxLon > minLon }

    /// 四角（NW→NE→SE→SW），給地圖畫矩形用。
    var corners: [CLLocationCoordinate2D] {
        [.init(latitude: maxLat, longitude: minLon),
         .init(latitude: maxLat, longitude: maxLon),
         .init(latitude: minLat, longitude: maxLon),
         .init(latitude: minLat, longitude: minLon)]
    }
}

/// 把框選範圍鋪成座標表：以中心為原點、間距固定（預設 0.006），
/// 排序「從中心點往外、順時針（N→E→S→W）」——這就是巡座標的掃描順序（引擎逐行跑、不重排）。
enum BoxGrid {
    static let defaultStep = 0.006        // 使用者指定的經緯度位移
    static let softWarnCount = 1500       // 超過就提醒「會掃很久」
    static let maxPoints = 20_000         // 硬上限：超過不給產生
    static let maxHalfSteps = 2_000       // 單邊格數上限（避免超大框選算很久）

    /// 中心鎖到 3 位小數，再算對稱能往四個方向各放幾格（保證每點都落在框內）。
    static func extent(for box: BoxRegion, step: Double) -> (c0: CLLocationCoordinate2D, iMax: Int, jMax: Int)? {
        guard box.isValid, step > 0 else { return nil }
        let c0Lat = round3(box.centerLat)
        let c0Lon = round3(box.centerLon)
        let jNorth = Int(((box.maxLat - c0Lat) / step).rounded(.down))
        let jSouth = Int(((c0Lat - box.minLat) / step).rounded(.down))
        let iEast  = Int(((box.maxLon - c0Lon) / step).rounded(.down))
        let iWest  = Int(((c0Lon - box.minLon) / step).rounded(.down))
        let jMax = max(0, min(jNorth, jSouth))
        let iMax = max(0, min(iEast, iWest))
        return (CLLocationCoordinate2D(latitude: c0Lat, longitude: c0Lon), iMax, jMax)
    }

    /// 框內估算點數（O(1)，拖曳時即時顯示用）。
    static func estimatedCount(for box: BoxRegion, step: Double = defaultStep) -> Int {
        guard let e = extent(for: box, step: step) else { return 0 }
        return (2 * e.iMax + 1) * (2 * e.jMax + 1)
    }

    /// 範圍是否太大（點數或單邊格數超過上限）。
    static func tooLarge(for box: BoxRegion, step: Double = defaultStep) -> Bool {
        guard let e = extent(for: box, step: step) else { return false }
        if e.iMax > maxHalfSteps || e.jMax > maxHalfSteps { return true }
        return (2 * e.iMax + 1) * (2 * e.jMax + 1) > maxPoints
    }

    /// 產生「中心往外、順時針」的座標清單（依掃描順序排好）。
    /// 連續方形螺旋：從中心出發先往北，再順時針 N→E→S→W 往外繞；只保留落在框內的點。
    static func spiralPoints(for box: BoxRegion, step: Double = defaultStep) -> [CLLocationCoordinate2D] {
        guard let e = extent(for: box, step: step), !tooLarge(for: box, step: step) else { return [] }
        let I = e.iMax, J = e.jMax
        let total = (2 * I + 1) * (2 * J + 1)
        var out: [CLLocationCoordinate2D] = []
        out.reserveCapacity(total)

        func emit(_ i: Int, _ j: Int) {
            out.append(.init(latitude: round3(e.c0.latitude + Double(j) * step),
                             longitude: round3(e.c0.longitude + Double(i) * step)))
        }

        emit(0, 0)                               // 中心點（起點）
        if I == 0 && J == 0 { return out }

        let dirs = [(0, 1), (1, 0), (0, -1), (-1, 0)]   // N, E, S, W（順時針）
        var i = 0, j = 0, dir = 0, runLen = 1
        let runCap = 2 * max(I, J) + 2
        outer: while out.count < total {
            for _ in 0..<2 {                      // 每個 runLen 走兩段（方向各轉一次）
                let (di, dj) = dirs[dir]
                for _ in 0..<runLen {
                    i += di; j += dj
                    if abs(i) <= I && abs(j) <= J {
                        emit(i, j)
                        if out.count >= total { break outer }
                    }
                }
                dir = (dir + 1) % 4
            }
            runLen += 1
            if runLen > runCap { break }          // 安全：螺旋已完全罩住整框
        }
        return out
    }

    /// 座標字串（統一 3 位小數，格式「緯度, 經度」，與引擎/既有座標表一致；支援負數）。
    static func coordString(_ c: CLLocationCoordinate2D) -> String {
        String(format: "%.3f, %.3f", c.latitude, c.longitude)
    }

    static func coordStrings(for box: BoxRegion, step: Double = defaultStep) -> [String] {
        spiralPoints(for: box, step: step).map(coordString)
    }

    private static func round3(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
}

/// 掃描密度：四檔，對應不同的經緯度位移間距（間距越大＝點越少＝掃越快，但覆蓋越稀）。
enum ScanDensity: Int, CaseIterable, Identifiable {
    case fine = 0    // 精細
    case normal      // 一般
    case fast        // 加速
    case fastest     // 最快

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .fine:    return "精細"
        case .normal:  return "一般"
        case .fast:    return "加速"
        case .fastest: return "最快"
        }
    }

    /// 經緯度位移間距（度）。
    var step: Double {
        switch self {
        case .fine:    return 0.006
        case .normal:  return 0.08
        case .fast:    return 0.24
        case .fastest: return 0.40
        }
    }
}
