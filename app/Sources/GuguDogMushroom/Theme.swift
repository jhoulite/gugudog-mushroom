import SwiftUI

// MARK: - 風格（4 個可切換的完整視覺風格）
//
// 設計規格見專案 `app/DESIGN_DIRECTIONS.md`。只做視覺皮層：所有顏色/字體/度量集中成 token，
// 一棵 view tree 讀 token，切換 `AppState.theme` 即時換皮，不動任何功能/邏輯/binding/引擎。

enum AppTheme: String, CaseIterable, Identifiable, Codable {
    case fieldGuide   // A 田野圖鑑（奶油紙＋燒橘＋襯線；預設）
    case lab          // B 實驗室標本（灰紙＋全等寬＋技術綠）
    case sketch       // C 咕咕狗塗鴉本（筆記本紙＋靛藍手繪＋珊瑚）
    case editorial    // D 編輯部排版（卡其＋細黑髮絲線＋高對比襯線）

    var id: String { rawValue }
    var label: String {
        switch self {
        case .fieldGuide: return "田野圖鑑"
        case .lab:        return "實驗室"
        case .sketch:     return "塗鴉本"
        case .editorial:  return "編輯部"
        }
    }
    var tokens: ThemeTokens { ThemeTokens.tokens(for: self) }
}

/// 徽章/chip 的外型語言（各風格不同）。
enum BadgeShape { case capsule, tag, sticker, hairline }

// MARK: - Token

struct ThemeTokens {
    let theme: AppTheme     // 少數特例（lab 括號、sketch 小圖示/mascot）用得到
    // 顏色
    let canvas: Color       // 視窗底
    let panel: Color        // 卡片底
    let panelAlt: Color     // 次要底（tab 底、log 底…）
    let ink: Color          // 主要文字
    let inkSoft: Color      // 次要文字
    let border: Color       // 框線
    let accent: Color       // 強調
    let accentSoft: Color   // 強調淡底
    let success: Color      // 沒人打 / 有空位
    let warning: Color      // 有人打 / 滿人

    // 度量
    let radius: CGFloat         // 卡片圓角
    let borderWidth: CGFloat    // 框線粗細
    let badgeShape: BadgeShape

    // 字體設計（用 macOS 內建：serif=New York、monospaced=SF Mono、rounded）
    let headingDesign: Font.Design   // 標題
    let bodyDesign: Font.Design      // 內文
    let dataDesign: Font.Design      // 座標/點數/進度
    let uppercaseLabels: Bool        // 標籤是否大寫
    let labelTracking: CGFloat       // 標籤字距
    let borderOpacity: Double        // 框線不透明度（editorial 細黑線用）
    let rotateStickers: Bool         // sketch 貼紙輕微旋轉

    // 字體 helper（回 Font）
    func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .system(size: size, weight: weight, design: headingDesign) }
    func heading(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: headingDesign) }
    func bodyFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: bodyDesign) }
    func data(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: dataDesign) }
    func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .monospaced) }

    static func tokens(for t: AppTheme) -> ThemeTokens {
        switch t {
        case .fieldGuide:
            return ThemeTokens(
                theme: t,
                canvas: .hex("EFE6D0"), panel: .hex("F6EFDD"), panelAlt: .hex("E7DBBE"),
                ink: .hex("241E14"), inkSoft: .hex("6B5E46"), border: .hex("CBB98C"),
                accent: .hex("DC5A1E"), accentSoft: .hex("F2D9C0"), success: .hex("5E6E39"), warning: .hex("C6841F"),
                radius: 8, borderWidth: 1, badgeShape: .capsule,
                headingDesign: .serif, bodyDesign: .default, dataDesign: .monospaced,
                uppercaseLabels: false, labelTracking: 0.4, borderOpacity: 1.0, rotateStickers: false)
        case .lab:
            return ThemeTokens(
                theme: t,
                canvas: .hex("E7E7E3"), panel: .hex("F0F0EC"), panelAlt: .hex("DBDBD5"),
                ink: .hex("1A1C19"), inkSoft: .hex("5C6159"), border: .hex("9FA69B"),
                accent: .hex("2F6E45"), accentSoft: .hex("D4E4D8"), success: .hex("2F6E45"), warning: .hex("C85A26"),
                radius: 3, borderWidth: 1, badgeShape: .tag,
                headingDesign: .monospaced, bodyDesign: .monospaced, dataDesign: .monospaced,
                uppercaseLabels: true, labelTracking: 1.0, borderOpacity: 1.0, rotateStickers: false)
        case .sketch:
            return ThemeTokens(
                theme: t,
                canvas: .hex("F1EBDA"), panel: .hex("FBF8EF"), panelAlt: .hex("EDE5D0"),
                ink: .hex("2B2A8C"), inkSoft: .hex("6E6DA8"), border: .hex("2B2A8C"),
                accent: .hex("F05A38"), accentSoft: Color.hex("F05A38").opacity(0.16), success: .hex("3E8E5A"), warning: .hex("F0932B"),
                radius: 14, borderWidth: 1.5, badgeShape: .sticker,
                headingDesign: .rounded, bodyDesign: .monospaced, dataDesign: .monospaced,
                uppercaseLabels: false, labelTracking: 0, borderOpacity: 1.0, rotateStickers: true)
        case .editorial:
            return ThemeTokens(
                theme: t,
                canvas: .hex("C9BC9A"), panel: .hex("F4EFE3"), panelAlt: .hex("E9E1CE"),
                ink: .hex("15110B"), inkSoft: .hex("5A5342"), border: .hex("15110B"),
                accent: .hex("7E2E1C"), accentSoft: .hex("E7D8CC"), success: .hex("4A5E3A"), warning: .hex("9A5A1E"),
                radius: 2, borderWidth: 1, badgeShape: .hairline,
                headingDesign: .serif, bodyDesign: .default, dataDesign: .serif,
                uppercaseLabels: true, labelTracking: 1.5, borderOpacity: 0.55, rotateStickers: false)
        }
    }
}

// MARK: - 透過 Environment 傳遞 token

private struct ThemeTokensKey: EnvironmentKey {
    static let defaultValue: ThemeTokens = .tokens(for: .fieldGuide)
}
extension EnvironmentValues {
    var theme: ThemeTokens {
        get { self[ThemeTokensKey.self] }
        set { self[ThemeTokensKey.self] = newValue }
    }
}

// MARK: - 顏色 helper（#RRGGBB）

extension Color {
    static func hex(_ s: String) -> Color {
        let h = s.hasPrefix("#") ? String(s.dropFirst()) : s
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        return Color(.sRGB,
                     red: Double((v >> 16) & 0xFF) / 255.0,
                     green: Double((v >> 8) & 0xFF) / 255.0,
                     blue: Double(v & 0xFF) / 255.0,
                     opacity: 1.0)
    }
}
