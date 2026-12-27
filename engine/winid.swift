import CoreGraphics
import Foundation
let opts: CGWindowListOption=[.optionOnScreenOnly,.excludeDesktopElements]
guard let l=CGWindowListCopyWindowInfo(opts,kCGNullWindowID) as? [[String:Any]] else{exit(1)}
var best:(Int,Int)?=nil
for w in l {
  guard let n=w[kCGWindowOwnerName as String] as? String, n.localizedCaseInsensitiveContains("BlueStacks"),
        (w[kCGWindowLayer as String] as? Int)==0,
        let id=w[kCGWindowNumber as String] as? Int else {continue}
  var area=0
  if let b=w[kCGWindowBounds as String] as? [String:Any], let ww=b["Width"] as? Double, let hh=b["Height"] as? Double {area=Int(ww*hh)}
  if best==nil || area>best!.1 {best=(id,area)}
}
if let b=best {print(b.0)} else {exit(2)}
