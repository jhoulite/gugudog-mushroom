import SwiftUI
import AppKit

// MARK: - 歷史掃到菇頁面
//
// 瀏覽「結果庫」累積的歷史紀錄（history.json / HistoryStore），可複選後：
//   - 手動清除（單筆 / 複選 / 全部）→ HistoryStore.delete / clear（連圖片一起刪）
//   - 存成新座標表            → AppState.createCoordTable
//   - 加進現有座標表          → AppState.appendCoords
// 資料層全部現成（見 docs/RESULTS_LIBRARY.md 第 6 節），這裡只接 UI。
// 由 ContentView 的「掃描結果」標題列「歷史」鈕以 sheet 呈現。
// 風格：先用原生 GroupBox/List（與 ContentView 一致）；之後 C 塗鴉本套皮再一起 themed。
struct HistoryView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var history: HistoryStore
    @Environment(\.dismiss) private var dismiss

    @State private var selection: Set<String> = []
    @State private var status: String?          // 操作後的即時提示（存了幾點、刪了幾筆…）
    @State private var showNewTable = false      // 新增座標表 popover
    @State private var confirmDeleteSel = false
    @State private var confirmClearAll = false

    // 新座標表表單
    @State private var newCountry = "自訂"
    @State private var newName = "掃到的菇"
    @State private var newTZ = 8

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_TW")
        f.dateFormat = "yyyy/M/d(E) HH:mm"
        return f
    }()

    /// 已選紀錄中可匯出的座標（去重、去掉無座標者）。
    private var selectedCoords: [String] { history.coords(for: selection) }
    /// 已選但無座標（現有截圖且檔名無座標）→ 不能匯出。
    private var selectedNoCoordCount: Int {
        history.records.filter { selection.contains($0.id) && $0.coord == nil }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            actionBar
            Divider()
            content
            if let status {
                Divider()
                Text(status).font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 720, idealWidth: 840, minHeight: 520, idealHeight: 640)
    }

    // MARK: 標題列

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
            Text("歷史掃到菇").font(.system(size: 15, weight: .semibold))
            Text("\(history.count) 筆\(selection.isEmpty ? "" : " · 已選 \(selection.count)")")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
            Button("完成") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    // MARK: 動作列

    private var actionBar: some View {
        HStack(spacing: 8) {
            Button(selection.count == history.count && !history.records.isEmpty ? "取消全選" : "全選") {
                if selection.count == history.count { selection.removeAll() }
                else { selection = Set(history.records.map(\.id)) }
            }
            .disabled(history.records.isEmpty)

            Divider().frame(height: 16)

            // 存成座標表（新增 / 加進現有）
            Button {
                newName = defaultTableName()
                showNewTable = true
            } label: {
                Label("存成新座標表…", systemImage: "rectangle.stack.badge.plus")
            }
            .disabled(selectedCoords.isEmpty)
            .popover(isPresented: $showNewTable, arrowEdge: .bottom) { newTableForm }

            Menu {
                if state.coordTables.isEmpty {
                    Text("還沒有可加入的座標表")
                } else {
                    ForEach(state.coordTables) { t in
                        Button("\(t.country) · \(t.name)（\(t.count) 點）") { appendTo(t) }
                    }
                }
            } label: {
                Label("加進現有座標表", systemImage: "text.badge.plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(selectedCoords.isEmpty || state.coordTables.isEmpty)

            Spacer()

            Button(role: .destructive) { confirmDeleteSel = true } label: {
                Label("刪除選取", systemImage: "trash")
            }
            .disabled(selection.isEmpty)
            .confirmationDialog("刪除選取的 \(selection.count) 筆紀錄？截圖會一併刪除，無法復原。",
                                isPresented: $confirmDeleteSel, titleVisibility: .visible) {
                Button("刪除 \(selection.count) 筆", role: .destructive) { deleteSelected() }
                Button("取消", role: .cancel) {}
            }

            Button(role: .destructive) { confirmClearAll = true } label: {
                Label("全部清除", systemImage: "trash.slash")
            }
            .disabled(history.records.isEmpty)
            .confirmationDialog("清除全部 \(history.count) 筆歷史？截圖會一併刪除，無法復原。",
                                isPresented: $confirmClearAll, titleVisibility: .visible) {
                Button("全部清除", role: .destructive) { clearAll() }
                Button("取消", role: .cancel) {}
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    // MARK: 內容（清單 / 空狀態）

    @ViewBuilder
    private var content: some View {
        if history.records.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "mushroom").font(.system(size: 40)).foregroundStyle(.secondary)
                Text("還沒有歷史紀錄。巡座標掃描或掃描現有截圖找到符合的菇後，就會累積在這裡。")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(40)
        } else {
            List {
                ForEach(history.records) { rec in
                    HistoryRow(rec: rec,
                               selected: selection.contains(rec.id),
                               toggle: { toggle(rec.id) })
                        .listRowBackground(CC.readingBg)
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)      // §2.7 讓 List 吃 readingBg、不要原生深底
            .background(CC.readingBg)
        }
    }

    // MARK: 新座標表 popover

    private var newTableForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("新增座標表").font(.system(size: 15, weight: .semibold))
            Text("把已選的 \(selectedCoords.count) 個座標存成一張新表。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("國家 / 最高分類")
                    TextField("例：日本、台灣、自訂", text: $newCountry).frame(width: 200)
                }
                GridRow {
                    Text("表名稱")
                    TextField("例：台北沒人打的菇", text: $newName).frame(width: 200)
                }
                GridRow {
                    Text("時區")
                    Picker("", selection: $newTZ) {
                        ForEach(TZOption.all) { o in Text(o.label).tag(o.hours) }
                    }.labelsHidden().frame(width: 200)
                }
            }
            HStack {
                Spacer()
                Button("取消") { showNewTable = false }
                Button("建立") { createTable() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedCoords.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    // MARK: 動作

    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    private func defaultTableName() -> String {
        // 用已選的第一筆的來源當預設表名，沒有就「掃到的菇」
        if let first = history.records.first(where: { selection.contains($0.id) }) {
            return first.source.isEmpty ? "掃到的菇" : first.source
        }
        return "掃到的菇"
    }

    private func createTable() {
        let coords = selectedCoords
        let ok = state.createCoordTable(name: newName, country: newCountry,
                                        tzOffset: newTZ * 3600, coords: coords)
        showNewTable = false
        status = ok
            ? "✅ 已把 \(coords.count) 個座標存成新表『\(newCountry) · \(newName)』。"
            : "⚠️ 建立座標表失敗（沒有有效座標？詳見主視窗記錄）。"
    }

    private func appendTo(_ t: CoordTable) {
        let coords = selectedCoords
        let added = state.appendCoords(coords, to: t)
        status = added > 0
            ? "✅ 已把 \(added) 個座標加進『\(t.country) · \(t.name)』（重複的已略過）。"
            : "這些座標都已在『\(t.name)』中，沒有新增。"
    }

    private func deleteSelected() {
        let n = selection.count
        history.delete(ids: selection)
        selection.removeAll()
        status = "已刪除 \(n) 筆紀錄。"
    }

    private func clearAll() {
        let n = history.count
        history.clear()
        selection.removeAll()
        status = "已清除全部 \(n) 筆歷史。"
    }
}

// MARK: - 一列歷史紀錄

private struct HistoryRow: View {
    @EnvironmentObject var state: AppState
    let rec: HistoryRecord
    let selected: Bool
    let toggle: () -> Void

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_TW")
        f.dateFormat = "yyyy/M/d HH:mm"
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: toggle) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)

            HistoryThumb(path: rec.imagePath)
                .frame(width: 60, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                .onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: rec.imagePath)) }
                .help("點縮圖開檔")

            VStack(alignment: .leading, spacing: 6) {
                // 座標 + 複製
                HStack(spacing: 6) {
                    Label(rec.coord ?? "未知座標（無法匯出）", systemImage: "location")
                        .font(.callout)
                        .foregroundStyle(rec.coord == nil ? .secondary : .primary)
                    if let c = rec.coord {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(c, forType: .string)
                        } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless).controlSize(.small)
                        .help("複製座標")

                        Button { state.goTo(c) } label: {
                            if state.isTeleporting && state.teleportingCoord == c {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("前往", systemImage: "paperplane")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(state.isTeleporting || state.isLoopScanning || state.isPruning)
                        .help("透過 ADB 把這個座標傳到 BlueStacks、移動定位（約 12 秒）")
                    }
                }

                // 尺寸徽章 + 顆數（themed 貼紙風）
                HStack(spacing: 6) {
                    ForEach(rec.sizes) { s in
                        ThemedBadge(text: s.label, giant: s == .giant)
                    }
                    Text(rec.count > 1 ? "\(rec.count) 顆" : "1 顆")
                        .font(.system(size: 11)).foregroundStyle(CC.inkSoft)
                }

                // 空位狀態（themed chip）
                StatusChip(text: rec.slotLabel, good: !rec.attacked)

                // 來源 · 模式 · 時間
                HStack(spacing: 6) {
                    Text(rec.mode).font(.system(size: 11))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15)).clipShape(Capsule())
                    Text(rec.source).font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Text("· \(Self.dateFmt.string(from: rec.foundAt))")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { toggle() }
    }
}

private struct HistoryThumb: View {
    let path: String
    var body: some View {
        if let img = NSImage(contentsOfFile: path) {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color.gray.opacity(0.15)
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
    }
}
