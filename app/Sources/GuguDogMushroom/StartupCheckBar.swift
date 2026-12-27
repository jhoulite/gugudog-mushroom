import SwiftUI

/// 視窗最上方的啟動檢查狀態列。全部通過時只剩一行「準備完成」。
struct StartupCheckBar: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        switch state.startupCheck {
        case .idle:
            EmptyView()
        case .running(let text):
            bar {
                ProgressView().controlSize(.small)
                    .environment(\.colorScheme, .light)     // 系統深色模式下轉圈會變白，在紙色底上看不見
                Text(text).font(.system(size: 13))
                if state.afterStartupCheck != nil {
                    Text("完成後自動開始你剛才按的動作").font(.system(size: 11)).foregroundStyle(CC.inkSoft)
                }
                Spacer(minLength: 0)
            }
        case .done(let r):
            VStack(alignment: .leading, spacing: 0) {
                bar {
                    if r.ready {
                        item(StartupItem(id: "ready", state: .ok, text: "準備完成"))
                    } else {
                        ForEach(r.items) { item($0) }
                    }
                    Spacer(minLength: 0)
                    if let label = r.openLabel {
                        Button(label) { state.runStartupCheck(open: true) }
                            .buttonStyle(SketchPrimaryButtonStyle())
                            .disabled(state.isUsingBlueStacks)
                    }
                    Button("重新檢查") { state.runStartupCheck() }
                        .controlSize(.small)
                        .disabled(state.isUsingBlueStacks)
                        .help("會把皮克敏切到地圖、縮到最小並置中")
                }
                if let hint = r.hint {
                    Text(hint)
                        .font(.system(size: 12)).foregroundStyle(CC.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14).padding(.bottom, 8)
                }
            }
            .background(r.ready ? Color.clear : CC.accentSoft.opacity(0.6))
        }
    }

    private func bar<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 14) { content() }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)   // 固定高度，狀態切換時下方版面不跳動
    }

    private func item(_ i: StartupItem) -> some View {
        let (icon, color): (String, Color) = {
            switch i.state {
            case .ok:      return ("checkmark.circle.fill", CC.success)
            case .problem: return ("exclamationmark.triangle.fill", CC.destructive)
            case .unknown: return ("questionmark.circle.fill", CC.warning)
            case .skipped: return ("minus.circle", CC.inkSoft)
            }
        }()
        return HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(color)
            Text(i.text).foregroundStyle(i.state == .skipped ? CC.inkSoft : CC.ink)
        }
        .font(.system(size: 13))
    }
}
