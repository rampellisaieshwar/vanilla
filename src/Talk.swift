import Foundation

/// When somebody has finished, and what their words are for. No timers and no sound here, so it can all be tested.
enum Talk {
    /// The AI asks back which one or what is meant.
    static func asksBack(_ s: String) -> Bool {
        let l = s.lowercased(); return l.hasSuffix("?") && l.range(of: #"^(sorry,? |hmm,? )?which |(do|did) you mean|are you (asking about|referring to)|what are you referring to"#, options: .regularExpression) != nil
    }
    /// Clearly work, or about the screen: a picture goes along at once, which is quicker. Otherwise only words go, and the AI looks if it finds that it must.
    static func needsScreen(_ s: String) -> Bool {
        let l = " " + s.lowercased().replacingOccurrences(of: "’", with: "'").map { $0.isLetter || $0.isNumber || $0 == "'" ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ") + " "
        if l.range(of: #" (on|at) (the|my|this) (screen|page|tab|window)|what (do|can) you see| look at (this|that|my|the)|(this|that) (page|tab|window|button|mail|email|message|chat|error)|(pinned|pin) tab| read (this|that|it out) "#, options: .regularExpression) != nil { return true }
        let start = #"^ ((hey|hi|hello|ok|okay|so|now|and|then|also|please|just|yes|yeah|no|well|um|uh|vanilla|can you|could you|will you|would you|i want you to|i need you to|i want to|let's|go ahead and|go and|help me|help me to) )*"#
        return l.range(of: start + #"(open|click|press|tap|type|write|send|reply|delete|remove|close|scroll|play|pause|resume|skip|search|find|go to|go back|go|switch|show me|show|select|copy|paste|save|download|upload|move|drag|minimi[sz]e|maximi[sz]e|quit|launch|start|turn|mute|unmute|book|order|buy|add|create|make|fill|submit|post|share|call|message|text|forward|refresh|reload|zoom|log|sign|check my|look|undo|redo|rename|install|set) "#, options: .regularExpression) != nil
    }
    static func plain(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "’", with: "'").components(separatedBy: CharacterSet(charactersIn: ".,!?;:…\"“”")).joined(separator: " ").split(separator: " ").map(String.init)
    }
    static let open: Set<String> = Set("""
        and then or but so because if when while that which who the a an to in on at of for from with into by about as like is are was be will can could should would i i'm we you they he she it's my your his her our their this these those
        open click press select choose type write send tell go find show play search close move put make change add give call um uh hmm er also plus than not don't please just actually basically means i'd i'll let let's
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    /// Seconds of quiet that end it. Long after "and", "the", "open": there is more to come. Short after "stop" or "yes".
    static func patience(_ s: String, slow: Bool = false) -> Double {
        let w = plain(s), k = slow ? 1.5 : 1.0
        switch Vanilla.read(s) { case .stop, .yes, .no, .end: return 0.55; default: break }
        guard let l = w.last else { return 2 }
        if open.contains(l) || s.trimmingCharacters(in: .whitespaces).hasSuffix(",") || s.hasSuffix("…") { return 2.8 * k }
        if w.count <= 2 { return 1.7 * k }
        return (s.last.map { ".?!".contains($0) } == true ? 1.35 : 1.7) * k
    }
    static let filler: Set<String> = ["um", "uh", "hmm", "hm", "mm", "mhm", "ah", "oh", "er", "okay", "ok", "yeah", "yes", "right", "nice", "good", "great", "cool", "thanks", "thank", "you", "wow"]
    static func isFiller(_ s: String) -> Bool { plain(s).allSatisfy(filler.contains) }
    static let noWords: Set<String> = ["no", "nope", "nah", "not", "don't", "dont", "never", "stop", "cancel", "deny", "reject", "wait", "hold", "later"]
    static let yesWords: Set<String> = ["yes", "yeah", "yep", "yup", "ya", "yah", "sure", "okay", "ok", "allow", "allowed", "allows", "allowing", "approve", "approved", "confirm", "confirmed", "proceed", "ahead", "granted"]
    /// What the Mac writes for "allow" and "allow this" in Indian voices (31 Dec). Only as the whole answer, only while it asks.
    static let likeAllow: Set<String> = ["i love", "i love it", "i love this", "allah", "aladdis", "aloud", "a loud", "alow", "a low", "allo", "alo", "hallow", "i low", "i allow", "all out", "all ow"]
    /// Yes, no, or neither, while it asks. Any no wins. A long sentence is no answer, and neither is its own question coming back.
    static func answer(_ heard: String, asked q: String) -> Bool? {
        var w = plain(heard); let own = plain("May I? " + q)
        if let i = own.firstIndex(of: w.first ?? "") { var n = 0; while n < w.count, i + n < own.count, w[n] == own[i + n] { n += 1 }; if n >= 2 { w = Array(w.dropFirst(n)) } }
        guard !w.isEmpty, w.count <= 7 else { return nil }
        if w.contains(where: noWords.contains) { return false }
        if w.contains(where: yesWords.contains) || ["do it", "send it", "go on", "please do"].contains(w.joined(separator: " ")) { return true }
        return likeAllow.contains(w.filter { $0 != "please" }.joined(separator: " ")) ? true : nil
    }
    /// Two halves of one request.
    static func join(_ a: String, _ b: String) -> String { a.trimmingCharacters(in: CharacterSet(charactersIn: " .…,")) + " " + (b.first.map { String($0).lowercased() + b.dropFirst() } ?? "") }
    /// Heard while Vanilla itself speaks: words that aren't its own are the person's. Numbers don't count: "nine" comes back as "9".
    static func isPerson(_ heard: String, over own: String) -> Bool {
        switch Vanilla.read(heard) { case .stop, .end, .no, .instead: return !plain(own).joined(separator: " ").contains(plain(heard).joined(separator: " ")); default: break }
        let mine = Set(plain(own)), new = plain(heard).filter { w in !mine.contains(w) && w.count > 1 && w.first?.isNumber != true && !mine.contains { $0.hasPrefix(w) || (w.count > 3 && w.hasPrefix($0) && $0.count > 3) } }
        return new.count >= 2
    }
}

/// Where the icon goes: beside the work, never on it. All in one coordinate system, whichever.
enum Spot {
    static func score(_ r: CGRect, screen v: CGRect, window w: CGRect?, avoid: [CGRect], near: CGPoint?, now: CGPoint?) -> Double {
        let c = CGPoint(x: r.midX, y: r.midY), diag = hypot(v.width, v.height); func far(_ p: CGPoint) -> Double { hypot(p.x - c.x, p.y - c.y) / diag }
        var s = avoid.contains { $0.intersects(r) } ? 1000.0 : 0
        if let w, !w.isEmpty { s += r.intersection(w).area / r.area * 40; let half = hypot(w.width, w.height) / 2; s += max(0, 1 - hypot(c.x - w.midX, c.y - w.midY) / half) * 45 }
        s += far(near ?? CGPoint(x: w?.midX ?? v.maxX, y: w?.midY ?? v.minY)) * (near == nil ? 80 : 120)
        if let now { s += far(now) * 14 }
        return s
    }
    static func best(size: CGSize, screen v: CGRect, window w: CGRect?, avoid: [CGRect], near: CGPoint?, now: CGRect?) -> CGRect {
        let m = 14.0, a = v.insetBy(dx: m, dy: m); var o: [CGPoint] = []
        for i in 0...6 { for j in 0...6 { o.append(.init(x: a.minX + (a.width - size.width) * Double(i) / 6, y: a.minY + (a.height - size.height) * Double(j) / 6)) } }
        if let w { for x in [w.midX - size.width / 2, w.minX, w.maxX - size.width] { o += [.init(x: x, y: w.maxY + 10), .init(x: x, y: w.minY - size.height - 10)] }
            for y in [w.midY - size.height / 2, w.minY, w.maxY - size.height] { o += [.init(x: w.maxX + 10, y: y), .init(x: w.minX - size.width - 10, y: y)] } }
        let at = now.map { CGPoint(x: $0.midX, y: $0.midY) }, all = o.map { CGRect(origin: $0, size: size) }.filter { a.insetBy(dx: -1, dy: -1).contains($0) }
        guard let b = all.min(by: { score($0, screen: v, window: w, avoid: avoid, near: near, now: at) < score($1, screen: v, window: w, avoid: avoid, near: near, now: at) }) else { return CGRect(origin: a.origin, size: size) }
        // It stays unless somewhere else is clearly better: an icon that wanders is worse than one that is a little off.
        if let now { let here = CGRect(origin: now.origin, size: size); if a.insetBy(dx: -2, dy: -2).contains(here), score(here, screen: v, window: w, avoid: avoid, near: near, now: at) - score(b, screen: v, window: w, avoid: avoid, near: near, now: at) < 7 { return here } }
        return b
    }
}
