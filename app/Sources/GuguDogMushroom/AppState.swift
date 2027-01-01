import SwiftUI
import AppKit

@MainActor
final class AppState: ObservableObject {

    // 頂端模式（框選找菇 / 大範圍搜尋）；每次啟動預設「框選找菇」，不持久化
    @Published var mode: AppMode = .boxSelect

    // 掃描來源與篩選
    @Published var folder: URL? { didSet { persistFolder(); refreshMonitor() } }
    @Published var selectedSizes: Set<ScanSize> = [.giant, .normal]
    @Published var slotFilter: SlotFilter = .noOne

    // 狀態
    @Published var isScanning = false
    @Published var autoMonitor = false {
        didSet {
            UserDefaults.standard.set(autoMonitor, forKey: Keys.autoMonitor)
            refreshMonitor()
        }
    }
    @Published var results: [ResultItem] = []
    @Published var scannedCount = 0
    @Published var logLines: [String] = []

    /// macOS 系統截圖儲存位置（開 App 時偵測一次；可用「重新偵測」更新）
    @Published var systemScreenshotFolder: URL = ScreenshotLocator.systemLocation()

    // 巡座標掃描（階段 2）
    @Published var isLoopScanning = false
    @Published var loopDone = 0
    @Published var loopTotal = 0
    @Published var loopCurrent = ""
    @Published var loopPruned = 0
    /// 每點等待秒數可選範圍。下限 10：loc_move.sh 低於 10 秒一律當成 10 秒（太短會漏點），所以不給選更小的。
    static let loopWaitRange = 10...20
    /// 等待以外每點還要花的秒數（設定位＋擷圖＋辨識），估時用；實測每點約 14 秒（等 10 秒時）。
    static let loopOverhead = 4
    /// 掃描區塊底部的說明（大範圍搜尋、框選找菇共用）。
    static let scanHint = "虛擬手機和皮克敏要開著，地圖縮到最小並置中；按最上方的「重新檢查」會自動調好。掃描時別動虛擬手機。符合的會即時出現在右側。"
    @Published var loopWait: Int {
        didSet { UserDefaults.standard.set(loopWait, forKey: Keys.loopWait) }
    }
    private let loopEngine = ScanLoopEngine()

    // 「前往」：把某座標透過 ADB(loc_move.sh) 傳到虛擬手機位移（結果清單「前往」鈕用；邏輯在 AppState+GoTo.swift）
    @Published var isTeleporting = false
    @Published var teleportingCoord: String?

    // 啟動檢查（模擬器／虛擬手機／皮克敏地圖畫面；邏輯在 AppState+StartupCheck.swift）
    @Published var startupCheck: StartupCheckState = .idle
    @Published var afterStartupCheck: (() -> Void)?     // 檢查中按下的動作，結束後執行

    // 座標剪枝（在 App 裡挑小地區排清單，依序跑 engine/prune_coords.sh；邏輯在 AppState+Prune.swift）
    @Published var pruneQueue: [Region] = [] { didSet { pruneQueueIDs = Set(pruneQueue.map(\.id)) } }
    private(set) var pruneQueueIDs: Set<String> = []
    @Published var isPruning = false
    @Published var pruneCurrent = ""     // 目前在剪的小地區
    @Published var pruneDone = 0          // 目前小地區已處理點數
    @Published var pruneTotal = 0
    @Published var pruneDeleted = 0       // 這輪累計刪掉的點
    @Published var pruneFinished = 0      // 這輪已剪完的小地區數
    var pruneStopRequested = false
    let pruneEngine = PruneEngine()

    // 引擎設定（介面平常隱藏，要看時把 showEngineSettings 改成 true）
    static let showEngineSettings = false
    @Published var engineDir: String { didSet { UserDefaults.standard.set(engineDir, forKey: Keys.engineDir) } }

    // 座標表（階段 2 用）
    @Published var coordTables: [CoordTable] = [] { didSet { persistTables() } }

    // 歷史「掃到菇」紀錄（持久化到結果庫 history.json；未來「歷史掃到菇」頁面讀這個）。見 ResultsLibrary.swift。
    let history = HistoryStore()

    // 選範圍：城市/地區總表（測試子集 + 從 reference/grids 掃描的各市）與目前選取
    @Published var regions: [Region] = []
    /// 要掃的範圍：清單勾選的合成結果（見 AppState+Selection.swift），或框選等外部直接指定的範圍。
    @Published var selectedRegion: Region? {
        didSet {
            // 外部直接指定範圍（例：框選）→ 清掉清單勾選，畫面勾選才會跟實際要掃的範圍一致
            if !isComposingSelection && !selectedRegionIDs.isEmpty {
                selectedRegionIDs = []; selectedBigMembers = []
            }
        }
    }
    /// 清單裡勾選的小地區（多選）；請用 toggleSelection / toggleBig / applySelection 改。
    @Published var selectedRegionIDs: Set<String> = []
    var isComposingSelection = false
    /// 目前勾選的小地區（依清單順序），給剪枝清單「加入已選範圍」用；框選範圍時為空。
    @Published var selectedBigMembers: [Region] = []

    /// reference/grids 目錄（相對 engineDir 往上一層）。
    var gridsDir: String {
        (engineDir as NSString).deletingLastPathComponent + "/reference/grids"
    }

    /// reference 目錄（活動菇樣本 event_samples/、參考圖 images/ 都在底下）。
    var referenceDir: String {
        (engineDir as NSString).deletingLastPathComponent + "/reference"
    }

    /// 內建國家 → GMT 偏移秒數（用來顯示當地時間）。匯入的國家時區存在各 CoordTable。
    static let builtinCountryTZ: [String: Int] = ["日本": 9 * 3600, "測試": 8 * 3600]

    /// 內建國家 → IANA 時區（會自動處理夏令時間）。澳洲各州時區不同，改由各城市（Region.timeZoneID）顯示。
    static let builtinCountryTZID: [String: String] = ["德國": "Europe/Berlin", "台灣": "Asia/Taipei"]

    /// 某國家的時區：IANA 優先，其次 GMT 偏移；都沒有回 nil（不顯示時間）。
    func timeZone(forCountry c: String) -> TimeZone? {
        if let id = AppState.builtinCountryTZID[c] { return TimeZone(identifier: id) }
        return tzOffset(forCountry: c).flatMap { TimeZone(secondsFromGMT: $0) }
    }

    /// 某國家的 GMT 偏移秒數：內建優先，否則取該國家匯入表的設定；都沒有回 nil（不顯示時間）。
    func tzOffset(forCountry c: String) -> Int? {
        if let o = AppState.builtinCountryTZ[c] { return o }
        return coordTables.first(where: { $0.country == c })?.tzOffset
    }

    /// 重新掃描 grids 目錄 + 合併匯入的座標表，刷新城市總表（剪枝產生新 *_pruned 檔後呼叫會自動改用精簡版）。
    func reloadRegions() {
        let dir = gridsDir
        let loaded = RegionCatalog.load(gridsDir: dir)
        // 匯入的座標表也納入三層分類（國家 → 同名大地區 → 地區）
        let imported = coordTables.map { t -> Region in
            // 匯入表的精簡版放同目錄的 pruned/ 子資料夾（同檔名）
            let pp = ((t.path as NSString).deletingLastPathComponent as NSString)
                .appendingPathComponent("pruned/" + (t.path as NSString).lastPathComponent)
            let has = FileManager.default.fileExists(atPath: pp)
            return Region(id: "imported:\(t.path)", name: t.name, country: t.country, bigRegion: t.country,
                          aliases: [t.country], inlineCoords: nil, filePath: has ? pp : t.path,
                          count: has ? RegionCatalog.countLines(pp) : t.count, pruned: has,
                          sourcePath: t.path, prunePath: pp, sourceCount: has ? t.count : nil)
        }
        let all = loaded + imported
        regions = all
        refreshSelection()   // 精簡版路徑、點數可能變了；框選範圍不受影響
        log("載入城市總表：\(all.count) 個地區（內建 \(loaded.count) + 匯入 \(imported.count)）")
    }

    private var monitor: FolderMonitor?
    private var rescanTask: Task<Void, Never>?
    private var didBootstrap = false

    private enum Keys {
        static let engineDir = "engineDir"
        static let lastFolder = "lastFolder"
        static let coordTables = "coordTables"
        static let autoMonitor = "autoMonitor"
        static let loopWait = "loopWait"
    }

    init() {
        let d = UserDefaults.standard
        // 以前指定過的資料夾如果已經不在，就改用預設位置（介面隱藏後，使用者沒辦法自己改回來）
        let savedEngine = d.string(forKey: Keys.engineDir).flatMap { DetectEngine.check(engineDir: $0).script ? $0 : nil }
        self.engineDir = savedEngine ?? AppState.defaultEngineDir
        // 舊版可存 3～9，讀進來時夾到現在的範圍；沒存過（0）就是下限 10
        self.loopWait = min(max(d.integer(forKey: Keys.loopWait), Self.loopWaitRange.lowerBound), Self.loopWaitRange.upperBound)
        if let p = d.string(forKey: Keys.lastFolder) { self.folder = URL(fileURLWithPath: p) }
        self.autoMonitor = d.bool(forKey: Keys.autoMonitor)     // init 內指派不觸發 didSet，由 bootstrap() 武裝
        if let data = d.data(forKey: Keys.coordTables),
           let tables = try? JSONDecoder().decode([CoordTable].self, from: data) {
            self.coordTables = tables
        }
    }

    /// App 啟動後呼叫一次：沒選過資料夾就自動用系統截圖位置；若之前開著自動監控就重新武裝並先掃一次。
    func bootstrap() {
        guard !didBootstrap else { return }
        didBootstrap = true
        reloadRegions()              // 掃描 grids 建立城市總表（三層分類）
        // 先前存的資料夾若已不存在 → 當作沒選過
        if let f = folder, !FileManager.default.fileExists(atPath: f.path) {
            log("先前的資料夾不存在：\(f.path)")
            folder = nil
        }
        if folder == nil {
            let loc = systemScreenshotFolder
            log("自動偵測系統截圖資料夾：\(loc.path)")
            folder = loc                 // didSet → refreshMonitor（autoMonitor 開著就會順便掃一次）
        } else {
            refreshMonitor()             // 重新武裝（若 autoMonitor）
        }
        runStartupCheck()
    }

    func useSystemScreenshotFolder() {
        redetectSystemFolder()
        folder = systemScreenshotFolder
        log("已切換到系統截圖資料夾：\(systemScreenshotFolder.path)")
    }

    func redetectSystemFolder() {
        systemScreenshotFolder = ScreenshotLocator.systemLocation()
    }

    /// 這個工作流程常用的 ~/Pictures/Screenshots（存在才回傳，供快捷按鈕）
    var picturesScreenshotFolder: URL? {
        let u = ScreenshotLocator.picturesScreenshots()
        guard FileManager.default.fileExists(atPath: u.path) else { return nil }
        guard u.standardizedFileURL != systemScreenshotFolder.standardizedFileURL else { return nil }
        return u
    }

    /// 預設 engine 資料夾：.app 在專案的 app/ 裡，engine/ 在它的上一層。
    /// App 被搬到別處時這個路徑會不存在，啟動檢查會說明怎麼處理。
    nonisolated static let engineHint = "請確認 App 放在專案的 app 資料夾裡，再到終端機執行專案裡的 setup.sh。"
    static var defaultEngineDir: String {
        Bundle.main.bundleURL
            .deletingLastPathComponent()      // 去掉 .app
            .deletingLastPathComponent()      // 去掉 app/
            .appendingPathComponent("engine").path
    }

    var engineStatus: (ok: Bool, text: String) {
        let c = DetectEngine.check(engineDir: engineDir)
        if c.python && c.script { return (true, "✅ 引擎就緒（venv + detect.py）") }
        if c.script && !c.python { return (false, "⚠️ 找到 detect.py，但缺 venv（請建立 venv）") }
        return (false, "❌ 找不到 detect.py（請確認 engine 路徑）")
    }

    // MARK: - 掃描

    func scan() async {
        guard let folder, !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        let eng = engineDir
        do {
            let output = try await Task.detached(priority: .userInitiated) {
                try DetectEngine.analyze(folder: folder, engineDir: eng)
            }.value
            scannedCount = output.results.count
            // 沒有新截圖（都整理到 processed/ 了）→ 靜默返回，避免自動監控洗版
            guard scannedCount > 0 else { return }
            log("開始掃描：\(folder.path)（\(scannedCount) 張新截圖）")
            let matched = buildResults(from: output)
            // 1) 符合的複製進結果庫 + 寫歷史（回傳指向庫內副本的列）
            if !matched.isEmpty {
                let runDir = ResultsLibrary.newRunDir(prefix: "static")
                let libItems = recordStaticMatches(matched, runDir: runDir)
                mergeResults(libItems)          // 2) 累積進右側清單（不洗掉先前找到的）
            }
            // 3) 掃過的原圖搬進 processed/（來源資料夾清空、下次不再重掃）
            let moved = moveProcessed(files: output.results.map(\.file), folder: folder)
            log("完成：新符合 \(matched.count) 張，已整理 \(moved) 張到 processed/（累計清單 \(results.count) 張）")
        } catch {
            log("錯誤：\(error.localizedDescription)")
        }
    }

    private func buildResults(from output: DetectOutput) -> [ResultItem] {
        var items: [ResultItem] = []
        for a in output.results where a.status == "map" {
            let matched = a.mushrooms.filter { m in
                guard selectedSizes.contains(m.size) else { return false }
                switch slotFilter {
                case .noOne:   return !m.attacked                 // 完全沒人打
                case .twoPlus:                                     // 還有 >=2 空位(N<=3)
                    if let f = m.free { return f >= 2 }
                    return !m.attacked                            // 空位讀不出→退回「沒人打」(保守)
                case .any:     return true
                }
            }
            guard !matched.isEmpty else { continue }
            let url = URL(fileURLWithPath: a.file)
            items.append(ResultItem(
                id: a.file,
                url: url,
                fileName: url.lastPathComponent,
                coord: AppState.parseCoord(url.lastPathComponent),
                mushrooms: matched))
        }
        // 有座標的排前面，再依檔名
        return items.sorted {
            let a = ($0.coord == nil ? 1 : 0, $0.fileName)
            let b = ($1.coord == nil ? 1 : 0, $1.fileName)
            return a < b
        }
    }

    static func parseCoord(_ s: String) -> String? {
        let pattern = #"(-?\d{1,3}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r1 = Range(m.range(at: 1), in: s),
              let r2 = Range(m.range(at: 2), in: s) else { return nil }
        return "\(s[r1]), \(s[r2])"
    }

    // MARK: - 自動監控

    private func refreshMonitor() {
        monitor?.stop()
        monitor = nil
        guard autoMonitor, let folder else { return }
        monitor = FolderMonitor(url: folder) { [weak self] in self?.scheduleRescan() }
        monitor?.start()
        log("自動監控：開啟（\(folder.lastPathComponent)）")
        scheduleRescan()   // 開啟自動監控 / 換資料夾時先掃一次，之後靠監控觸發（免手動）
    }

    private func scheduleRescan() {
        rescanTask?.cancel()
        rescanTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)   // 1.5s 防抖
            guard !Task.isCancelled else { return }
            await self?.scan()
        }
    }

    // MARK: - 座標表匯入

    private static let DECIMALS = 7   // 座標統一小數位數

    /// 清理座標文字：逐行驗證+格式化。回傳 (清理後行, 補0行數, 跳過[(原行,原因)])。
    /// 規則：① 每行須為有效座標(2個數字、lat∈[-90,90]、lon∈[-180,180])；② 小數<7位補0到7位；③ 小數>7位跳過。
    static func cleanCoords(_ text: String) -> (lines: [String], padded: Int, skipped: [(line: String, reason: String)]) {
        let re = try? NSRegularExpression(pattern: #"-?\d+(?:\.\d+)?"#)
        func nums(_ s: String) -> [String] {
            guard let re else { return [] }
            return re.matches(in: s, range: NSRange(s.startIndex..., in: s))
                     .compactMap { Range($0.range, in: s).map { String(s[$0]) } }
        }
        // 小數補0到7位；超過7位回 nil
        func pad(_ s: String) -> String? {
            let parts = s.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
            let intP = String(parts[0]); let decP = parts.count > 1 ? String(parts[1]) : ""
            if decP.count > DECIMALS { return nil }
            return intP + "." + decP + String(repeating: "0", count: DECIMALS - decP.count)
        }
        func decCount(_ s: String) -> Int {
            let p = s.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
            return p.count > 1 ? p[1].count : 0
        }
        var out: [String] = []; var padded = 0; var skipped: [(String, String)] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let ns = nums(line)
            guard ns.count >= 2, let lat = Double(ns[0]), let lon = Double(ns[1]),
                  lat >= -90, lat <= 90, lon >= -180, lon <= 180 else {
                skipped.append((line, "非座標")); continue
            }
            guard let latF = pad(ns[0]), let lonF = pad(ns[1]) else {
                skipped.append((line, "小數超過\(DECIMALS)位")); continue
            }
            if decCount(ns[0]) < DECIMALS || decCount(ns[1]) < DECIMALS { padded += 1 }
            out.append("\(latF), \(lonF)")
        }
        return (out, padded, skipped)
    }

    /// 匯入時清理後座標檔的存放目錄（App Application Support；原檔不動）。
    func importedDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("GuguDogMushroom/imported", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// 匯入座標表：需先指定國家(最高分類)、地區名、時區(GMT偏移秒)。會做座標格式檢查+補0，寫清理後的副本(原檔不動)。
    func importCoordTable(from url: URL, country: String, name: String, tzOffset: Int) {
        let c = country.trimmingCharacters(in: .whitespaces).isEmpty ? "自訂" : country.trimmingCharacters(in: .whitespaces)
        let n = name.trimmingCharacters(in: .whitespaces).isEmpty ? url.deletingPathExtension().lastPathComponent : name.trimmingCharacters(in: .whitespaces)
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else {
            log("⚠️ 匯入失敗：讀不到檔案 \(url.lastPathComponent)"); return
        }
        let res = AppState.cleanCoords(raw)
        // 跳過的行寫 console 讓使用者知道
        if !res.skipped.isEmpty {
            let overCnt = res.skipped.filter { $0.reason.hasPrefix("小數超過") }.count
            let badCnt = res.skipped.count - overCnt
            log("⚠️ 匯入略過 \(res.skipped.count) 行（小數超過7位 \(overCnt)、非座標 \(badCnt)）：")
            for s in res.skipped.prefix(40) { log("   略過[\(s.reason)]：\(s.line)") }
            if res.skipped.count > 40 { log("   …另有 \(res.skipped.count - 40) 行（詳見上）") }
        }
        guard !res.lines.isEmpty else {
            log("⚠️ 匯入失敗：『\(url.lastPathComponent)』沒有有效座標（格式需為一行一組「緯度, 經度」）"); return
        }
        // 寫清理後副本（檔名加國家前綴避免同名衝突）
        let dest = importedDir().appendingPathComponent("\(c)_\(url.lastPathComponent)")
        do { try (res.lines.joined(separator: "\n") + "\n").write(to: dest, atomically: true, encoding: .utf8) }
        catch { log("⚠️ 寫入清理後座標檔失敗：\(error.localizedDescription)"); return }

        let table = CoordTable(name: n, path: dest.path, count: res.lines.count, country: c, tzOffset: tzOffset)
        if let i = coordTables.firstIndex(where: { $0.path == dest.path }) {
            coordTables[i] = table
        } else {
            coordTables.append(table)
        }
        reloadRegions()   // 併入選範圍三層分類
        log("✅ 匯入 \(c) / \(n)：有效 \(res.lines.count) 點（補0 \(res.padded) 點，略過 \(res.skipped.count) 行），GMT\(tzOffset >= 0 ? "+" : "")\(tzOffset/3600)")
    }

    func removeCoordTable(_ table: CoordTable) {
        coordTables.removeAll { $0.id == table.id }
    }

    // MARK: - 選範圍（城市/地區）

    /// 單選（舊介面）：只選這一區；再點一次取消。多選請用 toggleSelection。
    func selectRegion(_ r: Region) {
        applySelection(selectedRegionIDs == [r.id] ? [] : [r.id])
    }

    /// 只選整個大地區（舊介面）：取代目前勾選；已是整區再點一次取消。要在現有勾選上加整區請用 toggleBig。
    func selectBigRegion(country: String, big: String, cities: [Region]) {
        let ids = Set(cities.map(\.id))
        applySelection(selectedRegionIDs == ids ? [] : ids)
    }

    /// 整區範圍的 id（用在暫存檔與輸出資料夾名，只用英數）：取第一個小地區所在資料夾名。
    static func bigRegionID(country: String, big: String, cities: [Region]) -> String {
        let dir = cities.first?.filePath.map { (($0 as NSString).deletingLastPathComponent as NSString).lastPathComponent }
        let raw = dir ?? cities.first?.id ?? big
        return "big_" + raw.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
    }

    func regionText(_ r: Region) -> String {
        r.loadCoords().joined(separator: "\n") + "\n"
    }

    func copyRegionCoords(_ r: Region) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(regionText(r), forType: .string)
        log("已複製 \(r.name) 的 \(r.count) 個座標到剪貼簿")
    }

    // MARK: - 巡座標掃描（階段 2）

    func startCoordScan() {
        guard !isLoopScanning else { return }
        guard !isPruning else { log("剪枝進行中（虛擬手機一次只能做一件事），等它結束或先停止"); return }
        guard let region = selectedRegion else { log("請先在『選範圍』選一個城市/地區"); return }
        guard !selectedSizes.isEmpty else { log("請至少選一個尺寸"); return }
        if deferUntilStartupCheckDone("掃描", { [weak self] in self?.startCoordScan() }) { return }

        let safeID = ResultsLibrary.sanitize(region.id)
        let tmp = (NSTemporaryDirectory() as NSString).appendingPathComponent("guguscan_\(safeID).txt")
        do { try regionText(region).write(toFile: tmp, atomically: true, encoding: .utf8) }
        catch { log("寫入暫存座標失敗：\(error.localizedDescription)"); return }

        // 輸出到 App 專屬結果庫（不寫進使用者的截圖資料夾）
        let outdir = ResultsLibrary.newRunDir(prefix: "scan_\(safeID)").path

        results = []
        loopDone = 0; loopTotal = region.count; loopCurrent = ""; loopPruned = 0
        isLoopScanning = true
        log("開始巡座標掃描：\(region.name)（\(region.count) 點，等待 \(loopWait)s/點）")

        do {
            try loopEngine.start(
                engineDir: engineDir, coordsFile: tmp,
                wantGiant: selectedSizes.contains(.giant),
                wantNormal: selectedSizes.contains(.normal),
                slot: { switch slotFilter { case .noOne: return "noone"; case .twoPlus: return "free2"; case .any: return "any" } }(),
                wait: loopWait, outdir: outdir,
                onLine: { [weak self] in self?.handleLoopLine($0, outdir: outdir) },
                onExit: { [weak self] in self?.handleLoopExit($0) })
        } catch {
            log("錯誤：\(error.localizedDescription)"); isLoopScanning = false
        }
    }

    func stopCoordScan() {
        loopEngine.stop()
        log("已要求停止巡座標掃描…")
    }

    private func handleLoopLine(_ raw: String, outdir: String) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        log(t)
        if let m = Self.firstMatch(#"\[(\d+)/(\d+)\]\s*(-?[0-9.]+),\s*(-?[0-9.]+)"#, in: t) {
            loopDone = Int(m[1]) ?? loopDone
            loopTotal = Int(m[2]) ?? loopTotal
            loopCurrent = "\(m[3]), \(m[4])"
        }
        if t.contains("刪點") { loopPruned += 1 }
        if t.contains("✅"), let m = Self.firstMatch(#"存\s+(-?[0-9.]+)_(-?[0-9.]+)\.png"#, in: t) {
            let lat = m[1], lon = m[2]
            let url = URL(fileURLWithPath: outdir).appendingPathComponent("\(lat)_\(lon).png")
            let mush = parseSizesFromMatchLine(t)
            let item = ResultItem(id: url.path, url: url, fileName: url.lastPathComponent,
                                  coord: "\(lat), \(lon)", mushrooms: mush)
            if !results.contains(where: { $0.id == item.id }) { results.append(item) }
            // 寫進歷史庫（未來「歷史掃到菇」頁面讀 history.json）
            let sizes = ScanSize.allCases.filter { s in mush.contains { $0.size == s } }
            let frees = Self.parseFrees(t)
            let attacked = (slotFilter != .noOne) && (frees.max().map { $0 < 5 } ?? false)
            history.add(HistoryRecord(id: UUID().uuidString, coord: "\(lat), \(lon)",
                sizes: sizes, count: mush.count, attacked: attacked, free: frees.max(), people: nil,
                source: selectedRegion?.name ?? "巡座標", mode: "巡座標", foundAt: Date(), imagePath: url.path))
        }
    }

    private func handleLoopExit(_ code: Int32) {
        isLoopScanning = false
        log("巡座標掃描結束（code \(code)）：符合 \(results.count)、刪除 \(loopPruned)")
    }

    private func parseSizesFromMatchLine(_ t: String) -> [Mushroom] {
        let n = max(Int(Self.firstMatch(#"x(\d+)"#, in: t)?[1] ?? "1") ?? 1, 1)
        let hasG = t.contains("巨大"), hasN = t.contains("一般")
        // ✅ 行帶「空位N/…」（scan_filter 去重後的空位值）→ 據此還原每顆的有人打/空位狀態。
        // 否則全部寫死 attacked:false，會把「有人打·滿位(空位0)」的活動菇誤標成「沒人打」。
        // noOne 模式符合的菇一定沒人打(空位5)；空位<5=有人打；配不到空位值時保守視為有人打·空位未知。
        let frees = Self.parseFrees(t)
        let noOne = (slotFilter == .noOne)
        var out: [Mushroom] = []
        for i in 0..<n {
            let size: ScanSize = hasG && hasN ? (i == 0 ? .giant : .normal) : (hasG ? .giant : .normal)
            let f: Int? = i < frees.count ? frees[i] : (noOne ? 5 : nil)
            let attacked = noOne ? false : (f.map { $0 < 5 } ?? true)
            out.append(Mushroom(size: size, attacked: attacked, people: nil, free: f,
                                 peopleWhite: 0, capArea: 0, x: i, y: 0, r: 0))
        }
        return out
    }

    static func firstMatch(_ pattern: String, in s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        var groups: [String] = []
        for i in 0..<m.numberOfRanges {
            if let r = Range(m.range(at: i), in: s) { groups.append(String(s[r])) } else { groups.append("") }
        }
        return groups
    }

    // MARK: - 工具

    func log(_ s: String) {
        let ts = Self.timeFormatter.string(from: Date())
        logLines.append("[\(ts)] \(s)")
        if logLines.count > 300 { logLines.removeFirst(logLines.count - 300) }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    private func persistFolder() {
        UserDefaults.standard.set(folder?.path, forKey: Keys.lastFolder)
    }
    private func persistTables() {
        if let data = try? JSONEncoder().encode(coordTables) {
            UserDefaults.standard.set(data, forKey: Keys.coordTables)
        }
    }
}
