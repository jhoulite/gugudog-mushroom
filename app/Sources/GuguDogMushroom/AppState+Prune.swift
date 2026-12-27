import Foundation

/// 座標剪枝：在 App 裡挑小地區排進清單，依序跑 engine/prune_coords.sh，
/// 每剪完一個就寫出它的精簡表（Region.prunePath）並重新載入，選範圍改用精簡版（綠勾）。
/// 剪枝一律從原始座標檔（Region.sourcePath）重剪；中途停止時丟掉進行中的半成品，已剪完的保留。
extension AppState {

    func isQueuedForPrune(_ r: Region) -> Bool { pruneQueueIDs.contains(r.id) }

    /// 清單內原始點數合計
    var pruneQueuePoints: Int { pruneQueue.reduce(0) { $0 + ($1.sourceCount ?? $1.count) } }

    /// 剪刀鈕：加入／移出剪枝清單
    func togglePrune(_ r: Region) {
        guard r.canPrune else { log("「\(r.name)」沒有原始座標檔，不能剪枝"); return }
        if let i = pruneQueue.firstIndex(where: { $0.id == r.id }) {
            if isPruning && i == 0 { log("「\(r.name)」正在剪枝，要移除請先按停止"); return }
            pruneQueue.remove(at: i)
        } else {
            pruneQueue.append(r)
        }
    }

    /// 把目前勾選的小地區全部加入清單（含整區勾選）；框選範圍沒有原始檔，不能剪。
    func addSelectionToPruneQueue() {
        let rs = selectedBigMembers.isEmpty ? [selectedRegion].compactMap { $0 } : selectedBigMembers
        var added = 0
        for r in rs where r.canPrune && !isQueuedForPrune(r) {
            pruneQueue.append(r); added += 1
        }
        log("剪枝清單加入 \(added) 個小地區（共 \(pruneQueue.count) 個、\(pruneQueuePoints) 點）")
    }

    /// 清空清單（剪枝中則保留正在剪的那一個）
    func clearPruneQueue() {
        pruneQueue = isPruning ? Array(pruneQueue.prefix(1)) : []
    }

    func startPrune() {
        guard !isPruning else { return }
        guard !isLoopScanning else { log("巡座標掃描進行中（BlueStacks 一次只能做一件事），等它結束或先停止"); return }
        guard !pruneQueue.isEmpty else { log("剪枝清單是空的"); return }
        if deferUntilStartupCheckDone("剪枝", { [weak self] in self?.startPrune() }) { return }
        isPruning = true
        pruneStopRequested = false
        pruneDeleted = 0; pruneFinished = 0
        log("開始剪枝：\(pruneQueue.count) 個小地區（\(pruneQueuePoints) 點，等待 \(loopWait)s/點）")
        runNextPrune()
    }

    func stopPrune() {
        pruneStopRequested = true
        pruneEngine.stop()
        log("已要求停止剪枝…（已剪完的小地區保留精簡版）")
    }

    private func runNextPrune() {
        guard !pruneStopRequested, let r = pruneQueue.first else { finishPrune(); return }
        guard let src = r.sourcePath, let out = r.prunePath else {
            log("⚠️ 「\(r.name)」不能剪枝，跳過"); pruneQueue.removeFirst(); runNextPrune(); return
        }
        try? FileManager.default.createDirectory(atPath: (out as NSString).deletingLastPathComponent,
                                                 withIntermediateDirectories: true)
        pruneCurrent = "\(r.bigRegion) · \(r.name)"
        pruneDone = 0
        pruneTotal = r.sourceCount ?? r.count
        do {
            try pruneEngine.start(engineDir: engineDir, coordsFile: src, outFile: out, wait: loopWait,
                                  onLine: { [weak self] in self?.handlePruneLine($0) },
                                  onExit: { [weak self] in self?.handlePruneExit($0, region: r, out: out) })
        } catch {
            log("剪枝錯誤：\(error.localizedDescription)")
            finishPrune()
        }
    }

    private func handlePruneLine(_ raw: String) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        log(t)
        if let m = Self.firstMatch(#"\[(\d+)/(\d+)\]"#, in: t) {
            pruneDone = Int(m[1]) ?? pruneDone
            pruneTotal = Int(m[2]) ?? pruneTotal
        }
        if t.contains("→ 刪") { pruneDeleted += 1 }
    }

    private func handlePruneExit(_ code: Int32, region r: Region, out: String) {
        if code == 0 && !pruneStopRequested && FileManager.default.fileExists(atPath: out) {
            pruneFinished += 1
            pruneQueue.removeAll { $0.id == r.id }
            log("✂️ 剪枝完成：\(r.bigRegion) · \(r.name) → 精簡表 \(RegionCatalog.countLines(out)) 點（原 \(r.sourceCount ?? r.count) 點）")
            reloadRegions()
            runNextPrune()
        } else {
            try? FileManager.default.removeItem(atPath: out + ".partial")   // 丟掉半成品，原本的表不變
            if code != 0 && !pruneStopRequested {
                log("⚠️ 剪枝「\(r.name)」異常結束（code \(code)），清單暫停（ADB/BlueStacks 有開？）")
            }
            finishPrune()
        }
    }

    private func finishPrune() {
        isPruning = false
        pruneCurrent = ""
        log("剪枝結束：完成 \(pruneFinished) 個小地區、刪除 \(pruneDeleted) 點"
            + (pruneQueue.isEmpty ? "" : "，清單還剩 \(pruneQueue.count) 個"))
    }
}
