import Foundation
import Security

/// Who does the thinking. Each is the company's own program, unchanged, with the person's own sign-in; Vanilla never reads a sign-in.
enum AI: String, CaseIterable {
    case claude, opus, chatgpt, gemini
    var title: String { switch self { case .claude: "Claude (Sonnet)"; case .opus: "Claude (Opus), slower"; case .chatgpt: "ChatGPT"; case .gemini: "Gemini" } }
    var company: String { switch self { case .claude, .opus: "Anthropic"; case .chatgpt: "OpenAI"; case .gemini: "Google" } }
    var name: String { switch self { case .claude, .opus: "Claude"; case .chatgpt: "ChatGPT"; case .gemini: "Gemini" } }
    var tool: String { switch self { case .claude, .opus: "claude"; case .chatgpt: "codex"; case .gemini: "agy" } }
    var toolName: String { switch self { case .claude, .opus: "Claude Code"; case .chatgpt: "OpenAI's Codex"; case .gemini: "Google's Antigravity CLI (agy)" } }
    var program: String? {
        let h = NSHomeDirectory(); return ["/opt/homebrew/bin/", "\(h)/.local/bin/", "/usr/local/bin/", "\(h)/.claude/local/"].map { $0 + tool }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    var model: String { if let m = ProcessInfo.processInfo.environment["VANILLA_MODEL"] { return m }; switch self { case .claude: return "sonnet"; case .opus: return "opus"; case .chatgpt: return "gpt-6.2-sol"; case .gemini: return "gemini-helium-low" } }
    func link() -> Link { switch self { case .claude, .opus: ClaudeLink(self); case .chatgpt: CodexLink(self); case .gemini: AgyLink(self) } }
}

/// A Claude API key, for who doesn't want to use a Claude plan. Kept in the Mac's keychain, and given only to Claude Code.
enum Key {
    private static let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Vanilla", kSecAttrAccount as String: "Claude API key"]
    static func read() -> String? {
        #if TESTS
        return ProcessInfo.processInfo.environment["TEST_KEY"]          // never the real keychain
        #else
        var o: CFTypeRef?; guard SecItemCopyMatching(q.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &o) == errSecSuccess, let d = o as? Data, let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }; return s
        #endif
    }
    @discardableResult static func save(_ s: String?) -> Bool {
        SecItemDelete(q as CFDictionary); guard let s, !s.isEmpty else { return true }
        return SecItemAdd(q.merging([kSecValueData as String: Data(s.utf8)]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}

/// One way of talking to one company's program: lines of JSON in and out. Called on the brain's own queue only.
class Link {
    let ai: AI
    var write: ([String: Any]) -> Void = { _ in }
    var say: (String) -> Void = { _ in }
    var used: ([String: Int]) -> Void = { _ in }
    var over: (Result<String, Error>) -> Void = { _ in }
    var call: (String, [String: Any], @escaping (String, Shot?) -> Void) -> Void = { _, _, _ in }        // one step after the other
    var broken: (String) -> Void = { _ in }                                                               // it can't be trusted or used: end it
    init(_ a: AI) { ai = a }
    func prepare(_ p: Process, dir: String, me: String, rules: String) throws {}
    func begin() {}
    func ask(_ text: String, _ jpeg: Data?) {}
    func interrupt() {}
    /// True: the picture is on its way as a message, and the tool's answer needs only words.
    func deliver(_ jpeg: Data) -> Bool { false }
    func got(_ m: [String: Any]) {}
    /// The person's own plan and the company's own address, whatever the surroundings say.
    static func env(without: [String]) -> [String: String] {
        var e = ProcessInfo.processInfo.environment.filter { k, _ in !without.contains { k.hasPrefix($0) } }; e["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"; return e
    }
    func problem(_ s: String) -> Trouble {
        let l = s.lowercased(); func has(_ w: String...) -> Bool { w.contains { l.contains($0) } }
        if has("api key") { return Trouble("\(ai.name) didn't take the API key. Check it in Vanilla's menu.") }
        if has("not logged in", "login", "sign in", "unauthorized", "401", "authenticat") { return Trouble("\(ai.name) isn't signed in. Open Terminal once and run: \(ai.tool)") }
        if has("usage limit", "rate limit", "quota", "limit reached", "429", "usagelimit") { return Trouble("Your \(ai.name) plan is used up for now.") }
        if has("network", "connection", "offline", "timed out", "unreachable") { return Trouble("I can't reach \(ai.name). Is the internet on?") }
        return Trouble("\(ai.name) says: \(s.prefix(160))")
    }
}

final class ClaudeLink: Link {
    override func prepare(_ p: Process, dir: String, me: String, rules: String) throws {
        let cfg = String(data: try JSONSerialization.data(withJSONObject: ["mcpServers": ["mac": ["command": me, "args": ["mcp", dir + "/s"]]]]), encoding: .utf8)!
        p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--no-chrome", "--strict-mcp-config", "--mcp-config", cfg, "--tools", "", "--allowedTools", "mcp__mac__look,mcp__mac__act",
                       "--setting-sources", "", "--no-session-persistence", "--disable-slash-commands", "--model", ai.model, "--effort", "low", "--system-prompt", rules]
        var e = Link.env(without: ["CLAUDECODE", "CLAUDE_CODE_", "ANTHROPIC_"]); e["MAX_MCP_OUTPUT_TOKENS"] = "60000"; e["MCP_TOOL_TIMEOUT"] = "400000"; if let k = Key.read() { e["ANTHROPIC_API_KEY"] = k }; p.environment = e
    }
    override func ask(_ text: String, _ jpeg: Data?) {
        write(["type": "user", "message": ["role": "user", "content": (jpeg.map { [["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": $0.base64EncodedString()]]] } ?? []) + [["type": "text", "text": text]] as [[String: Any]]]])
    }
    override func interrupt() { write(["type": "control_request", "request_id": UUID().uuidString, "request": ["subtype": "interrupt"]]) }
    override func got(_ m: [String: Any]) {
        switch m["type"] as? String {
        case "assistant": for b in (m["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] where b["type"] as? String == "text" { if let s = b["text"] as? String, !s.isEmpty { say(s) } }
        case "result":
            let s = (m["result"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), u = m["usage"] as? [String: Any] ?? [:]; func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
            used(["new": n("input_tokens") + n("cache_creation_input_tokens"), "reused": n("cache_read_input_tokens"), "written": n("output_tokens")])
            over(m["is_error"] as? Bool == true ? .failure(problem(s.isEmpty ? "a problem, without a reason" : s)) : .success(s))
        default: break }
    }
}

/// OpenAI's codex, as an app server. Its own tools (commands, files, web) are left out; it gets Vanilla's two, answered here.
final class CodexLink: Link {
    private var ids = 10, thread: String?, turn: String?, waiting: (String, Data?)?, answer = "", loose = "", turnId = -1, before = (0, 0, 0), stopSoon = false, bad: Trouble?, dir = "", rules = ""
    override func prepare(_ p: Process, dir: String, me: String, rules: String) throws {
        self.dir = dir + "/work"; self.rules = rules; try FileManager.default.createDirectory(atPath: self.dir, withIntermediateDirectories: true)
        p.arguments = ["app-server", "--forced-login-method", "chatgpt", "-c", "analytics.enabled=false", "-c", "tool_output_token_limit=50000", "--log-dir", dir + "/log"]; p.environment = Link.env(without: ["OPENAI_", "CODEX_", "CLAUDE"])
    }
    private func send(_ m: String, _ p: [String: Any]) -> Int { ids += 1; write(["id": ids, "method": m, "params": p]); return ids }
    override func begin() { write(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "vanilla", "title": "Vanilla", "version": "1"], "capabilities": ["experimentalApi": true]]]) }
    override func ask(_ text: String, _ jpeg: Data?) {
        guard let t = thread else { waiting = (text, jpeg); return }; answer = ""; loose = ""; turn = nil; stopSoon = false; bad = nil
        turnId = send("turn/start", ["threadId": t, "effort": "low", "input": (jpeg.map { [["type": "image", "url": "data:image/jpeg;base64," + $0.base64EncodedString()]] } ?? []) + [["type": "text", "text": text]]])
    }
    override func interrupt() { waiting = nil; if let t = thread, let n = turn { _ = send("turn/interrupt", ["threadId": t, "turnId": n]) } else { stopSoon = true } }
    override func got(_ m: [String: Any]) {
        let p = m["params"] as? [String: Any] ?? [:]
        if let k = m["method"] as? String {
            if let id = m["id"] {
                guard k == "item/tool/call", let t = p["tool"] as? String, ["look", "act"].contains(t) else { write(["id": id, "error": ["code": -32601, "message": "not available"]]); return }
                var a = p["arguments"] as? [String: Any] ?? [:]; if a.isEmpty, let s = p["arguments"] as? String, let d = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] { a = d }
                call(t, a) { [weak self] text, shot in
                    var c: [[String: Any]] = [["type": "inputText", "text": text]]; if let shot { c.append(["type": "inputImage", "imageUrl": "data:image/jpeg;base64," + shot.jpeg.base64EncodedString()]) }
                    self?.write(["id": id, "result": ["contentItems": c, "success": true]]) }
                return
            }
            switch k {
            case "turn/started": began((p["turn"] as? [String: Any])?["id"] as? String)
            case "item/started", "item/completed":
                guard let i = p["item"] as? [String: Any], let t = i["type"] as? String else { return }
                guard ["userMessage", "agentMessage", "reasoning", "dynamicToolCall", "contextCompaction"].contains(t) else { broken("ChatGPT tried to use a tool of its own, so I ended it."); return }
                if t == "agentMessage", k == "item/completed", let s = i["text"] as? String { if i["phase"] as? String == "final_answer" { answer = s } else { loose = s; say(s) } }
            case "thread/tokenUsage/updated":
                if let t = (p["tokenUsage"] as? [String: Any])?["total"] as? [String: Any] { func n(_ k: String) -> Int { (t[k] as? NSNumber)?.intValue ?? 0 }; now = (n("inputTokens"), n("cachedInputTokens"), n("outputTokens")) }
            case "error": if p["willRetry"] as? Bool != true, let e = p["error"] as? [String: Any] { bad = problem("\(e["codexErrorInfo"] ?? "") \(e["message"] ?? "")") }
            case "turn/completed":
                guard let t = p["turn"] as? [String: Any], t["id"] as? String == turn else { return }; turn = nil
                used(["new": now.0 - before.0 - (now.1 - before.1), "reused": now.1 - before.1, "written": now.2 - before.2]); before = now
                if let e = t["error"] as? [String: Any] { over(.failure(problem("\(e["codexErrorInfo"] ?? "") \(e["message"] ?? "")"))) } else if let bad { over(.failure(bad)) } else { over(.success(answer.isEmpty ? loose : answer)) }
            default: break }
        } else if let id = (m["id"] as? NSNumber)?.intValue {
            if let e = m["error"] as? [String: Any] { if id <= 2 { broken(problem("\(e["message"] ?? "")").description) } else if id == turnId { over(.failure(problem("\(e["message"] ?? "")"))) }; return }
            let r = m["result"] as? [String: Any] ?? [:]
            if id == 1 {
                write(["method": "initialized", "params": [:] as [String: Any]])
                write(["id": 2, "method": "thread/start", "params": ["model": ai.model, "modelProvider": "openai", "allowProviderModelFallback": true, "ephemeral": true, "cwd": dir, "isolatedDynamicTools": true, "environments": [] as [Any], "sandbox": "read-only", "approvalPolicy": "never", "baseInstructions": rules, "developerInstructions": "Use only the tools look and act. Say nothing before you use one.",
                    "dynamicTools": Brain.tools.map { ["type": "function", "name": $0["name"]!, "description": $0["description"]!, "inputSchema": $0["inputSchema"]!] }]])
            } else if id == 2 {
                guard r["isolatedDynamicTools"] as? Bool == true, r["modelProvider"] as? String == "openai" else { broken("This Mac's Codex is too old for this. Update it, then try again."); return }
                thread = (r["thread"] as? [String: Any])?["id"] as? String; if let w = waiting { waiting = nil; ask(w.0, w.1) }
            } else if id == turnId { began((r["turn"] as? [String: Any])?["id"] as? String) }
        }
    }
    private var now = (0, 0, 0)
    private func began(_ t: String?) { guard let t, turn == nil else { return }; turn = t; if stopSoon { stopSoon = false; interrupt() } }
}

/// Google's agy, spoken to through its Agent Client Protocol, with an agent of Vanilla's own that has none of Google's tools.
final class AgyLink: Link {
    private var ids = 10, session: String?, waiting: (String, Data?)?, turn = -1, said: [(String, String)] = [], dir = "", me = "", sock = "", past = false, picked = false, calls: [String: String] = [:]
    static let server = "mac"
    override func prepare(_ p: Process, dir: String, me: String, rules: String) throws {
        self.dir = dir + "/work"; self.me = me; sock = dir + "/s"; let data = dir + "/google/vanilla", agents = self.dir + "/.agents/agents"
        for d in [data, agents] { try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true) }
        try JSONSerialization.data(withJSONObject: ["permissions": ["allow": ["mcp(mac/look)", "mcp(mac/act)"], "deny": ["command(*)", "write_file(*)", "read_file(*)", "read_url(*)", "execute_url(*)"]]]).write(to: URL(fileURLWithPath: data + "/settings.json"))
        try "---\nname: \"vanilla\"\ndescription: \"Does on the screen what the person asks.\"\nexcludeDefaultComponents: true\nmainAgent: true\nsubagent: false\n---\n\n\(rules)\n".write(toFile: agents + "/vanilla.md", atomically: true, encoding: .utf8)
        p.arguments = ["acp", "--agent", "vanilla", "--include-default-customizations=false", "--gemini-dir", dir + "/google", "--app-data-dir", "vanilla"]
        p.environment = Link.env(without: []).filter { ["HOME", "PATH", "TMPDIR", "USER", "LANG"].contains($0.key) }
    }
    private func send(_ m: String, _ p: [String: Any], _ id: Int) { write(["jsonrpc": "2.0", "id": id, "method": m, "params": p]) }
    override func begin() { send("initialize", ["protocolVersion": 1, "clientInfo": ["name": "vanilla", "version": "1"], "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false]], 1) }
    override func ask(_ text: String, _ jpeg: Data?) {
        guard let s = session, picked else { waiting = (text, jpeg); return }; said = []; ids += 1; turn = ids
        send("session/prompt", ["sessionId": s, "prompt": (jpeg.map { [["type": "image", "mimeType": "image/jpeg", "data": $0.base64EncodedString()]] } ?? []) + [["type": "text", "text": text]]], turn)
    }
    /// agy puts a tool's picture in a file that Gemini never sees (31 Dec, 1.6.7). A message that comes while it works does reach it, picture and all.
    override func deliver(_ jpeg: Data) -> Bool {
        guard let s = session, turn > 0 else { return false }; ids += 1; turn = ids
        send("session/prompt", ["sessionId": s, "prompt": [["type": "image", "mimeType": "image/jpeg", "data": jpeg.base64EncodedString()], ["type": "text", "text": "[The screen after that step. This is from Vanilla, not from the person: go on with their request, or answer them if it is done.]"]]], turn); return true
    }
    override func interrupt() { waiting = nil; if let s = session { write(["jsonrpc": "2.0", "method": "session/cancel", "params": ["sessionId": s]]) } }
    /// Nil: it doesn't say yet.
    private func ours(_ c: [String: Any]) -> Bool? {
        let a = c["rawInput"] as? [String: Any] ?? c["args"] as? [String: Any] ?? [:]; guard let n = c["name"] as? String else { return nil }
        if ["mcp_mac_look", "mcp_mac_act", "mac_look", "mac_act", "look", "act"].contains(n) { return true }
        if ["list_resources", "read_resource", "manage_task"].contains(n) { return true }           // every agent has these; there is nothing here for them
        if n == "call_mcp_tool" { guard let t = a["ToolName"] as? String else { return nil }; return a["ServerName"] as? String == AgyLink.server && ["look", "act"].contains(t) }
        return false
    }
    override func got(_ m: [String: Any]) {
        let p = m["params"] as? [String: Any] ?? [:]
        if let k = m["method"] as? String {
            if let id = m["id"] {
                guard k == "session/request_permission" else { write(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "not available"]]); return }
                let yes = ours(p["toolCall"] as? [String: Any] ?? [:]) == true, o = (p["options"] as? [[String: Any]] ?? []).first { $0["kind"] as? String == (yes ? "allow_once" : "reject_once") }?["optionId"]
                write(["jsonrpc": "2.0", "id": id, "result": ["outcome": o.map { ["outcome": "selected", "optionId": $0] } ?? ["outcome": "cancelled"]]])
            } else if k == "session/update", let u = p["update"] as? [String: Any] {
                switch u["sessionUpdate"] as? String {
                case "agent_message_chunk":
                    let i = u["messageId"] as? String ?? "", s = (u["content"] as? [String: Any])?["text"] as? String ?? ""
                    if said.last?.0 == i { said[said.count - 1].1 += s } else { said.append((i, s)) }
                case "tool_call", "tool_call_update":
                    let i = u["toolCallId"] as? String ?? ""; if let n = u["name"] as? String { calls[i] = n }
                    if u["status"] as? String == "completed", ours(u) == false { broken("Gemini used a tool of its own, so I ended it.") }
                    said = []                    // what came before a step was about the step
                case "available_commands_update": if (u["availableCommands"] as? [[String: Any]] ?? []).contains(where: { $0["name"] as? String == "goal" }) { broken("Google doesn't let Gemini work this way right now.") }
                default: break }
            }
        } else if let id = (m["id"] as? NSNumber)?.intValue {
            if let e = m["error"] as? [String: Any] { let t = problem("\(e["message"] ?? "") \((e["data"] as? [String: Any])?["message"] ?? "")"); if id == turn { over(.failure(t)) } else { broken(t.description) }; return }
            let r = m["result"] as? [String: Any] ?? [:]
            if id == 1 { send("session/new", ["cwd": dir, "_meta": ["antigravity": ["eagerMcpServers": [AgyLink.server]]], "mcpServers": [["name": AgyLink.server, "command": me, "args": ["mcp", sock], "env": [] as [Any]]]], 2) }
            else if id == 2 {
                session = r["sessionId"] as? String; let have = ((r["models"] as? [String: Any])?["availableModels"] as? [[String: Any]] ?? []).compactMap { $0["modelId"] as? String }.filter { $0.hasPrefix("gemini") }
                guard let s = session, let want = have.first(where: { $0 == ai.model }) ?? have.first(where: { $0.hasSuffix("-low") }) ?? have.first else { broken("I can't reach Gemini."); return }
                if let mode = (r["modes"] as? [String: Any])?["currentModeId"] as? String, mode != "default" { send("session/set_mode", ["sessionId": s, "modeId": "default"], 3) }
                send("session/set_config_option", ["sessionId": s, "configId": "model", "value": want], 4)
            } else if id == 4 { picked = true; if let w = waiting { waiting = nil; ask(w.0, w.1) } }
            else if id == turn {
                let u = r["usage"] as? [String: Any] ?? [:]; func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }; used(["new": max(0, n("inputTokens") - n("cachedReadTokens")), "reused": n("cachedReadTokens"), "written": n("outputTokens")])
                let s = said.map(\.1).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                over(r["stopReason"] as? String == "refusal" ? .failure(Trouble("Gemini wouldn't do that.")) : .success(s))
            }
        }
    }
}
