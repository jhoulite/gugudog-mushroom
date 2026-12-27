import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - 左側控制面板入口：活動菇樣本

/// 控制面板裡的 GroupBox：顯示當月樣本狀態 + 開啟管理 sheet。
struct EventSampleBox: View {
    @EnvironmentObject var state: AppState
    @State private var show = false
    @State private var tick = 0          // sheet 關閉後 +1，強制重算狀態

    var body: some View {
        GroupBox(label: Text("活動菇樣本").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 8) {
                Text("每月活動菇長相會換。上傳當月『巨大／一般』截圖後按校準，偵測就自動跟著更新（不用改程式、不用找 AI）。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("管理活動菇樣本…") { show = true }
                        .controlSize(.small)
                    Text(statusText)
                        .font(.system(size: 11))
                        .foregroundStyle(statusDone ? .green : .secondary)
                        .id(tick)
                }
            }
            .padding(6)
        }
        .sheet(isPresented: $show, onDismiss: { tick += 1 }) {
            EventSampleSheet(referenceDir: state.referenceDir, engineDir: state.engineDir)
                .sketchSkin(dots: false)
        }
    }

    // 以當月份快速查一下必填是否齊全（給 GroupBox 顯示用；sheet 內才是完整管理）
    private var store: EventSampleStore { EventSampleStore(referenceDir: state.referenceDir) }
    private var statusDone: Bool { _ = tick; return store.requiredDone }
    private var statusText: String {
        _ = tick
        let s = store
        return "本月 \(s.sanitizedMonth)：" + (s.requiredDone ? "必填已齊 ✓" : "尚缺必填")
    }
}

// MARK: - 管理 sheet

struct EventSampleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store: EventSampleStore
    let engineDir: String

    @State private var calibrating = false
    @State private var calibResult: String?
    @State private var calibOK = false
    @State private var activeMonth: String?

    init(referenceDir: String, engineDir: String) {
        self.engineDir = engineDir
        _store = StateObject(wrappedValue: EventSampleStore(referenceDir: referenceDir))
    }

    private var canCalibrate: Bool {
        store.has(EventSampleSlot.all[0]) || store.has(EventSampleSlot.all[1])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("更新活動菇外觀樣本").font(.system(size: 15, weight: .semibold))
            Text("每個月活動菇的顏色／造型會換。上傳當月截圖後，按下面的「用樣本重新校準偵測」，就會改抓當月的菇。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text("月份資料夾").font(.system(size: 11)).foregroundStyle(.secondary)
                TextField("yyyy-MM", text: $store.month)
                    .frame(width: 130)
                    .onChange(of: store.month) { _ in store.refresh() }
                Spacer()
                Text(store.requiredDone ? "必填已齊 ✓" : "尚缺必填")
                    .font(.system(size: 11))
                    .foregroundStyle(store.requiredDone ? .green : .orange)
            }

            ScrollView {
                VStack(spacing: 12) {
                    ForEach(EventSampleSlot.all) { slot in
                        EventSampleRow(slot: slot, store: store)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: 330)

            Divider()

            // 校準：用樣本自動學這個月的菇 → 更新偵測（不用改程式/找 AI）
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("偵測校準").font(.system(size: 13, weight: .semibold))
                    Text(activeMonth.map { "目前偵測：\($0)" } ?? "目前偵測：預設（萬聖節橘）")
                        .font(.system(size: 11))
                        .foregroundStyle(activeMonth != nil ? .green : .secondary)
                }
                Text("用上面的樣本自動學這個月活動菇的顏色與大小，直接套用到偵測 —— 不用改程式、也不用找 AI。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("用樣本重新校準偵測") { runCalibrate() }
                        .controlSize(.small)
                        .disabled(!canCalibrate || calibrating)
                    if calibrating { ProgressView().controlSize(.small) }
                }
                if !canCalibrate {
                    Text("先上傳至少一張『沒人打』樣本（巨大或一般）再校準。")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                if let r = calibResult {
                    Text((calibOK ? "✓ " : "⚠️ ") + r)
                        .font(.system(size: 11))
                        .foregroundStyle(calibOK ? .green : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Button("在 Finder 開啟資料夾") {
                    NSWorkspace.shared.open(store.ensureDir())
                }
                .controlSize(.small)
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 580)
        .onAppear { activeMonth = CalibrateEngine.activeMonth(engineDir: engineDir) }
    }

    private func runCalibrate() {
        calibrating = true; calibResult = nil
        _ = store.ensureDir()
        let dir = store.monthDir
        let eng = engineDir
        Task.detached {
            let res = CalibrateEngine.run(engineDir: eng, monthDir: dir)
            await MainActor.run {
                calibrating = false
                calibOK = res.ok
                calibResult = res.summary
                activeMonth = CalibrateEngine.activeMonth(engineDir: eng)
            }
        }
    }
}

// MARK: - 單一樣本列

private struct EventSampleRow: View {
    let slot: EventSampleSlot
    @ObservedObject var store: EventSampleStore

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            thumb
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(slot.title).font(.system(size: 13, weight: .semibold))
                    Text(slot.required ? "必填" : "選填")
                        .font(.system(size: 11))
                        .foregroundStyle(slot.required ? .orange : .secondary)
                    if store.has(slot) {
                        Text("已上傳 ✓").font(.system(size: 11)).foregroundStyle(.green)
                    }
                }
                Text("尺寸：\(slot.sizeLabel)　　狀態：\(slot.peopleLabel)")
                    .font(.system(size: 11))
                Text(slot.hint)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(store.has(slot) ? "替換截圖…" : "上傳截圖…") { pick() }
                        .controlSize(.small)
                    if store.has(slot) {
                        Button("移除") { store.remove(slot) }
                            .controlSize(.small)
                    }
                }
                .padding(.top, 1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08)))
    }

    @ViewBuilder private var thumb: some View {
        let uploaded = store.thumbnail(for: slot)
        let example = store.exampleImage(for: slot)
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05))
            if let img = uploaded {
                Image(nsImage: img).resizable().scaledToFill()
            } else if let ex = example {
                Image(nsImage: ex).resizable().scaledToFill().opacity(0.45)
            } else {
                Image(systemName: "photo").font(.system(size: 20)).foregroundStyle(.secondary)
            }
        }
        .frame(width: 104, height: 150)
        // 標籤要疊在固定尺寸的框上：放進 ZStack 會被 scaledToFill 的圖撐高，推到框外裁掉
        .overlay(alignment: .bottom) {
            if uploaded == nil && example != nil {
                Text("參考（上次）")
                    .font(.system(size: 11)).foregroundStyle(CC.ink)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(CC.panel))
                    .padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "選擇截圖"
        if panel.runModal() == .OK, let url = panel.url {
            store.importFile(url, to: slot)
        }
    }
}
