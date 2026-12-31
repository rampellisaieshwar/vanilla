import CoreGraphics

/// Is it still the screen that the person said yes to? Judged by the pictures only, never by what the AI calls things.
enum Same {
    static let across = 48, down = 32
    /// How light each small part of a picture is, and how much is going on in it.
    static func parts(_ i: CGImage, _ w: Int = across, _ h: Int = down) -> [Double] {
        let k = 4, W = w * k, H = h * k; var b = [UInt8](repeating: 0, count: W * H)
        guard let c = CGContext(data: &b, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return [] }
        c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: W, height: H)); return b.map(Double.init)
    }
    /// The parts that differ, by number.
    static func changed(_ a: CGImage, _ b: CGImage, _ w: Int = across, _ h: Int = down, over: Double = 7) -> Set<Int> {
        let x = parts(a, w, h), y = parts(b, w, h); guard x.count == y.count, !x.isEmpty else { return Set(0..<(w * h)) }
        var sum = [Double](repeating: 0, count: w * h); for r in 0..<(h * 4) { for c in 0..<(w * 4) { let n = r * w * 4 + c; sum[(r / 4) * w + c / 4] += abs(x[n] - y[n]) } }
        return Set(sum.indices.filter { sum[$0] / 16 > over })
    }
    /// Around the point that is to be clicked: the button, and what is written beside it.
    static func around(_ p: CGPoint, _ a: CGImage, _ b: CGImage) -> Bool {
        guard a.width == b.width, a.height == b.height else { return false }
        let r = CGRect(x: p.x - 330, y: p.y - 34, width: 400, height: 68).intersection(CGRect(x: 0, y: 0, width: a.width, height: a.height)); guard !r.isEmpty, let x = a.cropping(to: r), let y = b.cropping(to: r) else { return false }
        return changed(x, y, 25, 4, over: 14).count <= 3          // a cursor may blink
    }
    /// `later`: once more a moment after `b`. What moves by itself, such as a video, doesn't count.
    static func screen(_ a: CGImage, _ b: CGImage, later: CGImage? = nil) -> Bool {
        guard a.width == b.width, a.height == b.height else { return false }
        var c = changed(a, b); if let l = later { c.subtract(changed(b, l, over: 2)) }; return c.count <= 12
    }
}
