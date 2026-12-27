import CoreGraphics
import Foundation
// 印出 BlueStacks 最大一般視窗的螢幕座標與大小： "X Y W H"（點，左上原點）
let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
guard let l = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { exit(1) }
var best: (Double, Double, Double, Double, Int)? = nil
for w in l {
  guard let n = w[kCGWindowOwnerName as String] as? String, n.localizedCaseInsensitiveContains("BlueStacks"),
        (w[kCGWindowLayer as String] as? Int) == 0,
        let b = w[kCGWindowBounds as String] as? [String: Any],
        let x = b["X"] as? Double, let y = b["Y"] as? Double,
        let ww = b["Width"] as? Double, let hh = b["Height"] as? Double else { continue }
  let area = Int(ww * hh)
  if best == nil || area > best!.4 { best = (x, y, ww, hh, area) }
}
if let b = best { print("\(Int(b.0)) \(Int(b.1)) \(Int(b.2)) \(Int(b.3))") } else { exit(2) }
