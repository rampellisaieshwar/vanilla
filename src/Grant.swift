import Foundation

/// One yes for one thing. Deleting something is often three buttons (Delete, Delete, Delete for me): the first yes covers the rest of it.
/// It ends with the request, after a minute, in another app, and never reaches further than what was asked.
struct Grant {
    enum Kind { case delete, share, send, settings, other }
    var kind: Kind, place: String, left: Int, until: Date
    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: "\\b(?:\(p))\\b", options: [.regularExpression, .caseInsensitive]) != nil }
    static func kind(_ q: String) -> Kind {
        if has("pay|buy|purchase|order|transfer|donate|subscribe|check ?out|install|log ?out|sign out|shut ?down|restart", q) { return .other }       // each of these is asked every time
        if has("delete|remove|erase|trash|discard|unsend", q) { return .delete }
        if has("send|post|reply all|publish|submit|sending|sends", q) { return .send }
        if has("forward|share|upload|invite", q) { return .share }
        return has("System Settings", q) ? .settings : .other
    }
    /// It goes further than a plain delete: asked again, unless the person said so themselves.
    static func further(_ q: String, words: String) -> Bool {
        for w in ["everyone", "everybody", "permanently", "all", "account", "chat", "conversation", "group", "history"] where has(w, q) && !has(w, words) { return true }
        return false
    }
    init?(yesTo q: String, place p: String, now: Date = Date()) {
        kind = Grant.kind(q); place = p; until = now.addingTimeInterval(60)
        switch kind { case .delete: left = 2; case .share: left = 1; case .settings: left = 8; case .send, .other: return nil }           // a second message is a second question
    }
    mutating func covers(_ q: String, place p: String, words: String, now: Date = Date()) -> Bool {
        let k = Grant.kind(q); guard left > 0, now < until, p == place, k == kind || (kind == .share && k == .send), !Grant.further(q, words: words) else { return false }
        left -= 1; return true
    }
}
