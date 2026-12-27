import Vision
import AppKit
import Foundation
let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: ocr <image>"); exit(1) }
guard let img = NSImage(contentsOf: URL(fileURLWithPath: args[1])),
      let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("load fail"); exit(2) }
let W = cg.width, H = cg.height
let req = VNRecognizeTextRequest { (request, _) in
    guard let obs = request.results as? [VNRecognizedTextObservation] else { return }
    for o in obs {
        if let t = o.topCandidates(1).first {
            let b = o.boundingBox  // normalized, origin bottom-left
            let px = Int(b.minX*Double(W)); let py = Int((1-b.maxY)*Double(H))  // 轉成左上原點像素
            print("px(\(px),\(py)) w\(Int(b.width*Double(W)))\t\(t.string)")
        }
    }
}
req.recognitionLevel = .accurate
req.usesLanguageCorrection = false
let handler = VNImageRequestHandler(cgImage: cg, options: [:])
try? handler.perform([req])
