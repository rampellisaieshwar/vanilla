import AppKit
import SwiftUI

/// The sign: an ice cream whose cone is a mouse pointer. Drawn in a square of 100, y down.
enum Cone {
    static func wafer(_ g: CGFloat = 0) -> CGPath {        // the pointer
        let p = CGMutablePath(); p.move(to: .init(x: 9, y: 9)); p.addLine(to: .init(x: 68 - g, y: 34)); p.addLine(to: .init(x: 34, y: 68 - g)); p.closeSubpath(); return p
    }
    static func scoop() -> CGPath {                         // round at the far side, wavy where it sits on the cone
        let p = CGMutablePath(); p.move(to: .init(x: 69, y: 30)); p.addCurve(to: .init(x: 80, y: 80), control1: .init(x: 97, y: 34), control2: .init(x: 99, y: 62)); p.addCurve(to: .init(x: 30, y: 69), control1: .init(x: 62, y: 99), control2: .init(x: 34, y: 97))
        p.addCurve(to: .init(x: 43, y: 58), control1: .init(x: 32, y: 60), control2: .init(x: 40, y: 66)); p.addCurve(to: .init(x: 57, y: 45), control1: .init(x: 45, y: 48), control2: .init(x: 54, y: 54)); p.addCurve(to: .init(x: 69, y: 30), control1: .init(x: 60, y: 34), control2: .init(x: 66, y: 40)); p.closeSubpath(); return p
    }
    private static func fit(_ p: CGPath, _ r: CGRect) -> CGPath { var t = CGAffineTransform(translationX: r.minX, y: r.minY).scaledBy(x: r.width / 100, y: r.height / 100); return p.copy(using: &t)! }
    struct Wafer: Shape { func path(in r: CGRect) -> Path { Path(Cone.fit(Cone.wafer(), r)) } }
    struct Scoop: Shape { func path(in r: CGRect) -> Path { Path(Cone.fit(Cone.scoop(), r)) } }
    /// For the menu bar: a black shape that macOS colours.
    static func menu(full: Bool) -> NSImage {
        let i = NSImage(size: .init(width: 18, height: 18), flipped: true) { r in
            let c = NSGraphicsContext.current!.cgContext; c.setLineWidth(1.3); c.setLineJoin(.round)
            c.addPath(fit(wafer(), r)); c.fillPath(); c.addPath(fit(scoop(), r)); if full { c.fillPath() } else { c.strokePath() }; return true }
        i.isTemplate = true; return i
    }
}
