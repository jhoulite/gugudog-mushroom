import SwiftUI
import AppKit

@main
enum Render {
    @MainActor static func main() {
        _ = NSApplication.shared                       // 初始化字體/繪製環境（CLI 下 ImageRenderer 繪字需要）
        NSApplication.shared.setActivationPolicy(.prohibited)

        let outDir = CommandLine.arguments.count > 1
            ? CommandLine.arguments[1]
            : FileManager.default.currentDirectoryPath

        for theme in AppTheme.allCases {
            let renderer = ImageRenderer(content: ThemePreview(appTheme: theme))
            renderer.scale = 2.0
            guard let cg = renderer.cgImage else { print("FAIL cgImage \(theme.rawValue)"); continue }
            let rep = NSBitmapImageRep(cgImage: cg)
            guard let data = rep.representation(using: .png, properties: [:]) else {
                print("FAIL png \(theme.rawValue)"); continue
            }
            let url = URL(fileURLWithPath: outDir).appendingPathComponent("preview_\(theme.rawValue).png")
            do { try data.write(to: url); print("OK \(url.path)  \(cg.width)x\(cg.height)") }
            catch { print("ERR \(theme.rawValue) \(error)") }
        }
    }
}
