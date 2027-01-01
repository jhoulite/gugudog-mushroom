import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            StartupCheckBar()

            // 頂端：模式切換（C 風格自訂 segmented，§4：選中實心珊瑚、未選 ink 字、15 semibold）
            HStack {
                Spacer()
                SketchSegmented(options: AppMode.allCases.map { ($0, $0.label) },
                                selection: $state.mode)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            // 左：右 預設 7:3，可拖；左欄範圍 70%～30%（最極限 3:7）
            GeometryReader { geo in
                HSplitView {
                    ControlPanel()
                        .frame(minWidth: geo.size.width * 0.3,
                               idealWidth: geo.size.width * 0.7,
                               maxWidth: geo.size.width * 0.7)
                    ResultsPanel()
                        .frame(minWidth: geo.size.width * 0.3,
                               maxWidth: .infinity)
                }
            }
        }
        .sketchSkin()
    }
}

// MARK: - 左側：控制面板

private struct ControlPanel: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {

                // 範圍來源（依頂端模式切換）
                switch state.mode {
                case .boxSelect:   MapSelectView()
                case .rangeSearch: RegionSearchBox()
                }

                // 尺寸 / 空位篩選（兩模式共用）
                SizeFilterBox()
                SlotFilterBox()

                // 大範圍搜尋才有：巡座標掃描 + 匯入自訂座標表
                if state.mode == .rangeSearch {
                    LoopScanBox()
                    PruneBox()
                    CoordTablesBox()
                }

                // 共用工具：分析現有截圖 + 活動菇樣本
                ScreenshotFolderBox()
                StaticScanBox()
                EventSampleBox()
                if AppState.showEngineSettings { EngineSettingsBox() }

                Spacer(minLength: 0)
            }
            .padding(14)
        }
    }
}

// MARK: - 框選找菇
// 地圖框選 UI 在 MapSelectView.swift（NSViewRepresentable 包 MKMapView + 拖曳框選 →
// BoxGrid 產生「中心往外・順時針・0.006」座標表 → AppState.applyBoxSelection → startCoordScan）。

// MARK: - 尺寸 / 空位篩選

private struct SizeFilterBox: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        GroupBox(label: Text("尺寸（可複選）").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(ScanSize.allCases) { size in
                    Toggle(size.label, isOn: Binding(
                        get: { state.selectedSizes.contains(size) },
                        set: { on in
                            if on { state.selectedSizes.insert(size) }
                            else { state.selectedSizes.remove(size) }
                        }))
                }
            }
            .padding(6)
        }
    }
}

private struct SlotFilterBox: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        GroupBox(label: Text("空位").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(SlotFilter.allCases) { f in
                    SketchRadioRow(label: f.label, selected: state.slotFilter == f) { state.slotFilter = f }
                }
                if let note = state.slotFilter.pendingNote {
                    Text(note).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(6)
        }
    }
}

// MARK: - 分析現有截圖（截圖資料夾 + 掃描 + 自動監控）

private struct ScreenshotFolderBox: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        GroupBox(label: Text("截圖資料夾").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 8) {
                Text(state.folder?.path ?? "尚未選擇")
                    .font(.callout)
                    .foregroundStyle(state.folder == nil ? .secondary : .primary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // 自動偵測：這台電腦的截圖位置
                HStack(spacing: 4) {
                    Image(systemName: "sparkles").foregroundStyle(.secondary)
                    Text("系統截圖位置：\(state.systemScreenshotFolder.path)")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }

                HStack {
                    Button {
                        state.useSystemScreenshotFolder()
                    } label: {
                        Label("用系統截圖位置", systemImage: "wand.and.stars")
                    }
                    .help("自動抓這台電腦的截圖儲存資料夾")

                    Button("選擇資料夾…") { pickFolder() }
                }

                HStack {
                    if let pics = state.picturesScreenshotFolder {
                        Button("用 Pictures/Screenshots") { state.folder = pics }
                            .controlSize(.small)
                    }
                    if state.folder != nil {
                        Button("在 Finder 開啟") {
                            if let f = state.folder { NSWorkspace.shared.open(f) }
                        }
                        .controlSize(.small)
                    }
                    Button("重新偵測") { state.redetectSystemFolder() }
                        .controlSize(.small)
                }
            }
            .padding(6)
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "選擇"
        if panel.runModal() == .OK, let url = panel.url {
            state.folder = url
        }
    }
}

private struct StaticScanBox: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        GroupBox(label: Text("掃描現有截圖").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button {
                        Task { await state.scan() }
                    } label: {
                        Label("開始掃描", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(state.folder == nil || state.isScanning || state.selectedSizes.isEmpty)

                    if state.isScanning { ProgressView().controlSize(.small) }
                }
                Toggle("自動掃描（開著就免手動：立即掃一次，之後有新截圖自動掃）", isOn: $state.autoMonitor)
                    .disabled(state.folder == nil)
                if state.selectedSizes.isEmpty {
                    Text("請至少選一個尺寸").font(.system(size: 11)).foregroundStyle(.red)
                }
            }
            .padding(6)
        }
    }
}

private struct RegionSearchBox: View {
    @EnvironmentObject var state: AppState
    @State private var query = ""
    @State private var collapsed: Set<String> = []   // 收合的大地區（key = country/bigRegion）
    @State private var expanded: Set<String> = []    // 展開的城鎮型大地區（澳洲/德國城市預設收合）
    @State private var now = Date()                   // 每分鐘更新，用來顯示各國當地時間
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    /// 回傳該國家的當地日期時間字串（有設時區才回）。
    private func countryTime(_ country: String) -> String? {
        state.timeZone(forCountry: country).map(localTime)
    }

    /// 大地區自己的當地時間（同國多時區，如澳洲各州）。
    private func zoneTime(_ id: String?) -> String? {
        id.flatMap(TimeZone.init(identifier:)).map(localTime)
    }

    private func localTime(_ tz: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_TW"); f.timeZone = tz; f.dateFormat = "M/d(E) HH:mm"
        return f.string(from: now)
    }

    private var filtered: [Region] { RegionCatalog.search(query, in: state.regions) }

    // 三層分組：國家 → 大地區 → [小地區]（保持出現順序）
    private var grouped: [(country: String, bigs: [(name: String, cities: [Region])])] {
        var cOrder: [String] = []; var byC: [String: [Region]] = [:]
        for r in filtered {
            if byC[r.country] == nil { cOrder.append(r.country) }
            byC[r.country, default: []].append(r)
        }
        return cOrder.map { c in
            var bOrder: [String] = []; var byB: [String: [Region]] = [:]
            for r in byC[c]! {
                if byB[r.bigRegion] == nil { bOrder.append(r.bigRegion) }
                byB[r.bigRegion, default: []].append(r)
            }
            return (c, bOrder.map { b in (b, byB[b]!.sorted { $0.name < $1.name }) })
        }
    }

    var body: some View {
        GroupBox(label: Text("選範圍 · 國家 → 大地區 → 小地區").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜尋…（砂川、sunagawa、北海道、大阪）", text: $query)
                        .textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                    Button { state.reloadRegions() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("重新掃描城市總表（剪枝完成後刷新點數/已精簡標記）")
                }
                .padding(7)
                .background(CC.panelAlt)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CC.ink, lineWidth: 1.5))   // §5.1 搜尋框 ink 框

                if state.regions.isEmpty {
                    Text("尚未載入城市總表（確認 engine 路徑旁的 reference/grids）")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                } else if filtered.isEmpty {
                    Text("找不到符合的地區").font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            if query.isEmpty {
                                ForEach(grouped, id: \.country) { grp in
                                    HStack(spacing: 6) {
                                        Text(grp.country).font(.system(size: 11)).bold().foregroundStyle(.secondary)
                                        if let t = countryTime(grp.country) {
                                            Label(t, systemImage: "clock")
                                                .font(.system(size: 11)).foregroundStyle(.blue)
                                                .labelStyle(.titleAndIcon)
                                        }
                                        Spacer()
                                    }
                                    .padding(.top, 4)
                                    ForEach(grp.bigs, id: \.name) { big in
                                        bigRegionSection(country: grp.country, big: big.name, cities: big.cities)
                                    }
                                }
                            } else {
                                ForEach(filtered) { r in cityRow(r, showPath: true) }
                            }
                        }
                    }
                    .frame(maxHeight: 300)
                }

                if !state.selectedRegionIDs.isEmpty, let r = state.selectedRegion {
                    Divider()
                    let sum = state.selectionSummary
                    HStack(spacing: 6) {
                        Text("已選 \(sum.regions) 區 · \(sum.points) 點").font(.callout).bold()
                        Spacer()
                        Button("清除") { state.clearSelection() }.controlSize(.small)
                    }
                    HStack {
                        Button("複製座標") { state.copyRegionCoords(r) }.controlSize(.small)
                        Button("匯出 .txt…") { exportRegion(r) }.controlSize(.small)
                    }
                }
            }
            .padding(6)
        }
        .onReceive(clock) { now = $0 }
    }

    @ViewBuilder
    private func bigRegionSection(country: String, big: String, cities: [Region]) -> some View {
        let key = "\(country)/\(big)"
        // 城鎮型大地區（澳洲/德國城市，小地區動輒上百個）預設收合，避免清單一次展開上千列
        let townBased = RegionCatalog.townCountryMap.contains { $0.country == country }
        let isCollapsed = townBased ? !expanded.contains(key) : collapsed.contains(key)
        let prunedN = cities.filter(\.pruned).count
        let total = cities.reduce(0) { $0 + $1.count }
        let bigState = state.bigSelectionState(cities: cities)
        let bigMark: SketchCheckBox.Mark = bigState == .all ? .on : (bigState == .partial ? .partial : .off)
        HStack(spacing: 4) {
            Button {
                if townBased {
                    if isCollapsed { expanded.insert(key) } else { expanded.remove(key) }
                } else {
                    if isCollapsed { collapsed.remove(key) } else { collapsed.insert(key) }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(big).font(.callout).bold()
                    Text("\(cities.count) 個 · \(total) 點\(prunedN > 0 ? " · \(prunedN) 已精簡" : "")")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    if state.timeZone(forCountry: country) == nil, let t = zoneTime(cities.first?.timeZoneID) {
                        Label(t, systemImage: "clock").font(.system(size: 11)).foregroundStyle(.blue)
                            .labelStyle(.titleAndIcon)
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { state.toggleBig(cities: cities) } label: {
                HStack(spacing: 4) {
                    SketchCheckBox(mark: bigMark)
                    Text("整區").font(.system(size: 11)).foregroundStyle(CC.inkSoft)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("整區：勾選「\(big)」全部 \(cities.count) 個小地區（\(total) 點）一起掃")
        }
        .padding(.leading, 6)
        if !isCollapsed {
            ForEach(cities) { r in cityRow(r, showPath: false).padding(.leading, 16) }
        }
    }

    @ViewBuilder
    private func cityRow(_ r: Region, showPath: Bool) -> some View {
        let selected = state.isSelected(r)
        HStack(spacing: 6) {
        Button { state.toggleSelection(r) } label: {
            HStack(spacing: 8) {
                SketchCheckBox(mark: selected ? .on : .off)
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.name).font(.callout)
                    HStack(spacing: 4) {
                        Text("\(r.count) 點").font(.system(size: 11)).foregroundStyle(.secondary)
                        if showPath {
                            Text("· \(r.bigRegion)").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                if r.pruned {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 11)).foregroundStyle(CC.success)
                        .help("此表已剪枝精簡")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
            if r.canPrune {
                let queued = state.isQueuedForPrune(r)
                Button { state.togglePrune(r) } label: {
                    Image(systemName: queued ? "scissors.circle.fill" : "scissors")
                }
                .buttonStyle(.plain).font(.system(size: 11))
                .foregroundStyle(queued ? CC.warning : CC.inkSoft)
                .help(queued ? "從剪枝清單移除" : "加入剪枝清單")
            }
        }
    }

    private func exportRegion(_ r: Region) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(r.id).txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            try? state.regionText(r).write(to: url, atomically: true, encoding: .utf8)
            state.log("已匯出 \(r.name) → \(url.lastPathComponent)")
        }
    }
}

private struct LoopScanBox: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        GroupBox(label: Text("巡座標掃描（階段 2）").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 8) {
                if let r = state.selectedRegion {
                    Text("範圍：\(r.name) · \(r.count) 點").font(.callout)
                } else {
                    Text("請先在上面「選範圍」選一個城市/地區").font(.system(size: 11)).foregroundStyle(.secondary)
                }

                HStack {
                    Text("每點等待").font(.callout)
                    SketchStepper(value: $state.loopWait, range: AppState.loopWaitRange, suffix: "s")
                }

                HStack {
                    if !state.isLoopScanning {
                        Button { state.startCoordScan() } label: {
                            Label("開始巡座標掃描", systemImage: "location.magnifyingglass")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(state.selectedRegion == nil || state.selectedSizes.isEmpty || state.isPruning)
                    } else {
                        Button(role: .destructive) { state.stopCoordScan() } label: {
                            Label("停止", systemImage: "stop.fill")
                        }
                        ProgressView().controlSize(.small)
                    }
                }

                if state.isLoopScanning || state.loopTotal > 0 {
                    ProgressView(value: Double(state.loopDone),
                                 total: Double(max(state.loopTotal, 1)))
                        .progressViewStyle(SketchProgressStyle())
                    Text("進度 \(state.loopDone)/\(state.loopTotal)　目前 \(state.loopCurrent.isEmpty ? "—" : state.loopCurrent)　刪 \(state.loopPruned)")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }

                Text(AppState.scanHint)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(6)
        }
    }
}

private struct PruneBox: View {
    @EnvironmentObject var state: AppState

    /// 剪枝估時：每點約「等待秒數 + 4 秒」（設定位 + 截圖判定）
    private func eta(_ points: Int) -> String {
        let h = Double(points * (state.loopWait + AppState.loopOverhead)) / 3600
        return h < 1 ? "\(max(1, Int(h * 60))) 分鐘" : (h < 48 ? String(format: "%.1f 小時", h) : String(format: "%.1f 天", h / 24))
    }

    var body: some View {
        GroupBox(label: Text("座標剪枝（預掃精簡）").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 8) {
                Text("點小地區右邊的 ✂︎ 加入清單，或按「加入已選範圍」（選「整區」時整個城市一起加）。剪枝會逐點巡一遍，刪掉沒菇、熱門爆滿的點，產出精簡表（綠勾）；巡座標掃描會自動改用精簡版。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button { state.addSelectionToPruneQueue() } label: {
                        Label("加入已選範圍", systemImage: "plus.circle")
                    }
                    .disabled(state.selectedRegion == nil)
                    Button("清空清單") { state.clearPruneQueue() }
                        .disabled(state.pruneQueue.isEmpty)
                }
                .controlSize(.small)

                if state.pruneQueue.isEmpty {
                    Text("清單是空的").font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    Text("清單 \(state.pruneQueue.count) 個小地區 · \(state.pruneQueuePoints) 點 · 約 \(eta(state.pruneQueuePoints))")
                        .font(.callout)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(state.pruneQueue.enumerated()), id: \.element.id) { i, r in
                                let running = state.isPruning && i == 0
                                HStack(spacing: 6) {
                                    Image(systemName: running ? "scissors.circle.fill" : "scissors")
                                        .font(.system(size: 11)).foregroundStyle(running ? CC.warning : CC.inkSoft)
                                    Text("\(r.bigRegion) · \(r.name)").font(.system(size: 11)).lineLimit(1)
                                    Spacer()
                                    if r.pruned {
                                        Image(systemName: "checkmark.seal.fill").font(.system(size: 11)).foregroundStyle(CC.success)
                                            .help("已有精簡版，這次會從原始座標重剪")
                                    }
                                    Text("\(r.sourceCount ?? r.count) 點").font(.system(size: 11)).foregroundStyle(.secondary)
                                    Button { state.togglePrune(r) } label: { Image(systemName: "xmark.circle.fill") }
                                        .buttonStyle(.plain).foregroundStyle(.secondary)
                                        .disabled(running)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 140)
                }

                HStack {
                    Text("每點等待").font(.callout)
                    SketchStepper(value: $state.loopWait, range: AppState.loopWaitRange, suffix: "s")
                }

                HStack {
                    if !state.isPruning {
                        Button { state.startPrune() } label: {
                            Label("開始剪枝", systemImage: "scissors")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(state.pruneQueue.isEmpty || state.isLoopScanning)
                    } else {
                        Button(role: .destructive) { state.stopPrune() } label: {
                            Label("停止", systemImage: "stop.fill")
                        }
                        ProgressView().controlSize(.small)
                    }
                }

                if state.isPruning {
                    ProgressView(value: Double(state.pruneDone), total: Double(max(state.pruneTotal, 1)))
                        .progressViewStyle(SketchProgressStyle())
                    Text("目前 \(state.pruneCurrent)　\(state.pruneDone)/\(state.pruneTotal)　已完成 \(state.pruneFinished) 個　刪 \(state.pruneDeleted) 點")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                } else if state.pruneFinished > 0 || state.pruneDeleted > 0 {
                    Text("上一輪：完成 \(state.pruneFinished) 個小地區、刪 \(state.pruneDeleted) 點")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                if state.isLoopScanning {
                    Text("巡座標掃描進行中，結束後才能剪枝").font(.system(size: 11)).foregroundStyle(.orange)
                }
            }
            .padding(6)
        }
    }
}

private struct CoordTablesBox: View {
    @EnvironmentObject var state: AppState
    @State private var showSheet = false
    @State private var pendingURL: URL?
    @State private var inCountry = ""
    @State private var inName = ""
    @State private var inTZ = 8   // GMT 小時偏移

    var body: some View {
        GroupBox(label: Text("我的座標表").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 6) {
                if state.coordTables.isEmpty {
                    Text("尚未匯入。可匯入一行一組「緯度, 經度」的 .txt。")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    ForEach(state.coordTables) { t in
                        HStack {
                            Image(systemName: "list.bullet.rectangle")
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(t.country) · \(t.name)").font(.callout)
                                Text("\(t.count) 點 · GMT\(t.tzOffset >= 0 ? "+" : "")\(t.tzOffset/3600)")
                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) { state.removeCoordTable(t) } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                Button("匯入 .txt…") { pickFile() }
            }
            .padding(6)
        }
        .sheet(isPresented: $showSheet) { importSheet.sketchSkin(dots: false) }
    }

    private var importSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("匯入座標表").font(.system(size: 15, weight: .semibold))
            if let u = pendingURL {
                Text(u.lastPathComponent).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("國家 / 最高分類")
                    TextField("例：日本、台灣、自訂", text: $inCountry).frame(width: 220)
                }
                GridRow {
                    Text("地區名稱")
                    TextField("例：札幌市、某範圍", text: $inName).frame(width: 220)
                }
                GridRow {
                    Text("時區（顯示當地時間）")
                    Picker("", selection: $inTZ) {
                        ForEach(TZOption.all) { o in Text(o.label).tag(o.hours) }
                    }.labelsHidden().frame(width: 220)
                }
            }
            HStack {
                Spacer()
                Button("取消") { showSheet = false }
                Button("匯入") {
                    if let u = pendingURL {
                        state.importCoordTable(from: u, country: inCountry, name: inName, tzOffset: inTZ * 3600)
                    }
                    showSheet = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(inCountry.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.plainText, .text]
        if panel.runModal() == .OK, let url = panel.url {
            pendingURL = url
            inName = url.deletingPathExtension().lastPathComponent   // 預設用檔名
            inCountry = ""
            inTZ = 8
            // ⚠️ NSOpenPanel runModal 同步關閉後，要延到下一個 runloop 再觸發 sheet，否則 SwiftUI 常常不呈現
            DispatchQueue.main.async { showSheet = true }
        }
    }
}

/// 很少用到，平常不顯示。要用時把 `AppState.showEngineSettings` 改成 true 再重新打包。
private struct EngineSettingsBox: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        GroupBox(label: Text("引擎設定").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 6) {
                Text(state.engineStatus.text)
                    .font(.system(size: 11))
                    .foregroundStyle(state.engineStatus.ok ? .green : .orange)
                Text(state.engineDir)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(2).truncationMode(.middle)
                Button("變更 engine 資料夾…") { pickEngine() }
                    .controlSize(.small)
            }
            .padding(6)
        }
    }

    private func pickEngine() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "選擇 engine 資料夾"
        if panel.runModal() == .OK, let url = panel.url {
            state.engineDir = url.path
        }
    }
}

// MARK: - 右側：結果面板

private struct ResultsPanel: View {
    @EnvironmentObject var state: AppState
    @State private var showHistory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("掃描結果").font(.system(size: 15, weight: .semibold))
                if !state.results.isEmpty {
                    Button(role: .destructive) { state.clearResults() } label: {
                        Label("全部清除", systemImage: "trash")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("清空清單，截圖移到垃圾桶（App 關閉時自動刪除）")
                }
                Spacer()
                if state.scannedCount > 0 {
                    Text("掃描 \(state.scannedCount) 張 · 符合 \(state.results.count) 張")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button { showHistory = true } label: {
                    Label("歷史", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("瀏覽歷史掃到的菇，可複選存成座標表")
            }
            .padding(12)

            Divider()

            if state.results.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "mushroom").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text(state.scannedCount == 0 ? "選一個資料夾，按「開始掃描」。" : "沒有符合篩選條件的截圖。")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(state.results) { item in
                    ResultRow(item: item)
                        .listRowBackground(CC.readingBg)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }

            Divider()
            LogView()
                .frame(height: 120)
        }
        .background(CC.readingBg)        // §2.7 閱讀區暖象牙白（不鋪點陣），蓋過視窗底點陣
        .sheet(isPresented: $showHistory) {
            HistoryView(history: state.history)
                .environmentObject(state)
                .sketchSkin(bg: CC.readingBg)
        }
    }
}

private struct ResultRow: View {
    @EnvironmentObject var state: AppState
    let item: ResultItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Thumbnail(url: item.url)
                .frame(width: 64, height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoughRoundedRect(cornerRadius: 8, amplitude: 0.8, seed: 11).stroke(CC.border, lineWidth: 1.5))
                .onTapGesture { NSWorkspace.shared.open(item.url) }
                .help("點縮圖開檔")

            VStack(alignment: .leading, spacing: 6) {
                // 座標 + 複製按鈕
                HStack(spacing: 6) {
                    Label(item.coord ?? "未知座標（檔名無座標）", systemImage: "location")
                        .font(.callout)
                        .foregroundStyle(item.coord == nil ? .secondary : .primary)
                    if let c = item.coord {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(c, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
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
                        .help("透過 ADB 把這個座標傳到虛擬手機、移動定位（約 12 秒）")
                    }
                }

                // 尺寸徽章
                HStack(spacing: 6) {
                    ForEach(item.sizesPresent) { s in
                        ThemedBadge(text: s.label, giant: s == .giant)
                    }
                    Text(item.mushrooms.count > 1 ? "\(item.mushrooms.count) 顆" : "1 顆")
                        .font(.system(size: 11)).foregroundStyle(CC.inkSoft)
                }

                // 空位狀態（themed chip：沒人打=綠、有人打=橘，軟底粗字）
                StatusChip(text: item.slotSummary, good: item.allFree)

                Text(item.fileName).font(.system(size: 11)).foregroundStyle(CC.inkSoft)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }
}

private struct Thumbnail: View {
    let url: URL
    var body: some View {
        if let img = NSImage(contentsOf: url) {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color.gray.opacity(0.15)
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
    }
}

private struct LogView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(state.logLines.enumerated()), id: \.offset) { idx, line in
                        Text(line).font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(CC.inkSoft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(idx)
                    }
                }
                .padding(8)
            }
            .onChange(of: state.logLines.count) { _ in
                if let last = state.logLines.indices.last {
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
        }
        .background(CC.panelAlt)
    }
}
