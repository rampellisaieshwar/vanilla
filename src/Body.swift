import AppKit
import ApplicationServices
import Carbon
import ScreenCaptureKit

struct Shot { var image: CGImage; var jpeg: Data; var note: String }
struct Step { var kind: String; var x = 0.0, y = 0.0, x2 = 0.0, y2 = 0.0; var text = ""; var what = ""; var button = "left"; var count = 1; var amount = 3; var risk = false; var mods: [String] = [] }

/// Eyes and hands. The real one is the Mac; the tests have a pretend one.
protocol Body: AnyObject {
    func look(display: Int?, zoom: CGRect?) async throws -> Shot
    func refresh() async throws                    // the same view again, for the checks before a click
    var last: CGImage? { get }                     // the last whole picture
    func check(_ s: Step) -> Verdict
    func act(_ s: Step) async throws
    var place: String { get }                      // the app in front: a yes counts only there
}
struct Trouble: Error, CustomStringConvertible { var description: String; init(_ d: String) { description = d } }

func jpeg(_ i: CGImage, _ q: Double = 0.72) -> Data {
    NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: q]) ?? Data()
}

final class Mac: Body {
    static let long = 1440.0                        // the picture's longer side; Claude's points are in its pixels
    var frame = CGRect.zero, scale = 1.0            // of the last picture: what a point in it is on the Mac
    var last: CGImage?
    var ownPanel: () -> CGRect = { .zero }          // in the same top-left coordinates
    var aim: (CGPoint) -> Void = { _ in }           // where it is about to click: the icon goes beside that
    private var shown = 1

    static func canControl() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        guard let q = everyApp else { return true }
        return AXIsProcessTrustedWithOptions(q as CFDictionary)
    }
    static func canSee() -> Bool { CGPreflightScreenCaptureAccess() }
    /// macOS 27.3 can allow an app to control only some apps; this asks about all. The names are looked up, so it runs on older ones too.
    static let everyApp: [String: Any]? = {
        func word(_ n: String) -> CFString? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), n)?.assumingMemoryBound(to: CFString?.self).pointee }
        guard let k = word("kAXTrustedCheckOptionTargetBundleIdentifier"), let v = word("kAXTrustedCheckTargetAllApplications") else { return nil }
        return [k as String: v]
    }()

    func look(display: Int?, zoom: CGRect?) async throws -> Shot {
        let c: SCShareableContent
        do { c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) } catch { throw Trouble("I can't see the screen: Screen Recording is off for Vanilla.") }
        let ds = c.displays.sorted { $0.frame.minX < $1.frame.minX }
        let front = frontWindowFrame()
        guard let d = display.flatMap({ (1...max(1, ds.count)).contains($0) ? ds[$0 - 1] : nil })
                ?? front.flatMap({ f in ds.max { $0.frame.intersection(f).area < $1.frame.intersection(f).area } }) ?? ds.first else { throw Trouble("I can't see a screen: it's asleep or locked.") }
        let hidden = c.applications.filter { Guard.secret.contains($0.bundleIdentifier) || $0.processID == getpid() }
        let f = SCContentFilter(display: d, excludingApplications: hidden, exceptingWindows: []), q = SCStreamConfiguration()
        var region = CGRect(origin: .zero, size: d.frame.size)
        if let z = zoom, frame != .zero {
            region = CGRect(x: z.minX / scale + frame.minX - d.frame.minX, y: z.minY / scale + frame.minY - d.frame.minY, width: z.width / scale, height: z.height / scale).intersection(region)
            guard region.width > 8, region.height > 8 else { throw Trouble("That part is outside the picture.") }
            q.sourceRect = region
        }
        let s = Mac.long / max(region.width, region.height)
        q.width = Int(region.width * s); q.height = Int(region.height * s); q.showsCursor = true
        let img = try await SCScreenshotManager.captureImage(contentFilter: f, configuration: q)
        // After a zoom, points are still those of the whole picture: one kind of number, no mistakes.
        if zoom == nil { frame = d.frame; scale = s; last = img; shown = ds.firstIndex(of: d)! + 1 }
        var n = "Picture \(img.width)x\(img.height)."
        if zoom != nil { n = "Close-up of part of the screen, only for reading. Points to click are always in the last full picture." }
        else {
            let a = NSWorkspace.shared.frontmostApplication
            n += " In front: \(a?.localizedName ?? "nothing")."
            if ds.count > 1 { n += " Display \(ds.firstIndex(of: d)! + 1) of \(ds.count)." }
            if !hidden.filter({ $0.processID != getpid() }).isEmpty { n += " A password app is open; it is left out of the picture." }
        }
        return Shot(image: img, jpeg: jpeg(img), note: n)
    }
    var place: String { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }
    func refresh() async throws { _ = try await look(display: shown, zoom: nil) }
    func frontWindowFrame() -> CGRect? {
        guard let p = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        return l.first { $0[kCGWindowOwnerPID as String] as? pid_t == p && $0[kCGWindowLayer as String] as? Int == 0 }
            .flatMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
    }
    func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: frame.minX + x / scale, y: frame.minY + y / scale) }

    // ---- what is under a point, what has the keyboard
    func value(_ e: AXUIElement, _ a: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil }
    func label(_ e: AXUIElement) -> String? {
        for a in [kAXTitleAttribute, kAXDescriptionAttribute, "AXPlaceholderValue", kAXHelpAttribute] { if let s = value(e, a) as? String, !s.isEmpty { return s } }
        return nil
    }
    func role(_ e: AXUIElement) -> String? {
        let sub = value(e, kAXSubroleAttribute) as? String
        return sub == kAXSecureTextFieldSubrole ? "secure" : sub == "AXSearchField" ? sub : value(e, kAXRoleAttribute) as? String
    }
    func under(_ p: CGPoint) -> (label: String?, role: String?, app: String?) {
        let sys = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(sys, 0.4)
        var e: AXUIElement?; var pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(sys, Float(p.x), Float(p.y), &e) == .success, let e else { return (nil, nil, windowApp(p)) }
        AXUIElementGetPid(e, &pid)
        return (label(e), role(e), NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? windowApp(p))
    }
    func windowApp(_ p: CGPoint) -> String? {
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in l where w[kCGWindowOwnerPID as String] as? pid_t != getpid() && (w[kCGWindowAlpha as String] as? Double ?? 1) > 0 && (w[kCGWindowLayer as String] as? Int ?? 0) < 25 {
            if let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), b.contains(p), let i = w[kCGWindowOwnerPID as String] as? pid_t {
                return NSRunningApplication(processIdentifier: i)?.bundleIdentifier }
        }
        return nil
    }
    func focus() -> Guard.Focus {
        let a = NSWorkspace.shared.frontmostApplication; var f = Guard.Focus(app: a?.localizedName, id: a?.bundleIdentifier)
        guard let a else { return f }
        let x = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(x, 0.4)
        if let w = value(x, kAXFocusedWindowAttribute) { f.window = value(w as! AXUIElement, kAXTitleAttribute) as? String }
        if let e = value(x, kAXFocusedUIElementAttribute) { let e = e as! AXUIElement; f.role = role(e); f.label = label(e); if f.role != "secure" { f.value = value(e, kAXValueAttribute) as? String } }
        return f
    }

    func check(_ s: Step) -> Verdict {
        switch s.kind {
        case "click", "drag":
            guard frame != .zero, let img = last else { return .refuse("Look at the screen first.") }
            var out = Verdict.go
            for (x, y) in s.kind == "drag" ? [(s.x, s.y), (s.x2, s.y2)] : [(s.x, s.y)] {
                guard x >= 0, y >= 0, x <= Double(img.width), y <= Double(img.height) else { return .refuse("(\(Int(x)), \(Int(y))) is outside the picture.") }
                let p = at(x, y)
                aim(p)
                if ownPanel().insetBy(dx: -6, dy: -6).contains(p) { return .refuse("Vanilla's own panel is over that spot. Only the person presses its buttons. Scroll or move the window instead.") }
                let u = under(p), v = Guard.click(what: s.what, risk: s.risk, axLabel: u.label, axRole: u.role, seen: Guard.words(in: img, at: CGPoint(x: x, y: y), scale: scale), app: u.app)
                if case .refuse = v { return v }
                if v != .go { out = v }
            }
            return out
        case "key": return Guard.key(s.text, risk: s.risk, focus: focus())
        case "type": let v = Guard.type(s.text, focus: focus(), secureInput: IsSecureEventInputEnabled()); return v == .go && s.risk ? .ask("Type “\(s.text.prefix(100))”") : v
        case "open": let v = Guard.open(s.text); return v == .go && s.risk ? .ask("Open \(s.text.prefix(120))") : v
        case "scroll", "wait": return .go
        default: return .refuse("There is no step “\(s.kind)”.")
        }
    }

    func post(_ e: CGEvent?) throws { guard let e else { throw Trouble("macOS didn't take that.") }; e.post(tap: .cghidEventTap) }
    static let flags: [String: CGEventFlags] = ["cmd": .maskCommand, "command": .maskCommand, "shift": .maskShift, "option": .maskAlternate, "alt": .maskAlternate, "ctrl": .maskControl, "control": .maskControl, "fn": .maskSecondaryFn]
    static let keys: [String: CGKeyCode] = {
        var k: [String: CGKeyCode] = ["return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53, "forwarddelete": 117, "left": 123, "right": 124, "down": 125, "up": 126,
            "home": 115, "end": 119, "pageup": 116, "pagedown": 121, "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111]
        for (c, n) in zip("asdfhgzxcv", 0...9) { k[String(c)] = CGKeyCode(n) }
        for (c, n) in ["b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50] { k[c] = CGKeyCode(n) }
        k["plus"] = 24; k["minus"] = 27
        return k
    }()
    static func parse(_ combo: String) throws -> (CGKeyCode, CGEventFlags) {
        let p = combo.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }; var f: CGEventFlags = []
        for m in p.dropLast() { guard let x = flags[m] else { throw Trouble("I don't know the key “\(m)”.") }; f.insert(x) }
        guard let l = p.last, let k = keys[l] else { throw Trouble("I don't know the key “\(combo)”.") }
        if (123...126).contains(k) { f.insert([.maskNumericPad, .maskSecondaryFn]) }
        return (k, f)
    }
    func press(_ k: CGKeyCode, _ f: CGEventFlags) async throws {
        for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: k, keyDown: down); e?.flags = f; try post(e); try await Task.sleep(for: .milliseconds(12)) }
    }
    func move(to p: CGPoint) async throws {                      // the pointer glides there, so a person can follow it
        let a = CGEvent(source: nil)?.location ?? p, n = max(4, min(16, Int(hypot(p.x - a.x, p.y - a.y) / 45)))
        for i in 1...n { let t = Double(i) / Double(n), e = t * t * (3 - 2 * t)
            try post(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: a.x + (p.x - a.x) * e, y: a.y + (p.y - a.y) * e), mouseButton: .left)); try await Task.sleep(for: .milliseconds(9)) }
    }
    func act(_ s: Step) async throws {
        guard Mac.canControl() || s.kind == "wait" || s.kind == "open" else { throw Trouble("I can't click or type: that permission is off for Vanilla in System Settings.") }
        switch s.kind {
        case "click":
            let p = at(s.x, s.y), right = s.button == "right"; try await move(to: p)
            let f = s.mods.reduce(into: CGEventFlags()) { if let x = Mac.flags[$1.lowercased()] { $0.insert(x) } }
            for i in 1...max(1, min(3, s.count)) { for t in right ? [CGEventType.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
                let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: right ? .right : .left); e?.setIntegerValueField(.mouseEventClickState, value: Int64(i)); e?.flags = f
                try post(e); try await Task.sleep(for: .milliseconds(25)) } }
        case "drag":
            let a = at(s.x, s.y), b = at(s.x2, s.y2); try await move(to: a)
            try post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: a, mouseButton: .left)); try await Task.sleep(for: .milliseconds(120))
            for i in 1...20 { let t = Double(i) / 20; try post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), mouseButton: .left)); try await Task.sleep(for: .milliseconds(14)) }
            try await Task.sleep(for: .milliseconds(120)); try post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: b, mouseButton: .left))
        case "scroll":
            if s.x > 0 || s.y > 0 { try await move(to: at(s.x, s.y)) }
            let n = Int32(max(1, min(20, s.amount))) * 3, d = s.text.lowercased()
            try post(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: d == "up" ? n : d == "down" ? -n : 0, wheel2: d == "left" ? n : d == "right" ? -n : 0, wheel3: 0))
        case "key": let (k, f) = try Mac.parse(s.text); try await press(k, f); try await Task.sleep(for: .milliseconds(30))
        case "type":                                            // a new line is Shift-Return: Return alone would send in a chat, unasked
            for (i, line) in s.text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\t", with: "    ").components(separatedBy: "\n").enumerated() {
                if i > 0 { try await press(36, .maskShift) }
                var u = Array(line.utf16)[...]
                while !u.isEmpty {
                    var n = min(16, u.count); if n < u.count, UTF16.isLeadSurrogate(u[u.startIndex + n - 1]) { n -= 1 }
                    let part = Array(u.prefix(n)); u = u.dropFirst(n)
                    for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down); e?.flags = []; e?.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part); try post(e) }
                    try await Task.sleep(for: .milliseconds(14))
                }
            }
        case "open": try await open(s.text)
        case "wait": try await Task.sleep(for: .seconds(max(0.2, min(10, Double(s.amount)))))
        default: throw Trouble("There is no step “\(s.kind)”.")
        }
    }
    static func apps() -> [String: URL] {
        var o: [String: URL] = [:]
        for d in ["/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", "/Applications", NSHomeDirectory() + "/Applications", "/System/Library/CoreServices"] {
            for n in (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] where n.hasSuffix(".app") { o[String(n.dropLast(4)).lowercased()] = URL(fileURLWithPath: d + "/" + n) } }
        return o
    }
    func open(_ t: String) async throws {
        let c = NSWorkspace.OpenConfiguration(); c.activates = true
        if t.contains(":"), let u = URL(string: t), u.scheme != nil { try await openURL(u); return }
        let apps = Mac.apps(), n = t.lowercased().replacingOccurrences(of: ".app", with: "")
        if let u = t.hasPrefix("/") && t.hasSuffix(".app") ? URL(fileURLWithPath: t) : apps[n] ?? apps.filter({ $0.key.contains(n) || n.contains($0.key) }).min(by: { $0.key.count < $1.key.count })?.value {
            if let id = Foundation.Bundle(url: u)?.bundleIdentifier, case .refuse(let w) = Guard.app(id) { throw Trouble(w) }
            _ = try await NSWorkspace.shared.openApplication(at: u, configuration: c); return
        }
        if t.hasPrefix("/") || t.hasPrefix("~") { let p = (t as NSString).expandingTildeInPath; guard FileManager.default.fileExists(atPath: p) else { throw Trouble("There is no \(t).") }; try await openURL(URL(fileURLWithPath: p)); return }
        if t.contains("."), !t.contains(" "), let u = URL(string: "https://" + t) { try await openURL(u); return }
        throw Trouble("There is no app called “\(t)” on this Mac.")
    }
    func openURL(_ u: URL) async throws { _ = try await NSWorkspace.shared.open(u, configuration: NSWorkspace.OpenConfiguration()) }
}
extension CGRect { var area: Double { isNull ? 0 : width * height } }
