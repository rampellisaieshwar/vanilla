import ApplicationServices
import AppKit
import Vision

/// What is asked first, what is refused. Decided here, in code: Claude can ask for more caution, never for less.
enum Verdict: Equatable { case go, ask(String), refuse(String) }

enum Guard {
    static let secret: Set<String> = ["com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.apple.Passwords", "com.apple.keychainaccess",
                                      "org.keepassxc.keepassxc", "com.lastpass.LastPass", "com.dashlane.Dashlane", "me.proton.pass.electron"]
    static let terminals: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper"]
    static let settings = "com.apple.systempreferences"

    static let risky = try! NSRegularExpression(pattern: #"\b(send|post|publish|submit|tweet|reply all|buy|purchase|pay|order|check ?out|subscribe|donate|transfer|book now|delete|remove|erase|trash|discard|empty|reset|format|uninstall|install|allow|authori[sz]e|grant|approve|accept|agree|confirm|sign out|log ?out|shut ?down|restart|factory|share|invite|upload|forward|call|unfriend|block|leave group|don.t save|replace|overwrite|deploy|merge|push)\b"#, options: .caseInsensitive)
    static func isRisky(_ s: String) -> Bool { risky.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// A label on a button is short; a headline that has "pay" in it is only something to read.
    static func riskyLabel(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty, s.split(separator: " ").count <= 5, isRisky(s) else { return nil }
        return s
    }
    static func app(_ id: String?) -> Verdict {
        guard let id else { return .go }
        if secret.contains(id) { return .refuse("That's a password app. I never act there.") }
        if terminals.contains(id) { return .refuse("That's a terminal. I never act there.") }
        return .go
    }

    static func click(what: String, risk: Bool, axLabel: String?, axRole: String?, seen: [String], app id: String?) -> Verdict {
        if case .refuse(let w) = app(id) { return .refuse(w) }
        if axRole == "secure" { return .refuse("That's a password field. Please fill it in yourself.") }
        if id == settings { return .ask("Click “\(axLabel ?? what)” in System Settings") }
        if risk { return .ask("Click “\(what)”") }
        for l in [axLabel, what] + seen { if let r = riskyLabel(l) { return .ask("Click “\(r)”" + (r == what ? "" : " (\(what))")) } }
        return .go
    }

    static let chat = try! NSRegularExpression(pattern: #"telegram|whatsapp|slack|discord|messenger|messages|signal|teams|gmail|mail|outlook|instagram|linkedin|\bx\b|twitter|chatgpt|claude|gemini|muse"#, options: .caseInsensitive)
    struct Focus { var role: String?; var label: String?; var value: String?; var window: String?; var app: String?; var id: String? }
    static func key(_ combo: String, risk: Bool, focus f: Focus) -> Verdict {
        if case .refuse(let w) = app(f.id) { return .refuse(w) }
        if f.role == "secure", !["escape", "esc", "tab"].contains(combo) { return .refuse("That's a password field. Please fill it in yourself.") }
        let k = Set(combo.lowercased().split(separator: "+").map(String.init))
        let place = f.app ?? "this app"
        if risk { return .ask("Press \(combo) in \(place)") }
        if f.id == settings, k.count == 1 { return .ask("Press \(combo) in System Settings") }
        let enter = !k.isDisjoint(with: ["return", "enter"]), del = !k.isDisjoint(with: ["delete", "backspace", "forwarddelete"])
        if k.contains("cmd"), enter { return .ask("Press \(combo) in \(place) (this usually sends)") }
        if k == ["cmd", "shift", "d"] { return .ask("Press \(combo) in \(place) (this can send a mail)") }
        if k.contains("cmd"), del { return .ask(f.role == "AXTextField" || f.role == "AXTextArea" ? "Delete text in \(place)" : "Delete the selection in \(place)") }
        if k.isSuperset(of: ["cmd", "shift", "q"]) || k.isSuperset(of: ["ctrl", "cmd", "eject"]) { return .ask("Log out of this Mac") }
        if enter || k == ["space"] {
            if let r = riskyLabel(f.label), f.role != "AXTextField", f.role != "AXTextArea", f.role != "AXComboBox" { return .ask("Press “\(r)”") }
        }
        if enter, !k.contains("shift") {
            let l = (f.label ?? "").lowercased()
            if ["search", "address", "url", "find", "location", "go to"].contains(where: l.contains) || f.role == "AXSearchField" { return .go }
            let where_ = "\(f.window ?? "") \(f.app ?? "") \(l)"
            let chatty = chat.firstMatch(in: where_, range: NSRange(where_.startIndex..., in: where_)) != nil || ["message", "comment", "reply", "chat"].contains(where: l.contains)
            if chatty, f.role != "AXRow", f.role != "AXCell", f.role != "AXMenuItem", f.role != "AXLink" {
                let v = (f.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return .ask("Press Return in \(place)" + (v.isEmpty ? " (this can send a message)" : ", sending: “\(v.prefix(160))”"))
            }
        }
        return .go
    }

    static func type(_ text: String, focus f: Focus, secureInput: Bool) -> Verdict {
        if case .refuse(let w) = app(f.id) { return .refuse(w) }
        if f.role == "secure" || secureInput { return .refuse("That's a password field. Please type it yourself.") }
        if text.lowercased().trimmingCharacters(in: .whitespaces).hasPrefix("javascript:") { return .refuse("I don't run scripts in the address bar.") }
        return f.id == settings ? .ask("Type “\(text.prefix(60))” in System Settings") : .go
    }

    static func open(_ target: String) -> Verdict {
        let t = target.trimmingCharacters(in: .whitespaces)
        if let u = URL(string: t), let s = u.scheme?.lowercased(), t.contains(":") {
            return ["http", "https"].contains(s) ? .go : .ask("Open the link \(t.prefix(120))")
        }
        let ext = (t as NSString).pathExtension.lowercased()
        if (t.hasPrefix("/") || t.hasPrefix("~")), ext != "app" {
            let p = (t as NSString).expandingTildeInPath
            var dir: ObjCBool = false
            let there = FileManager.default.fileExists(atPath: p, isDirectory: &dir)
            if ["command", "sh", "zsh", "tool", "pkg", "mpkg", "dmg", "scpt", "applescript", "workflow", "terminal", "jar", "py", "shortcut", "mobileconfig", "prefpane", "webloc", "inetloc", "fileloc"].contains(ext)
                || (there && !dir.boolValue && FileManager.default.isExecutableFile(atPath: p)) { return .ask("Open \(p), which can run or install something") }
        }
        return .go
    }

    /// The words on the screen right at a click, read on this Mac: a check that doesn't depend on what Claude says it clicks.
    static func words(in img: CGImage, at p: CGPoint, scale: Double) -> [String] {
        let w = 190 * scale, h = 34 * scale
        guard let small = img.cropping(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h)),
              let g = CGContext(data: nil, width: small.width * 2, height: small.height * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return [] }
        g.interpolationQuality = .high; g.draw(small, in: CGRect(x: 0, y: 0, width: g.width, height: g.height)); guard let c = g.makeImage() else { return [] }
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .fast; r.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: c).perform([r])
        return (r.results ?? []).compactMap { o in
            guard let s = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox.insetBy(dx: -0.04, dy: -0.15)                   // only what lies under the point itself
            return b.contains(CGPoint(x: 0.5, y: 0.5)) ? s : nil
        }
    }
}
