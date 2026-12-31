import AppKit
let d = CommandLine.arguments[1]
for s in [16, 32, 128, 256, 512] { for k in [1, 2] { let n = Double(s * k), c = CGContext(data: nil, width: Int(n), height: Int(n), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: n / 100, y: n / 100); c.addPath(CGPath(roundedRect: CGRect(x: 9, y: 9, width: 82, height: 82), cornerWidth: 19, cornerHeight: 19, transform: nil)); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [CGColor(red: 0.98, green: 0.62, blue: 0.3, alpha: 1), CGColor(red: 0.83, green: 0.3, blue: 0.35, alpha: 1)] as CFArray, locations: nil)!, start: .init(x: 20, y: 95), end: .init(x: 80, y: 5), options: [])
    c.setFillColor(.white); c.move(to: .init(x: 22, y: 50)); c.addLine(to: .init(x: 80, y: 74)); c.addLine(to: .init(x: 60, y: 24)); c.addLine(to: .init(x: 47, y: 43)); c.closePath(); c.fillPath()
    c.setStrokeColor(CGColor(red: 0.88, green: 0.42, blue: 0.33, alpha: 1)); c.setLineWidth(3); c.move(to: .init(x: 47, y: 43)); c.addLine(to: .init(x: 78, y: 72)); c.strokePath()
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(d)/icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png")) } }
