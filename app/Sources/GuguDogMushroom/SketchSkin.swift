import SwiftUI

// MARK: - C 塗鴉本「皮」：全域樣式（低 churn）
//
// 只在各畫面根部掛 `.sketchSkin()`，就把紙感背景、靛藍基底文字、珊瑚 tint、
// 手繪框卡片（SketchGroupBoxStyle）一次套到整棵 view tree（含子視圖 MapSelectView、
// 以 sheet 呈現的 HistoryView/匯入表需各自再掛一次，因為 sheet 的背景不繼承）。
// 色票取自 Theme.swift 的 tokens(for: .sketch)，與規格 app/design/TYPE_COLOR_SPEC.md 一致。

private let kSketch = ThemeTokens.tokens(for: .sketch)
private let kDestructive = Color.hex("C7402A")   // 破壞性動作（深紅，不用系統 red）

/// C 塗鴉本色票（供各畫面 call site 取用；集中一處，避免 hex 散落）。見 app/design/TYPE_COLOR_SPEC.md。
enum CC {
    static let t = ThemeTokens.tokens(for: .sketch)
    static let ink = t.ink, inkSoft = t.inkSoft, border = t.border
    static let accent = t.accent, accentSoft = t.accentSoft
    static let success = t.success, warning = t.warning
    static let panel = t.panel, panelAlt = t.panelAlt, canvas = t.canvas
    static let readingBg = Color.hex("F7F2E6")   // §2.7 結果/歷史閱讀區底（暖象牙白、不鋪點陣）
    static let onAccent = Color.white
    static let destructive = Color.hex("C7402A")
}

// MARK: 手繪圓角框（原生版的「rough」邊）

/// 沿圓角矩形輪廓取樣後，對每點加「種子雜訊」的小偏移 → 線條有抖動＋粗細不一的手感；
/// 種子固定，所以不會每幀重抖。amplitude≈抖動幅度(px)，對應 mockup 的 roughness 0.85。
struct RoughRoundedRect: Shape {
    var cornerRadius: CGFloat = 14
    var amplitude: CGFloat = 1.0
    var step: CGFloat = 9          // 取樣段長：越小越細緻
    var seed: CGFloat = 7

    private func frac(_ x: Double) -> CGFloat { CGFloat(x - x.rounded(.down)) }
    private func jitter(_ i: Int, _ k: Int) -> CGFloat {
        let v = sin(Double(i) * 12.9898 + Double(k) * 78.233 + Double(seed) * 0.137) * 43758.5453
        return (frac(v) - 0.5) * 2 * amplitude
    }

    private func outline(_ rect: CGRect, _ r: CGFloat) -> [CGPoint] {
        var pts: [CGPoint] = []
        func line(_ a: CGPoint, _ b: CGPoint) {
            let d = hypot(b.x - a.x, b.y - a.y)
            let n = max(1, Int((d / step).rounded()))
            for i in 0..<n {                      // 不含終點，避免與下一段起點重複
                let f = CGFloat(i) / CGFloat(n)
                pts.append(CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f))
            }
        }
        func arc(_ c: CGPoint, _ a0: CGFloat, _ a1: CGFloat) {
            let n = max(2, Int((abs(a1 - a0) * r / step).rounded()))
            for i in 0..<n {
                let a = a0 + (a1 - a0) * CGFloat(i) / CGFloat(n)
                pts.append(CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)))
            }
        }
        let x = rect.minX, y = rect.minY, w = rect.width, h = rect.height
        let hp = CGFloat.pi / 2
        line(CGPoint(x: x + r, y: y),         CGPoint(x: x + w - r, y: y))           // top
        arc(CGPoint(x: x + w - r, y: y + r), -hp, 0)                                 // TR
        line(CGPoint(x: x + w, y: y + r),     CGPoint(x: x + w, y: y + h - r))       // right
        arc(CGPoint(x: x + w - r, y: y + h - r), 0, hp)                              // BR
        line(CGPoint(x: x + w - r, y: y + h), CGPoint(x: x + r, y: y + h))           // bottom
        arc(CGPoint(x: x + r, y: y + h - r), hp, .pi)                                // BL
        line(CGPoint(x: x, y: y + h - r),     CGPoint(x: x, y: y + r))               // left
        arc(CGPoint(x: x + r, y: y + r), .pi, .pi + hp)                              // TL
        return pts
    }

    func path(in rect: CGRect) -> Path {
        let r = min(cornerRadius, min(rect.width, rect.height) / 2)
        let base = outline(rect.insetBy(dx: amplitude + 0.5, dy: amplitude + 0.5), r)
        guard !base.isEmpty else { return Path() }
        var p = Path()
        for (i, pt) in base.enumerated() {
            let q = CGPoint(x: pt.x + jitter(i, 0), y: pt.y + jitter(i, 1))
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }
}

// MARK: 卡片樣式（取代原生 GroupBox 外觀）

struct SketchGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            configuration.label
                .foregroundStyle(kSketch.ink)      // 標題上色（size/weight 由呼叫端的 15 semibold 決定）
            configuration.content
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(kSketch.panel))
        .overlay(
            RoughRoundedRect(cornerRadius: 14, amplitude: 1.0, seed: 7)
                .stroke(kSketch.border, lineWidth: 1.5)
        )
    }
}

// MARK: 主要動作按鈕（珊瑚蓋章）— 需要「主按鈕」感時逐一套用；一般按鈕靠全域 tint 即可

struct SketchPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 15).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 11).fill(kSketch.accent))
            .overlay(
                RoughRoundedRect(cornerRadius: 11, amplitude: 0.8, seed: 3)
                    .stroke(kSketch.ink, lineWidth: 1.5)
            )
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: 筆記本點陣底紋（只鋪「視窗底 canvas」，卡片 panel 不鋪）
//
// 規格 app/design/TYPE_COLOR_SPEC.md §2.6：canvas #F1EBDA + 點 ink@7%、點徑~1.1px、間距 17px。

struct NotebookBackground: View {
    var body: some View {
        kSketch.canvas.overlay(
            Canvas { ctx, size in
                let spacing: CGFloat = 17, r: CGFloat = 1.1
                let dot = GraphicsContext.Shading.color(Color.hex("2B2A8C").opacity(0.07))
                var y = spacing / 2
                while y < size.height {
                    var x = spacing / 2
                    while x < size.width {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: dot)
                        x += spacing
                    }
                    y += spacing
                }
            }
            .allowsHitTesting(false)
        )
    }
}

// MARK: 頂端模式切換（C 風格自訂 segmented）
//
// 規格 §4：不用原生 Picker(.segmented)——它的選中態吃系統 accent highlight，視窗失焦/開 sheet 會變淡。
// 改自訂：選中段「實心珊瑚＋白字」寫死 token、失焦/開 sheet 仍清楚；未選段 ink 靛藍字(全不透明)；15 semibold。

struct SketchSegmented<T: Hashable>: View {
    let options: [(value: T, label: String)]
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let opt = options[i]
                let on = selection == opt.value
                Text(opt.label)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(on ? CC.onAccent : CC.ink)
                    .padding(.horizontal, 18).padding(.vertical, 6)
                    .background { if on { Capsule().fill(CC.accent) } }
                    .contentShape(Capsule())
                    .onTapGesture { selection = opt.value }
            }
        }
        .padding(4)
        .background(Capsule().fill(CC.panelAlt))
        .overlay(RoughRoundedRect(cornerRadius: 100, amplitude: 0.9, seed: 5).stroke(CC.border, lineWidth: 1.5))
    }
}

// MARK: 勾選框（§5.3：未選＝透明＋ink 1.5px 框；已選＝accent 填＋白勾）

struct SketchCheckToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(configuration.isOn ? CC.accent : Color.clear)
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(configuration.isOn ? CC.accent : CC.ink, lineWidth: 1.5)
                    if configuration.isOn {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(CC.onAccent)
                    }
                }
                .frame(width: 16, height: 16)
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: 單選圓鈕（§5.3：未選 ink 外圈；已選 accent 外圈＋accent 內點）

struct SketchRadioRow: View {
    let label: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle().stroke(selected ? CC.accent : CC.ink, lineWidth: 1.5)
                    if selected { Circle().fill(CC.accent).frame(width: 7, height: 7) }
                }
                .frame(width: 15, height: 15)
                Text(label)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: 三態勾選框（§6 多選：小地區 on/off、大地區 on/partial/off）

struct SketchCheckBox: View {
    enum Mark { case off, on, partial }
    let mark: Mark
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(mark == .off ? Color.clear : CC.accent)
            RoundedRectangle(cornerRadius: 4).stroke(mark == .off ? CC.ink : CC.accent, lineWidth: 1.5)
            switch mark {
            case .on:      Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(CC.onAccent)
            case .partial: Image(systemName: "minus").font(.system(size: 11, weight: .heavy)).foregroundStyle(CC.onAccent)
            case .off:     EmptyView()
            }
        }
        .frame(width: 16, height: 16)
    }
}

// MARK: 進度條（§5.6：軌道 ink@15%、填 accent）

struct SketchProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        let p = max(0, min(1, configuration.fractionCompleted ?? 0))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(CC.ink.opacity(0.15))
                Capsule().fill(CC.accent).frame(width: geo.size.width * p)
            }
        }
        .frame(height: 7)
    }
}

// MARK: 自訂 +/− 數值器（§5.5：原生 Stepper 皮下偏淡，換清楚的珊瑚/靛藍版）

struct SketchStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var suffix: String = ""
    var body: some View {
        HStack(spacing: 0) {
            btn("minus") { if value > range.lowerBound { value -= 1 } }
            Text("\(value)\(suffix)")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(CC.ink)
                .frame(minWidth: 36)
            btn("plus") { if value < range.upperBound { value += 1 } }
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(CC.panelAlt))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CC.ink, lineWidth: 1.5))
        .fixedSize()
    }
    private func btn(_ sym: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: sym).font(.system(size: 11, weight: .bold))
                .foregroundStyle(CC.accent).frame(width: 28, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: 一次套上整張皮的 modifier

private struct SketchSkin: ViewModifier {
    var dots: Bool = true                         // 視窗底鋪點陣；sheet 傳 false 用純 canvas
    var bg: Color? = nil                          // 指定底色（如 readingBg）；設了就用它、不鋪點陣
    func body(content: Content) -> some View {
        content
            .groupBoxStyle(SketchGroupBoxStyle())
            .toggleStyle(SketchCheckToggleStyle())   // §5.3 勾選框：未選 ink 框、已選珊瑚填白勾
            .tint(kSketch.accent)                 // borderedProminent 主按鈕、連結等自動變珊瑚
            .foregroundStyle(kSketch.ink)         // 基底文字＝靛藍墨（.secondary / 明指色的元素仍保有自己的色）
            .environment(\.theme, kSketch)        // 給未來 themed 元件取用
            .background {                         // 紙感底（視窗底鋪點陣；指定 bg 或 sheet 則用純色）
                if let bg { bg }
                else if dots { NotebookBackground() }
                else { kSketch.canvas }
            }
    }
}

extension View {
    /// 套 C 塗鴉本皮（紙底＋靛藍字＋珊瑚 tint＋手繪框卡片）。根部與各 sheet 內容各掛一次。
    /// dots：視窗底鋪點陣（sheet 傳 false）；bg：指定底色（如 readingBg，會蓋過點陣）。
    func sketchSkin(dots: Bool = true, bg: Color? = nil) -> some View { modifier(SketchSkin(dots: dots, bg: bg)) }
}
