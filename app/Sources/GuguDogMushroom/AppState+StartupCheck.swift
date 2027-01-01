import Foundation

// MARK: - 啟動檢查（模擬器／虛擬手機／皮克敏地圖畫面）
extension AppState {
    var isStartupChecking: Bool {
        if case .running = startupCheck { return true }
        return false
    }

    /// 掃描、剪枝、前往正在用虛擬手機。
    var isUsingPhone: Bool { isLoopScanning || isPruning || isTeleporting }

    func runStartupCheck(open: Bool = false) {
        guard !isStartupChecking, !isUsingPhone else { return }
        startupCheck = .running("正在檢查虛擬手機…")
        let dir = engineDir
        Task.detached {
            let result = StartupCheckEngine.run(engineDir: dir, open: open) { text in
                Task { @MainActor in
                    if self.isStartupChecking { self.startupCheck = .running(text) }
                }
            }
            await MainActor.run { self.finishStartupCheck(result) }
        }
    }

    private func finishStartupCheck(_ r: StartupResult) {
        startupCheck = .done(r)
        log(r.ready ? "✅ 啟動檢查通過" : "⚠️ 啟動檢查：" + r.items.filter { $0.state != .ok }.map(\.text).joined(separator: "、"))
        let next = afterStartupCheck
        afterStartupCheck = nil
        next?()
    }

    /// 檢查會動到皮克敏畫面，所以檢查中按下的動作先記著，結束後自動開始。回傳 true＝已排隊。
    func deferUntilStartupCheckDone(_ name: String, _ action: @escaping () -> Void) -> Bool {
        guard isStartupChecking else { return false }
        afterStartupCheck = action
        log("正在檢查虛擬手機，完成後自動開始\(name)")
        return true
    }
}
