import SwiftUI
import AppKit

// MARK: - 每月活動菇樣本
//
// Pikmin Bloom 每個月的活動菇長相（顏色/造型）會換，detect.py 的色域/尺寸門檻是對特定一檔活動調的。
// 這裡讓使用者「上傳當月的巨大/一般活動菇截圖」存成樣本；之後要重新校準 detect.py 時，
// 直接讀 reference/event_samples/<月份>/ 裡的圖 + manifest.json 就知道這個月要抓什麼樣的菇。
// （目前只負責收集/保存樣本與導覽；真正改 detect.py 色域仍由人工依樣本調整。）

/// 一個要上傳的樣本「欄位」：描述要拍怎樣狀態的菇。
struct EventSampleSlot: Identifiable, Hashable {
    let id: String           // 兼作檔名：giant_free / normal_free / normal_attacked
    let title: String        // 顯示標題
    let sizeLabel: String    // 尺寸（巨大/一般）
    let peopleLabel: String  // 人數/狀態
    let hint: String         // 拍攝/上傳說明
    let required: Bool       // 必填 or 選填
    let exampleImage: String // reference/images 下的參考圖（示範上次長相；可空）

    static let all: [EventSampleSlot] = [
        EventSampleSlot(
            id: "giant_free", title: "巨大 · 沒人打",
            sizeLabel: "巨大", peopleLabel: "0 人（沒人打）",
            hint: "畫面置中一叢「巨大尺寸、還沒人打」的活動菇：上方是實心紅點（可打），不是半圓計時。標準鳥瞰縮放、盡量只框到這一叢。",
            required: true, exampleImage: "map_giant_event_mushroom.webp"),
        EventSampleSlot(
            id: "normal_free", title: "一般 · 沒人打",
            sizeLabel: "一般", peopleLabel: "0 人（沒人打）",
            hint: "畫面置中一叢「一般尺寸、還沒人打」的活動菇：上方實心紅點。標準鳥瞰縮放。",
            required: true, exampleImage: "map_normal_event_mushroom.webp"),
        EventSampleSlot(
            id: "normal_attacked", title: "一般 · 有人打（選填）",
            sizeLabel: "一般", peopleLabel: "有人打（建議 1~3 人）",
            hint: "一叢「已經有人在打」的活動菇：紅點左側會出現綠色人數泡泡。用來校準『有人打／空位』判斷。",
            required: false, exampleImage: "map_one_available.webp"),
    ]
}

// MARK: - 校準（用樣本自動學這個月的菇外觀 → 寫 mushroom_profile.json）

enum CalibrateEngine {
    struct Result { let ok: Bool; let summary: String; let detail: String }

    /// 跑 engine/calibrate.py <monthDir>，解析最後一行 "RESULT <json>"。同步、請放背景跑。
    static func run(engineDir: String, monthDir: URL) -> Result {
        let python = URL(fileURLWithPath: engineDir).appendingPathComponent("venv/bin/python")
        let script = URL(fileURLWithPath: engineDir).appendingPathComponent("calibrate.py")
        let fm = FileManager.default
        guard fm.fileExists(atPath: script.path) else {
            return Result(ok: false, summary: "找不到 calibrate.py（確認 engine 資料夾）", detail: script.path)
        }
        guard fm.fileExists(atPath: python.path) else {
            return Result(ok: false, summary: "找不到 venv Python（見 engine/README）", detail: python.path)
        }
        let p = Process()
        p.executableURL = python
        p.arguments = [script.path, monthDir.path]
        let outPipe = Pipe(); let errPipe = Pipe()
        p.standardOutput = outPipe; p.standardError = errPipe
        do { try p.run() } catch { return Result(ok: false, summary: "無法啟動 Python", detail: error.localizedDescription) }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let out = String(data: outData, encoding: .utf8) ?? ""
        let err = String(data: errData, encoding: .utf8) ?? ""
        if let line = out.split(separator: "\n").last(where: { $0.hasPrefix("RESULT ") }),
           let data = String(line.dropFirst(7)).data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return Result(ok: (obj["ok"] as? Bool) ?? false, summary: summarize(obj), detail: err)
        }
        return Result(ok: false, summary: "校準沒有回傳結果", detail: err.isEmpty ? out : err)
    }

    private static func summarize(_ o: [String: Any]) -> String {
        guard (o["ok"] as? Bool) == true else {
            switch o["error"] as? String {
            case "same_image":
                return "「巨大」和「一般」是同一張截圖 → 請各放一張，並讓要學的那顆菇最靠近畫面中央"
            case "size_unclear":
                return "分不出巨大和一般的大小 → 確認兩張都是「沒人打」，而且要學的那顆菇最靠近畫面中央"
            default: break
            }
            return "找不到中央紅點/帽子 → 確認樣本是『沒人打（實心紅點）、菇在畫面中央、標準鳥瞰』"
        }
        var parts = ["已學會這個月的菇"]
        if let h = o["h"] as? [Int], h.count == 2 {
            let peak = o["hue_peak"] as? Int ?? -1
            parts.append("帽色相 \(h[0])–\(h[1])（峰 \(peak)）")
        }
        // 偵測實際用「整帽面積」門檻判尺寸/下限（見 detect.full_cap_area）；舊校準沒有就退回橘環門檻。
        if let mo = (o["min_full_area"] as? Int) ?? (o["min_cap_area"] as? Int) { parts.append("一般下限 \(mo)") }
        if let ga = (o["giant_full_area"] as? Int) ?? (o["giant_area"] as? Int) { parts.append("巨大門檻 \(ga)") }
        if let v = o["validation"] as? [String: Any] {
            let n = v.values.compactMap { $0 as? Int }.reduce(0, +)
            parts.append("樣本上測到 \(n) 叢")
        }
        return parts.joined(separator: "，")
    }

    /// 目前生效的 profile 是哪個月（engine/mushroom_profile.json）；沒有就 nil（=預設橘色）。
    static func activeMonth(engineDir: String) -> String? {
        let u = URL(fileURLWithPath: engineDir).appendingPathComponent("mushroom_profile.json")
        guard let d = try? Data(contentsOf: u),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return o["month"] as? String
    }
}

/// 樣本的讀寫：複製上傳檔到 reference/event_samples/<月份>/<slot>.<副檔名>，並寫 manifest.json。
@MainActor
final class EventSampleStore: ObservableObject {
    let referenceDir: String
    @Published var month: String
    @Published private(set) var files: [String: URL] = [:]   // slotID → 已上傳檔

    init(referenceDir: String, month: String = EventSampleStore.defaultMonth()) {
        self.referenceDir = referenceDir
        self.month = month
        refresh()
    }

    nonisolated static func defaultMonth() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f.string(from: Date())
    }

    var samplesRoot: URL { URL(fileURLWithPath: referenceDir).appendingPathComponent("event_samples") }
    var monthDir: URL { samplesRoot.appendingPathComponent(sanitizedMonth) }

    /// 月份當資料夾名，濾掉不能當檔名的字元；空的話用當月。
    var sanitizedMonth: String {
        let t = month.trimmingCharacters(in: .whitespaces)
        let base = t.isEmpty ? EventSampleStore.defaultMonth() : t
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|")
        return String(base.unicodeScalars.map { bad.contains($0) ? "-" : Character($0) })
    }

    func has(_ slot: EventSampleSlot) -> Bool { files[slot.id] != nil }

    var requiredDone: Bool {
        EventSampleSlot.all.filter { $0.required }.allSatisfy { files[$0.id] != nil }
    }

    /// 掃描目前月份資料夾，建立 slotID → 檔案 對照。
    func refresh() {
        var map: [String: URL] = [:]
        if let items = try? FileManager.default.contentsOfDirectory(
            at: monthDir, includingPropertiesForKeys: nil) {
            for slot in EventSampleSlot.all {
                if let u = items.first(where: {
                    $0.deletingPathExtension().lastPathComponent == slot.id &&
                    $0.lastPathComponent != "manifest.json"
                }) { map[slot.id] = u }
            }
        }
        files = map
    }

    /// 複製上傳檔到 <月份>/<slot>.<副檔名>（保留原始像素，不重新編碼，色域才準）。
    @discardableResult
    func importFile(_ src: URL, to slot: EventSampleSlot) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: monthDir, withIntermediateDirectories: true)
            if let old = files[slot.id] { try? fm.removeItem(at: old) }   // 清掉同 slot 的舊副檔名
            let ext = src.pathExtension.isEmpty ? "png" : src.pathExtension.lowercased()
            let dst = monthDir.appendingPathComponent("\(slot.id).\(ext)")
            try? fm.removeItem(at: dst)
            try fm.copyItem(at: src, to: dst)
            refresh()                 // 先更新清單再寫，不然剛加入的這張不會被記錄
            writeManifest()
            return true
        } catch {
            return false
        }
    }

    func remove(_ slot: EventSampleSlot) {
        if let u = files[slot.id] { try? FileManager.default.removeItem(at: u) }
        refresh()
        writeManifest()
    }

    func thumbnail(for slot: EventSampleSlot) -> NSImage? {
        files[slot.id].flatMap { NSImage(contentsOf: $0) }
    }

    /// 參考圖（上次活動長相），示範用。
    func exampleImage(for slot: EventSampleSlot) -> NSImage? {
        guard !slot.exampleImage.isEmpty else { return nil }
        let u = URL(fileURLWithPath: referenceDir)
            .appendingPathComponent("images")
            .appendingPathComponent(slot.exampleImage)
        return NSImage(contentsOf: u)
    }

    /// 確保月份資料夾存在（給「在 Finder 開啟」用）。
    @discardableResult func ensureDir() -> URL {
        try? FileManager.default.createDirectory(at: monthDir, withIntermediateDirectories: true)
        return monthDir
    }

    /// 寫一份好讀的 manifest.json；重新校準 detect.py 時讀這份就知道每張是什麼狀態。
    private func writeManifest() {
        var samples: [[String: Any]] = []
        for slot in EventSampleSlot.all where files[slot.id] != nil {
            samples.append([
                "slot": slot.id,
                "size": slot.sizeLabel,
                "people": slot.peopleLabel,
                "file": files[slot.id]!.lastPathComponent,
            ])
        }
        let obj: [String: Any] = [
            "month": sanitizedMonth,
            "updated": ISO8601DateFormatter().string(from: Date()),
            "note": "活動菇外觀樣本；重新校準 detect.py 色域/尺寸用。",
            "samples": samples,
        ]
        if let data = try? JSONSerialization.data(
            withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: monthDir.appendingPathComponent("manifest.json"))
        }
    }
}
