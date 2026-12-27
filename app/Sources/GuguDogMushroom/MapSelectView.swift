import SwiftUI
import AppKit
import MapKit
import UniformTypeIdentifiers

// MARK: - 框選找菇：地圖框選 → 產生座標表 → 搜尋
//
// 取代原本的「開發中」佔位卡。流程：
//   1. 在 MapKit 地圖上拖曳一個矩形（先平移/縮放到目標區域，再按「框選範圍」拖曳）。
//   2. 產生座標表：以框選中心為原點、間距 0.006、排序「從中心往外、順時針」。
//   3. 搜尋：把座標表設為 selectedRegion，呼叫既有 startCoordScan() 巡座標掃描，
//      符合的菇即時出現在右側結果清單（掃描/篩選/刪點全部沿用既有引擎）。
//
// 風格：先用現有原生 GroupBox（與目前 ContentView 一致）；之後統一套 C 塗鴉本皮時會一起換。

struct MapSelectView: View {
    @EnvironmentObject var state: AppState

    @State private var boxMode = false                       // 是否在「拖曳框選」模式（攔截地圖滑鼠）
    @State private var box: BoxRegion?                       // 目前框選範圍
    @State private var spiral: [CLLocationCoordinate2D] = [] // 產生後要畫在地圖上的螺旋順序點
    @State private var coords: [String] = []                 // 產生的座標表（字串，掃描順序）
    @State private var generatedID: String?                  // applyBoxSelection 建立的 Region id
    @State private var density: ScanDensity = .fine          // 密度（四檔，決定間距）
    @State private var excludeOcean = false                  // 只留陸地（排除海上）
    @State private var filtering = false                     // 排除海上處理中

    private var step: Double { density.step }
    private var estimated: Int { box.map { BoxGrid.estimatedCount(for: $0, step: step) } ?? 0 }
    private var tooLarge: Bool { box.map { BoxGrid.tooLarge(for: $0, step: step) } ?? false }

    var body: some View {
        GroupBox(label: Text("框選找菇 · 地圖框選").font(.system(size: 15, weight: .semibold))) {
            VStack(alignment: .leading, spacing: 10) {
                mapBlock
                densityRow
                infoBlock
                generateButton
                if !coords.isEmpty {
                    Divider()
                    tableBlock
                    Divider()
                    scanBlock
                }
            }
            .padding(6)
        }
    }

    // MARK: 地圖 + 工具列

    private var mapBlock: some View {
        ZStack(alignment: .topLeading) {
            BoxSelectMap(boxMode: $boxMode, box: box, spiral: spiral) { region in
                // 拖曳完成：記下新框選、清掉舊的產生結果、退出框選模式（恢復地圖平移/縮放）
                box = region
                spiral = []; coords = []; generatedID = nil
                if state.selectedRegion?.id.hasPrefix("box_") == true { state.selectedRegion = nil }
                boxMode = false
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))

            HStack(spacing: 6) {
                Button { boxMode.toggle() } label: {
                    Label(boxMode ? "拖曳框選中…" : "框選範圍",
                          systemImage: boxMode ? "hand.draw" : "rectangle.dashed")
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(boxMode ? .orange : .accentColor)
                .help("按一下後，在地圖上拖曳一個矩形")

                if box != nil {
                    Button { clearSelection() } label: { Label("清除", systemImage: "xmark") }
                        .controlSize(.small)
                }
            }
            .padding(8)
        }
    }

    // MARK: 密度（拖拉選擇四檔：精細 / 一般 / 加速 / 最快）

    private var densityRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("密度").font(.callout)
                Spacer()
                Text("\(density.label)・間距 \(String(format: "%.3f", step))°")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(
                    get: { Double(density.rawValue) },
                    set: { density = ScanDensity(rawValue: Int($0.rounded())) ?? density }
                ),
                in: 0...Double(ScanDensity.allCases.count - 1),
                step: 1
            )
            .onChange(of: density) { _ in resetGenerated() }   // 換密度要重新產生
            HStack(spacing: 0) {
                ForEach(Array(ScanDensity.allCases.enumerated()), id: \.element.id) { i, d in
                    Text(d.label)
                        .font(.system(size: 11))
                        .fontWeight(d == density ? .bold : .regular)
                        .foregroundStyle(d == density ? Color.accentColor : .secondary)
                        .frame(maxWidth: .infinity,
                               alignment: i == 0 ? .leading
                                        : (i == ScanDensity.allCases.count - 1 ? .trailing : .center))
                }
            }
        }
        .disabled(box == nil)            // 未框選時，密度滑桿停用
        .opacity(box == nil ? 0.5 : 1)   // 停用時整區淡出，讓 disable 狀態更明顯
    }

    // MARK: 資訊卡

    @ViewBuilder private var infoBlock: some View {
        if let b = box {
            VStack(alignment: .leading, spacing: 2) {
                Text("中心 \(BoxGrid.coordString(b.center))　估算 \(estimated) 點")
                    .font(.callout)
                if tooLarge {
                    Label("範圍太大（超過上限 \(BoxGrid.maxPoints) 點），請縮小框選或放大間距。",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11)).foregroundStyle(.red)
                } else if estimated > BoxGrid.softWarnCount {
                    Label("\(estimated) 點會掃很久（每點約 \(state.loopWait + AppState.loopOverhead) 秒）。",
                          systemImage: "clock.badge.exclamationmark")
                        .font(.system(size: 11)).foregroundStyle(.orange)
                }
            }
        } else {
            Label("先平移/縮放到目標區域，按「框選範圍」後在地圖上拖曳一個矩形。",
                  systemImage: "info.circle")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 產生座標表

    private var generateButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("只留陸地（排除海上）", isOn: $excludeOcean)
                .onChange(of: excludeOcean) { _ in resetGenerated() }
                .help("用世界陸地圖資排除落在海上的點；首次會載入約 10MB 陸地資料")
            HStack(spacing: 8) {
                Button { generate() } label: {
                    Label("產生座標表（中心往外・順時針）", systemImage: "circle.grid.cross")
                }
                .buttonStyle(.borderedProminent)
                .disabled(box == nil || tooLarge || filtering)
                if filtering {
                    ProgressView().controlSize(.small)
                    Text("排除海上中…").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: 座標表預覽

    private var tableBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("座標表　\(coords.count) 點").font(.callout).bold()
                Text("行序＝掃描順序").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(coords.enumerated()), id: \.offset) { idx, c in
                        HStack(spacing: 8) {
                            Text("\(idx + 1)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                            Text(c).font(.system(size: 11, design: .monospaced))
                            Spacer()
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 150)
            .background(CC.panelAlt)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack {
                Button("複製座標") { copyCoords() }.controlSize(.small)
                Button("匯出 .txt…") { exportCoords() }.controlSize(.small)
            }
        }
    }

    // MARK: 搜尋（巡座標掃描）

    private var scanBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("每點等待").font(.callout)
                SketchStepper(value: $state.loopWait, range: AppState.loopWaitRange, suffix: "s")
            }
            HStack {
                if !state.isLoopScanning {
                    Button { startScan() } label: {
                        Label("開始掃描框選範圍", systemImage: "location.magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(coords.isEmpty || state.selectedSizes.isEmpty || state.isPruning)
                } else {
                    Button(role: .destructive) { state.stopCoordScan() } label: {
                        Label("停止", systemImage: "stop.fill")
                    }
                    ProgressView().controlSize(.small)
                }
            }
            if state.isLoopScanning || state.loopTotal > 0 {
                ProgressView(value: Double(state.loopDone), total: Double(max(state.loopTotal, 1)))
                    .progressViewStyle(SketchProgressStyle())
                Text("進度 \(state.loopDone)/\(state.loopTotal)　目前 \(state.loopCurrent.isEmpty ? "—" : state.loopCurrent)　刪 \(state.loopPruned)")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if state.selectedSizes.isEmpty {
                Text("請至少在上面選一個尺寸").font(.system(size: 11)).foregroundStyle(.red)
            }
            Text(AppState.scanHint)
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 動作

    private func generate() {
        guard let b = box else { return }
        let pts = BoxGrid.spiralPoints(for: b, step: step)
        guard !pts.isEmpty else { state.log("框選範圍太小或太大，無法產生座標"); return }
        let raw = pts.map(BoxGrid.coordString)
        if excludeOcean {
            filtering = true
            let engineDir = state.engineDir
            Task {
                let res = await Task.detached(priority: .userInitiated) {
                    LandFilter.run(coords: raw, engineDir: engineDir)
                }.value
                await MainActor.run { applyGenerated(res) }
            }
        } else {
            applyGenerated(LandFilter.Result(kept: raw, ran: false, note: nil))
        }
    }

    @MainActor
    private func applyGenerated(_ res: LandFilter.Result) {
        filtering = false
        if let note = res.note { state.log("⚠️ 排除海上未套用：\(note)（改用未過濾座標）") }
        let kept = res.kept
        guard !kept.isEmpty else {
            state.log("排除海上後沒有陸地點了（框選範圍可能全在海上）")
            coords = []; spiral = []; generatedID = nil
            return
        }
        if res.ran { state.log("排除海上：保留 \(kept.count) 點") }
        coords = kept
        spiral = kept.compactMap(Self.parseCoord)
        generatedID = state.applyBoxSelection(coords: kept, step: step)?.id
    }

    static func parseCoord(_ s: String) -> CLLocationCoordinate2D? {
        let parts = s.split(separator: ",")
        guard parts.count >= 2,
              let lat = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let lon = Double(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private func startScan() {
        guard let b = box, !coords.isEmpty else { return }
        // 若 selectedRegion 已被別處切走（例如去「大範圍搜尋」選過城市），重新套回框選範圍
        if state.selectedRegion?.id != generatedID {
            generatedID = state.applyBoxSelection(coords: coords, step: step)?.id
        }
        _ = b
        state.startCoordScan()
    }

    private func resetGenerated() {
        spiral = []; coords = []; generatedID = nil
        if state.selectedRegion?.id.hasPrefix("box_") == true { state.selectedRegion = nil }
    }

    private func clearSelection() {
        box = nil
        boxMode = false
        resetGenerated()
    }

    private func copyCoords() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(coords.joined(separator: "\n") + "\n", forType: .string)
        state.log("已複製框選座標表 \(coords.count) 點到剪貼簿")
    }

    private func exportCoords() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "box_coords.txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            try? (coords.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
            state.log("已匯出框選座標表 → \(url.lastPathComponent)")
        }
    }
}

// MARK: - MKMapView 包裝（NSViewRepresentable）：地圖 + 拖曳框選 + 畫選取矩形/螺旋

private struct BoxSelectMap: NSViewRepresentable {
    @Binding var boxMode: Bool
    var box: BoxRegion?
    var spiral: [CLLocationCoordinate2D]
    var onSelect: (BoxRegion) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    func makeNSView(context: Context) -> NSView {
        let container = NSView()

        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.translatesAutoresizingMaskIntoConstraints = false
        map.showsZoomControls = true
        map.showsCompass = true
        // 預設視角：台北（測試資料在台灣；使用者可自行平移/縮放到其他地區）
        map.setRegion(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 25.034, longitude: 121.543),
            span: MKCoordinateSpan(latitudeDelta: 0.25, longitudeDelta: 0.25)), animated: false)

        let drag = BoxDragView(frame: .zero)
        drag.translatesAutoresizingMaskIntoConstraints = false
        drag.wantsLayer = true
        drag.mapView = map
        drag.isActive = boxMode
        drag.onCommit = { a, b in context.coordinator.onSelect(BoxRegion(a, b)) }

        container.addSubview(map)
        container.addSubview(drag)
        NSLayoutConstraint.activate([
            map.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            map.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            map.topAnchor.constraint(equalTo: container.topAnchor),
            map.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            drag.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            drag.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            drag.topAnchor.constraint(equalTo: container.topAnchor),
            drag.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        context.coordinator.map = map
        context.coordinator.drag = drag
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.drag?.isActive = boxMode
        context.coordinator.drag?.onCommit = { a, b in context.coordinator.onSelect(BoxRegion(a, b)) }
        context.coordinator.refreshOverlays(box: box, spiral: spiral)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var onSelect: (BoxRegion) -> Void
        weak var map: MKMapView?
        weak var drag: BoxDragView?
        private var lastBox: BoxRegion?
        private var lastSpiralCount = -1

        init(onSelect: @escaping (BoxRegion) -> Void) { self.onSelect = onSelect }

        func refreshOverlays(box: BoxRegion?, spiral: [CLLocationCoordinate2D]) {
            guard let map else { return }
            if box == lastBox && spiral.count == lastSpiralCount { return }
            lastBox = box; lastSpiralCount = spiral.count

            map.removeOverlays(map.overlays)
            map.removeAnnotations(map.annotations)
            guard let box else { return }

            let corners = box.corners
            let poly = MKPolygon(coordinates: corners, count: corners.count)
            poly.title = "box"
            map.addOverlay(poly)

            // 螺旋路徑：點數不多才畫（避免上千點讓地圖卡頓）
            if spiral.count >= 2 && spiral.count <= 1500 {
                let line = MKPolyline(coordinates: spiral, count: spiral.count)
                line.title = "spiral"
                map.addOverlay(line)
            }
            // 中心（起點）標記
            if let first = spiral.first {
                let a = MKPointAnnotation()
                a.coordinate = first
                a.title = "中心（起點）"
                map.addAnnotation(a)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let poly = overlay as? MKPolygon {
                let r = MKPolygonRenderer(polygon: poly)
                r.fillColor = NSColor.systemOrange.withAlphaComponent(0.18)   // 珊瑚色半透明填
                r.strokeColor = NSColor.systemIndigo.withAlphaComponent(0.9)  // 靛藍邊
                r.lineWidth = 2
                return r
            }
            if let line = overlay as? MKPolyline {
                let r = MKPolylineRenderer(polyline: line)
                r.strokeColor = NSColor.systemIndigo.withAlphaComponent(0.65)
                r.lineWidth = 1.5
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}

// MARK: - 透明覆蓋層：框選模式時攔截滑鼠拖曳、畫選取矩形；非框選模式時穿透給地圖

private final class BoxDragView: NSView {
    weak var mapView: MKMapView?
    var isActive = false
    var onCommit: ((CLLocationCoordinate2D, CLLocationCoordinate2D) -> Void)?

    private var startPoint: NSPoint?
    private var currentRect: NSRect?

    // 只有框選模式才攔截；否則回 nil 讓事件穿透到底下的地圖（可平移/縮放）
    override func hitTest(_ point: NSPoint) -> NSView? { isActive ? self : nil }

    override func mouseDown(with event: NSEvent) {
        guard isActive else { return }
        startPoint = convert(event.locationInWindow, from: nil)
        currentRect = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isActive, let s = startPoint else { return }
        let p = convert(event.locationInWindow, from: nil)
        currentRect = NSRect(x: min(s.x, p.x), y: min(s.y, p.y),
                             width: abs(p.x - s.x), height: abs(p.y - s.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { reset() }
        guard isActive, let s = startPoint, let map = mapView else { return }
        let p = convert(event.locationInWindow, from: nil)
        guard abs(p.x - s.x) >= 4, abs(p.y - s.y) >= 4 else { return }   // 太小的拖曳忽略
        let c1 = map.convert(s, toCoordinateFrom: self)
        let c2 = map.convert(p, toCoordinateFrom: self)
        onCommit?(c1, c2)
    }

    private func reset() { startPoint = nil; currentRect = nil; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        guard let r = currentRect else { return }
        NSColor.systemOrange.withAlphaComponent(0.18).setFill()
        NSBezierPath(rect: r).fill()
        let path = NSBezierPath(rect: r)
        path.lineWidth = 2
        NSColor.systemIndigo.setStroke()
        path.stroke()
    }
}
