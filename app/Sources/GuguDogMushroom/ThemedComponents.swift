import SwiftUI

// MARK: - 吃 theme token 的共用元件
//
// 4 個風格共用同一組元件、只是 token 不同。全部從 `@Environment(\.theme)` 取 tokens。
// 刻意不用 GroupBox / Material，純用 Shape + Color + Text，確保 ImageRenderer 離線渲染也一致。

// 標籤文字（依 token 決定大寫/字距）
private func styledLabel(_ s: String, _ t: ThemeTokens) -> String {
    t.uppercaseLabels ? s.uppercased() : s
}

// MARK: 卡片

struct ThemedCard<Content: View>: View {
    @Environment(\.theme) private var t
    let title: String
    var code: String? = nil          // lab 右上角假代碼（可選）
    var icon: String? = nil          // sketch 標題小圖示（可選）
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: t.radius).fill(t.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: t.radius)
                .stroke(t.border.opacity(t.borderOpacity),
                        style: StrokeStyle(lineWidth: t.borderWidth,
                                           dash: t.theme == .sketch ? [5, 3] : []))
        )
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if t.theme == .sketch, let icon {
                    Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundStyle(t.accent)
                }
                Text(t.theme == .lab ? "[ \(title.uppercased()) ]" : styledLabel(title, t))
                    .font(t.heading(14, .bold))
                    .tracking(t.labelTracking)
                    .foregroundStyle(t.ink)
                Spacer()
                if t.theme == .lab, let code {
                    Text(code).font(t.mono(10)).foregroundStyle(t.inkSoft)
                }
            }
            // fieldGuide / editorial：標題下一條細線
            if t.theme == .fieldGuide || t.theme == .editorial {
                Rectangle().fill(t.border.opacity(t.borderOpacity))
                    .frame(height: t.theme == .editorial ? 1 : 0.8)
            }
        }
    }
}

// MARK: 尺寸徽章

struct ThemedBadge: View {
    @Environment(\.theme) private var t
    let text: String
    let giant: Bool

    var body: some View {
        let fg: Color = giant ? t.warning : t.success
        Group {
            switch t.badgeShape {
            case .capsule:
                Text(text).font(t.bodyFont(11, .bold))
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Capsule().fill((giant ? t.accentSoft : t.success.opacity(0.18))))
                    .foregroundStyle(giant ? t.accent : t.success)
            case .tag:
                Text(text.uppercased()).font(t.mono(10, .semibold)).tracking(0.8)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(fg, lineWidth: 1))
                    .foregroundStyle(fg)
            case .sticker:
                Text(text).font(t.heading(11, .bold))
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6).fill(giant ? t.accent : t.success))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(giant ? -2 : 1.5))
            case .hairline:
                Text(text.uppercased()).font(t.bodyFont(10, .semibold)).tracking(1.2)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(t.ink.opacity(t.borderOpacity), lineWidth: 1))
                    .foregroundStyle(t.ink)
            }
        }
    }
}

// MARK: 空位狀態 chip

struct StatusChip: View {
    @Environment(\.theme) private var t
    let text: String
    let good: Bool          // true=沒人打/有空位(success)、false=有人打(warning)

    var body: some View {
        let c = good ? t.success : t.warning
        let sym = good ? (t.theme == .sketch ? "checkmark" : "checkmark.circle.fill")
                       : "person.fill"
        HStack(spacing: 5) {
            Image(systemName: sym).font(.system(size: 10, weight: .bold))
            Text(t.theme == .lab ? text.uppercased() : text)
                .font(t.theme == .lab ? t.mono(10, .semibold) : t.bodyFont(11, .medium))
                .tracking(t.theme == .lab ? 0.5 : 0)
        }
        .foregroundStyle(c)
        .padding(.horizontal, t.badgeShape == .capsule ? 8 : 6)
        .padding(.vertical, 2)
        .background(
            Group {
                if t.theme == .lab {
                    RoundedRectangle(cornerRadius: 2).stroke(c, lineWidth: 1)
                } else if t.theme == .sketch {
                    Capsule().fill(c.opacity(0.14))
                } else {
                    Color.clear
                }
            }
        )
    }
}

// MARK: 按鈕

struct PrimaryButton: View {
    @Environment(\.theme) private var t
    let title: String
    var systemImage: String? = nil
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 11, weight: .bold)) }
                Text(t.theme == .lab ? "▸ \(title.uppercased())" : styledLabel(title, t))
                    .tracking(t.labelTracking)
            }
            .font(t.bodyFont(12, .semibold))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundStyle(primaryFG)
            .background(primaryBG)
            .overlay(primaryBorder)
        }
        .buttonStyle(.plain)
    }

    private var primaryFG: Color {
        switch t.theme {
        case .lab, .editorial: return .white
        default: return .white
        }
    }
    @ViewBuilder private var primaryBG: some View {
        switch t.theme {
        case .fieldGuide: RoundedRectangle(cornerRadius: 6).fill(t.accent)
        case .lab:        RoundedRectangle(cornerRadius: 3).fill(t.accent)
        case .sketch:     RoundedRectangle(cornerRadius: 12).fill(t.accent)
        case .editorial:  RoundedRectangle(cornerRadius: 2).fill(t.accent)
        }
    }
    @ViewBuilder private var primaryBorder: some View {
        if t.theme == .sketch {
            RoundedRectangle(cornerRadius: 12).stroke(t.ink, lineWidth: 1.5)
        }
    }
}

struct SecondaryButton: View {
    @Environment(\.theme) private var t
    let title: String
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            Text(t.theme == .editorial ? "\(styledLabel(title, t)) →" : styledLabel(title, t))
                .tracking(t.labelTracking)
                .font(t.bodyFont(12, t.theme == .editorial ? .semibold : .regular))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .foregroundStyle(t.theme == .editorial ? t.ink : t.accent)
                .overlay(alignment: .bottom) {
                    if t.theme == .editorial {
                        Rectangle().fill(t.ink).frame(height: 1)
                    }
                }
                .background(
                    Group {
                        switch t.theme {
                        case .fieldGuide: RoundedRectangle(cornerRadius: 6).stroke(t.border, lineWidth: 1)
                        case .lab:        RoundedRectangle(cornerRadius: 3).stroke(t.border, lineWidth: 1)
                        case .sketch:     RoundedRectangle(cornerRadius: 10).stroke(t.ink, lineWidth: 1.5)
                        case .editorial:  Color.clear
                        }
                    }
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: 頂端 tab（兩段）

struct ThemedTabBar: View {
    @Environment(\.theme) private var t
    let options: [String]
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: t.theme == .editorial ? 18 : 4) {
            ForEach(options.indices, id: \.self) { i in
                let on = selection == i
                Text(styledLabel(options[i], t))
                    .font(t.bodyFont(12, on ? .bold : .regular))
                    .tracking(t.labelTracking)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .foregroundStyle(tabFG(on))
                    .background(tabBG(on))
                    .overlay(alignment: .bottom) {
                        if t.theme == .editorial && on {
                            Rectangle().fill(t.ink).frame(height: 2)
                        }
                    }
                    .onTapGesture { selection = i }
            }
        }
        .padding(t.theme == .editorial ? 0 : 3)
        .background(tabTrack)
    }

    private func tabFG(_ on: Bool) -> Color {
        if !on { return t.inkSoft }
        switch t.theme {
        case .fieldGuide, .sketch: return .white
        case .lab: return t.panel
        case .editorial: return t.ink
        }
    }
    @ViewBuilder private func tabBG(_ on: Bool) -> some View {
        if on {
            switch t.theme {
            case .fieldGuide: Capsule().fill(t.accent)
            case .lab:        RoundedRectangle(cornerRadius: 2).fill(t.ink)
            case .sketch:     Capsule().fill(t.accent)
            case .editorial:  Color.clear
            }
        } else { Color.clear }
    }
    @ViewBuilder private var tabTrack: some View {
        switch t.theme {
        case .fieldGuide: Capsule().fill(t.panelAlt)
        case .lab:        RoundedRectangle(cornerRadius: 3).stroke(t.border, lineWidth: 1)
        case .sketch:     Capsule().fill(t.panelAlt)
        case .editorial:  Color.clear
        }
    }
}

// MARK: 縮圖外框

struct ThemedThumbFrame<Content: View>: View {
    @Environment(\.theme) private var t
    @ViewBuilder var content: () -> Content
    var body: some View {
        let r: CGFloat = t.theme == .lab || t.theme == .editorial ? 2 : (t.theme == .sketch ? 12 : 6)
        content()
            .clipShape(RoundedRectangle(cornerRadius: r))
            .overlay(RoundedRectangle(cornerRadius: r)
                .stroke(t.border.opacity(t.borderOpacity), lineWidth: t.borderWidth))
    }
}

// MARK: 勾選列（尺寸）

struct ThemedCheckRow: View {
    @Environment(\.theme) private var t
    let title: String
    let on: Bool
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: t.theme == .sketch ? 5 : 3)
                    .stroke(t.ink.opacity(0.7), lineWidth: 1.4)
                    .frame(width: 16, height: 16)
                if on {
                    if t.theme == .sketch {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(t.accent)
                    } else {
                        RoundedRectangle(cornerRadius: t.theme == .sketch ? 4 : 2)
                            .fill(t.accent).frame(width: 10, height: 10)
                    }
                }
            }
            Text(styledLabel(title, t)).font(t.bodyFont(12)).foregroundStyle(t.ink)
            Spacer()
        }
    }
}

// MARK: Log console

struct ThemedConsole: View {
    @Environment(\.theme) private var t
    let lines: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(lines.indices, id: \.self) { i in
                Text(lines[i])
                    .font(t.mono(10))
                    .foregroundStyle(t.theme == .lab ? t.success : t.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(t.theme == .lab ? Color.hex("14160F") : t.panelAlt.opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: t.theme == .sketch ? 10 : t.radius))
    }
}
