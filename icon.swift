// icon.swift: draws the app's icon (compiled together with src/Cone.swift).
import AppKit
@main struct Icon {
    static func main() {
        let d = CommandLine.arguments[1]; func col(_ h: Int) -> CGColor { CGColor(red: Double(h >> 16) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: 1) }
        for s in [16, 32, 128, 256, 512] { for k in [1, 2] {
            let n = Double(s * k), c = CGContext(data: nil, width: Int(n), height: Int(n), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.translateBy(x: 0, y: n); c.scaleBy(x: n / 100, y: -n / 100)
            c.addPath(CGPath(roundedRect: CGRect(x: 9, y: 9, width: 82, height: 82), cornerWidth: 19, cornerHeight: 19, transform: nil)); c.clip()
            c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [col(0x5B3A22), col(0x2E1B10)] as CFArray, locations: nil)!, start: .init(x: 50, y: 9), end: .init(x: 50, y: 91), options: [])
            c.translateBy(x: 19, y: 19); c.scaleBy(x: 0.64, y: 0.64); c.setLineJoin(.round)
            // the cone: a pointer with a waffle pattern
            c.addPath(Cone.wafer()); c.setFillColor(col(0xE9A755)); c.setStrokeColor(col(0xE9A755)); c.setLineWidth(6); c.drawPath(using: .fillStroke)
            c.saveGState(); c.addPath(Cone.wafer()); c.clip(); c.setStrokeColor(col(0xB97732)); c.setLineWidth(2.6)
            for i in 0..<5 { let o = Double(i) * 13; c.move(to: .init(x: 14 + o, y: 0)); c.addLine(to: .init(x: 24 + o, y: 80)); c.move(to: .init(x: 0, y: 14 + o)); c.addLine(to: .init(x: 80, y: 24 + o)) }; c.strokePath(); c.restoreGState()
            // the scoop, with vanilla seeds
            c.addPath(Cone.scoop()); c.setFillColor(col(0xFFF4D6)); c.setStrokeColor(col(0xFFF4D6)); c.setLineWidth(6); c.drawPath(using: .fillStroke)
            c.setFillColor(col(0x6B4426)); for (x, y) in [(66.0, 60.0), (76, 68), (62, 76), (80, 54), (54, 72), (71, 82), (86, 66)] { c.fillEllipse(in: CGRect(x: x, y: y, width: 2.6, height: 2.6)) }
            try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(d)/icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png"))
        } }
    }
}
