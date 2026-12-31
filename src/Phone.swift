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
        guard let token, let url = URL(string: "http://127.0.0.1:\(env["AB_HOOK_PORT"] ?? "8788")/hook") else { return nil }
        var i = ["app": app, "do": what, "you said": String(said.prefix(300))]; if !typed.isEmpty { i["it typed"] = String(typed.prefix(600)) }
        var r = URLRequest(url: url, timeoutInterval: wait); r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.setValue(token, forHTTPHeaderField: "X-AB-Hook")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["session": "glider", "event": "PermissionRequest", "payload": ["tool_name": "Glider", "tool_input": i]], options: .sortedKeys)
        let c = URLSessionConfiguration.ephemeral; c.connectionProxyDictionary = [:]; c.timeoutIntervalForRequest = wait; let s = URLSession(configuration: c); defer { s.invalidateAndCancel() }      // cut off: AgentBridge closes the question on the phone
        guard let (d, a) = try? await s.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200, let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        switch m["decision"] as? String { case "allow": return true; case "deny": return false; default: return nil }
    }
}
