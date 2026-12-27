// 把一張正方形圖做成 macOS App 圖示（標準圓角外形，1024 畫布內 824 見方）。
// 換圖示：把新圖放進 icon/ → 在 app/ 執行
//   swift icon/make_icon.swift icon/icon_source.webp AppIcon.icns && ./build_app.sh
import AppKit
import SwiftUI

let args = CommandLine.arguments
guard args.count == 3, let src = NSImage(contentsOfFile: args[1]),
      let art = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("用法: swift make_icon.swift <正方形圖片> <輸出.icns>"); exit(2)
}
guard art.width == art.height else { print("❌ 圖片要是正方形（目前 \(art.width)x\(art.height)）"); exit(2) }

let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: set) }

// 不附 16/32pt：那兩級邊緣落在半像素上，macOS 26 會當成不合規外形、加灰框縮小；省略後由系統從 128pt 縮，才正常。
for pt in [128, 256, 512] {
    for scale in [1, 2] {
        let px = pt * scale, k = CGFloat(px) / 1024
        let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        let box = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
        ctx.addPath(RoundedRectangle(cornerRadius: 185.4 * k, style: .continuous).path(in: box).cgPath)
        ctx.clip()
        ctx.draw(art, in: box)
        let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        try png.write(to: set.appendingPathComponent("icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", args[2]]
try p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "✅ 已產生 \(args[2])" : "❌ iconutil 失敗")
if p.terminationStatus != 0 { exit(1) }
