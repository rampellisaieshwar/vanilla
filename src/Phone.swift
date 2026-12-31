import Foundation

/// The same question on the person's phone, through AgentBridge if they have it: whichever is answered first counts.
/// AgentBridge runs on this Mac and shows it in the person's own Telegram chat. Off until they turn it on.
enum Phone {
    static var env: [String: String] { ProcessInfo.processInfo.environment }
    static var token: String? {
        let run = env["AB_RUN_DIR"] ?? (env["AGENTBRIDGE_HOME"] ?? NSHomeDirectory() + "/.agentbridge") + "/run"
        let t = (try? String(contentsOfFile: run + "/hook_token", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines); return t?.isEmpty == false ? t : nil
    }
    static let wait = 300.0
    /// True: Allow. False: Deny. Nil: no answer from there (off, offline, too late, or answered on the Mac), so the Mac's own question stands.
    static func ask(_ what: String, app: String, typed: String, said: String) async -> Bool? {
        var i = ["app": app, "do": what, "you said": String(said.prefix(300))]; if !typed.isEmpty { i["it typed"] = String(typed.prefix(600)) }
        // Cut off (answered on the Mac): AgentBridge closes the question on the phone.
        let m = await post("hook", ["session": "mac", "event": "PermissionRequest", "payload": ["tool_name": "MacApp", "tool_input": i]], wait).1
        switch m["decision"] as? String { case "allow": return true; case "deny": return false; default: return nil }
    }
    private static func post(_ path: String, _ body: [String: Any], _ secs: Double) async -> (Int, [String: Any]) {
        guard let token, let url = URL(string: "http://127.0.0.1:\(env["AB_HOOK_PORT"] ?? "8788")/\(path)") else { return (0, [:]) }
        var r = URLRequest(url: url, timeoutInterval: secs); r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.setValue(token, forHTTPHeaderField: "X-AB-Hook")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        let c = URLSessionConfiguration.ephemeral; c.connectionProxyDictionary = [:]; c.timeoutIntervalForRequest = secs; let s = URLSession(configuration: c); defer { s.invalidateAndCancel() }
        guard let (d, a) = try? await s.data(for: r), let h = a as? HTTPURLResponse else { return (0, [:]) }
        return (h.statusCode, h.statusCode == 200 ? (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:] : [:])
    }

    // ---- /mac: work that was sent from the phone. AgentBridge checked who sent it, and the PIN.
    enum News { case nothing, job(id: String, text: String), stop(String), tooOld, away }
    /// Asks AgentBridge for work, and waits there up to 20 seconds. No port is opened for it.
    static func next(running: String?) async -> News {
        let (code, m) = await post("mac/next", running.map { ["running": $0] } ?? [:], 40)
        if code == 404 || code == 405 { return .tooOld }; if code != 200 { return .away }
        if let s = m["stop"] as? String { return .stop(s) }
        if let j = m["job"] as? [String: Any], let i = j["id"] as? String, let t = j["text"] as? String { return .job(id: i, text: t) }; return .nothing
    }
    static func done(_ id: String, _ text: String, _ jpeg: Data?) async {
        var b: [String: Any] = ["id": id, "text": text]; if let jpeg { b["picture"] = jpeg.base64EncodedString() }
        for _ in 0..<3 { if await post("mac/done", b, 30).0 == 200 { return }; try? await Task.sleep(for: .seconds(2)) }
    }
}
