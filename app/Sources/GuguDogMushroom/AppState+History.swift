import Foundation

// MARK: - 結果庫 / 歷史 / processed 整理（靜態掃描用）+ 未來「歷史頁」會用到的座標表 helper
//
// 設計見 docs/RESULTS_LIBRARY.md。這裡集中「掃到菇之後怎麼存、怎麼整理來源資料夾、
// 怎麼把歷史座標存成座標表」的邏輯，讓 AppState.swift 本體維持最小改動，
// 也讓未來的「歷史掃到菇」頁面只要接 UI、不用再動資料層。
extension AppState {

    // MARK: 靜態掃描後處理

    /// 把「符合篩選」的截圖複製進結果庫子夾 + 各寫一筆歷史紀錄。
    /// 回傳「指向庫內副本」的結果列（原圖稍後會被搬到 processed/，所以清單要用庫內副本才開得起來）。
    @discardableResult
    func recordStaticMatches(_ items: [ResultItem], runDir: URL) -> [ResultItem] {
        let fm = FileManager.default
        var out: [ResultItem] = []
        for it in items {
            // 庫內副本檔名：沿用原名，撞名就加短亂碼
            var dest = runDir.appendingPathComponent(it.url.lastPathComponent)
            if fm.fileExists(atPath: dest.path) {
                let base = it.url.deletingPathExtension().lastPathComponent
                let ext = it.url.pathExtension.isEmpty ? "png" : it.url.pathExtension
                dest = runDir.appendingPathComponent("\(base)_\(UUID().uuidString.prefix(6)).\(ext)")
            }
            do { try fm.copyItem(at: it.url, to: dest) }
            catch { log("⚠️ 複製 \(it.url.lastPathComponent) 進結果庫失敗：\(error.localizedDescription)"); continue }

            let frees = it.mushrooms.compactMap(\.free)
            history.add(HistoryRecord(
                id: UUID().uuidString,
                coord: it.coord,
                sizes: it.sizesPresent,
                count: it.mushrooms.count,
                attacked: it.attackedCount > 0,
                free: frees.max(),
                people: it.mushrooms.count == 1 ? it.mushrooms[0].people : nil,
                source: folder?.lastPathComponent ?? "截圖",
                mode: "現有截圖",
                foundAt: Date(),
                imagePath: dest.path))

            out.append(ResultItem(id: dest.path, url: dest, fileName: dest.lastPathComponent,
                                  coord: it.coord, mushrooms: it.mushrooms))
        }
        return out
    }

    /// 把這批掃過的原圖搬進 `<folder>/processed/`，避免下次重掃、也讓來源資料夾清爽。回傳搬動數。
    func moveProcessed(files: [String], folder: URL) -> Int {
        let fm = FileManager.default
        let processed = folder.appendingPathComponent("processed", isDirectory: true)
        try? fm.createDirectory(at: processed, withIntermediateDirectories: true)
        var moved = 0
        for path in files {
            let src = URL(fileURLWithPath: path)
            // 只搬還在來源「頂層」的檔（detect 非遞迴，理論上都是頂層；保險起見再確認）
            guard src.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL else { continue }
            var dest = processed.appendingPathComponent(src.lastPathComponent)
            if fm.fileExists(atPath: dest.path) {
                let base = src.deletingPathExtension().lastPathComponent
                let ext = src.pathExtension.isEmpty ? "png" : src.pathExtension
                dest = processed.appendingPathComponent("\(base)_\(Int(Date().timeIntervalSince1970)).\(ext)")
            }
            do { try fm.moveItem(at: src, to: dest); moved += 1 }
            catch { log("⚠️ 搬移 \(src.lastPathComponent) 到 processed/ 失敗：\(error.localizedDescription)") }
        }
        return moved
    }

    /// 把新找到的符合列累積進右側清單（依 id 去重；不洗掉先前找到的）。
    func mergeResults(_ items: [ResultItem]) {
        for it in items where !results.contains(where: { $0.id == it.id }) {
            results.append(it)
        }
    }

    // MARK: 給巡座標 ✅ 行解析空位（"… 空位5/3" → [5,3]）

    static func parseFrees(_ t: String) -> [Int] {
        guard let m = firstMatch(#"空位([0-9/]+)"#, in: t) else { return [] }
        return m[1].split(separator: "/").compactMap { Int($0) }
    }

    // MARK: 未來「歷史掃到菇」頁面要用的座標表匯出（現在先備好，頁面只接 UI）

    /// 用一批座標字串新建一個座標表（存進匯入目錄、併入「我的座標表」三層分類）。
    /// 供未來頁「複選紀錄 → 新增座標表」。回傳成功與否。
    @discardableResult
    func createCoordTable(name: String, country: String, tzOffset: Int, coords: [String]) -> Bool {
        let cleaned = AppState.cleanCoords(coords.joined(separator: "\n"))
        guard !cleaned.lines.isEmpty else { log("⚠️ 沒有有效座標可建立座標表"); return false }
        let c = country.trimmingCharacters(in: .whitespaces).isEmpty ? "自訂" : country.trimmingCharacters(in: .whitespaces)
        let n = name.trimmingCharacters(in: .whitespaces).isEmpty ? "掃到的菇" : name.trimmingCharacters(in: .whitespaces)
        let stamp = ResultsLibrary.stampFormatter.string(from: Date())
        let dest = importedDir().appendingPathComponent("\(c)_\(ResultsLibrary.sanitize(n))_\(stamp).txt")
        do { try (cleaned.lines.joined(separator: "\n") + "\n").write(to: dest, atomically: true, encoding: .utf8) }
        catch { log("⚠️ 寫入座標表失敗：\(error.localizedDescription)"); return false }
        let table = CoordTable(name: n, path: dest.path, count: cleaned.lines.count, country: c, tzOffset: tzOffset)
        coordTables.append(table)
        reloadRegions()
        log("✅ 已建立座標表『\(c) / \(n)』：\(cleaned.lines.count) 點")
        return true
    }

    /// 把一批座標加進既有座標表（去重後 append 到該表檔案、更新點數）。
    /// 供未來頁「複選紀錄 → 加進現有座標表」。回傳實際新增點數。
    @discardableResult
    func appendCoords(_ coords: [String], to table: CoordTable) -> Int {
        guard let existing = try? String(contentsOfFile: table.path, encoding: .utf8) else {
            log("⚠️ 讀不到座標表檔案：\(table.path)"); return 0
        }
        var seen = Set(existing.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        var added: [String] = []
        for line in AppState.cleanCoords(coords.joined(separator: "\n")).lines where seen.insert(line).inserted {
            added.append(line)
        }
        guard !added.isEmpty else { log("這些座標都已在『\(table.name)』中，沒有新增"); return 0 }
        let newText = existing + (existing.hasSuffix("\n") || existing.isEmpty ? "" : "\n")
            + added.joined(separator: "\n") + "\n"
        do { try newText.write(toFile: table.path, atomically: true, encoding: .utf8) }
        catch { log("⚠️ 寫入座標表失敗：\(error.localizedDescription)"); return 0 }
        if let i = coordTables.firstIndex(where: { $0.id == table.id }) {
            coordTables[i].count += added.count
        }
        reloadRegions()
        log("✅ 已把 \(added.count) 個座標加進『\(table.name)』")
        return added.count
    }
}
