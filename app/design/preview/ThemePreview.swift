import SwiftUI

/// 獨立的「風格預覽」畫面：把 App 的主要 chrome（tab、卡片、尺寸勾選、主按鈕、
/// 結果列含縮圖框/尺寸徽章/空位 chip、log console）用某個風格呈現，供離線渲染成 PNG。
/// 只讀 theme token，不碰真正的 App 畫面。
struct ThemePreview: View {
    let appTheme: AppTheme
    private var t: ThemeTokens { appTheme.tokens }

    var body: some View {
        VStack(spacing: 0) {
            // 頂端列：App 名 + 模式 tab + 風格標記
            HStack(spacing: 12) {
                Text("咕咕狗撿菇").font(t.display(18)).foregroundStyle(t.ink)
                Spacer()
                ThemedTabBar(options: ["框選找菇", "大範圍搜尋"], selection: .constant(1))
                Spacer()
                Text("風格 / \(appTheme.label)").font(t.mono(11)).foregroundStyle(t.inkSoft)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Rectangle().fill(t.border.opacity(t.borderOpacity)).frame(height: t.borderWidth)

            HStack(alignment: .top, spacing: 14) {
                // 左：選範圍 + 尺寸/空位 + 主按鈕
                VStack(alignment: .leading, spacing: 12) {
                    ThemedCard(title: "選範圍", code: "RG-02", icon: "map") {
                        VStack(alignment: .leading, spacing: 7) {
                            regionRow("札幌市", "128 點", true)
                            regionRow("小樽市", "64 點", false)
                            regionRow("函館市", "90 點", false)
                        }
                    }
                    ThemedCard(title: "尺寸 / 空位", icon: "slider.horizontal.3") {
                        VStack(alignment: .leading, spacing: 9) {
                            ThemedCheckRow(title: "巨大", on: true)
                            ThemedCheckRow(title: "一般", on: true)
                            StatusChip(text: "沒人打 (N=0)", good: true)
                            PrimaryButton(title: "開始巡座標掃描", systemImage: "location.magnifyingglass")
                                .padding(.top, 2)
                            Text("進度 12 / 128 · 目前 43.062, 141.354 · 刪 5")
                                .font(t.data(10)).foregroundStyle(t.inkSoft)
                        }
                    }
                }
                .frame(width: 300)

                // 右：掃描結果（看得出徽章/chip/縮圖）+ log
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("掃描結果").font(t.display(16)).foregroundStyle(t.ink)
                        Spacer()
                        Text("掃描 240 張 · 符合 3 張").font(t.data(11)).foregroundStyle(t.inkSoft)
                    }
                    resultRow("25.033, 121.565", "巨大", giant: true,  status: "沒人打（5 空位）",   good: true)
                    resultRow("43.062, 141.354", "一般", giant: false, status: "有人打・還有 3 空位", good: false)
                    resultRow("34.686, 135.520", "一般", giant: false, status: "沒人打（5 空位）",   good: true)
                    ThemedConsole(lines: [
                        "[12:04:11] 開始巡座標掃描：札幌市（128 點）",
                        "[12:04:33] ✅ 存 43.062_141.354.png　符合（一般 x1）",
                        "[12:04:55] [12/128] 43.070, 141.362"
                    ])
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            Spacer(minLength: 0)
        }
        .frame(width: 920, height: 600)
        .background(t.canvas)
        .environment(\.theme, t)
    }

    @ViewBuilder private func regionRow(_ name: String, _ count: String, _ sel: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: sel ? "largecircle.fill.circle" : "circle")
                .font(.system(size: 12)).foregroundStyle(sel ? t.accent : t.inkSoft)
            Text(name).font(t.bodyFont(12)).foregroundStyle(t.ink)
            Text(count).font(t.data(10)).foregroundStyle(t.inkSoft)
            Spacer()
            if sel {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 11)).foregroundStyle(t.success)
            }
        }
    }

    @ViewBuilder private func resultRow(_ coord: String, _ size: String, giant: Bool, status: String, good: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ThemedThumbFrame {
                ZStack {
                    Rectangle().fill(t.panelAlt)
                    // 假地圖：淡路網 + 中央菇釘（純圖形，離線渲染穩定）
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 58));  p.addLine(to: CGPoint(x: 50, y: 30))
                        p.move(to: CGPoint(x: 16, y: 0));  p.addLine(to: CGPoint(x: 36, y: 84))
                    }.stroke(t.inkSoft.opacity(0.25), lineWidth: 2)
                    Circle().fill(t.accent).frame(width: 13, height: 13)
                        .overlay(Circle().stroke(t.panel, lineWidth: 2))
                }
                .frame(width: 50, height: 84)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(coord).font(t.data(14, .semibold)).foregroundStyle(t.ink)
                ThemedBadge(text: size, giant: giant)
                StatusChip(text: status, good: good)
            }
            Spacer()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: t.radius).fill(t.panel))
        .overlay(RoundedRectangle(cornerRadius: t.radius)
            .stroke(t.border.opacity(t.borderOpacity), lineWidth: t.borderWidth))
    }
}
