import AppKit
import Security

/// New versions, from this project's GitHub releases. Vanilla looks once a day (that can be turned off), says so, and changes nothing until the person clicks.
enum Update {
    struct Found: Equatable { let version: String, zip: URL }
    enum Bad: Error, CustomStringConvertible {
        case offline, damaged, stranger, notNewer, place(String)
        var description: String { switch self {
            case .offline: return "I couldn't reach GitHub. Nothing was changed."
            case .damaged: return "The download is damaged. Nothing was changed."
            case .stranger: return "That download isn't signed by Vanilla's maker, so I didn't install it."
            case .notNewer: return "That download isn't a newer Vanilla. Nothing was changed."
            case .place(let p): return "I can't replace myself in \(p). Use the install command on the website instead." } }
    }
    /// The certificate every release is signed with. A build of your own can move to a release too.
    static let leaf = "6de199dd07c0c3df7162e3fa0eec448d3553f930"
    #if UPDATETEST
    static let feed = URL(string: "http://127.0.0.1:18931/latest")!, from = "http://127.0.0.1:18931/"
    #else
    static let feed = URL(string: "https://api.github.com/repos/rampellisaieshwar/vanilla/releases/latest")!, from = "https://github.com/rampellisaieshwar/vanilla/releases/download/"
    #endif
    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    static func numbers(_ v: String) -> [Int]? { let p = v.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }; return p.count == 3 && p.allSatisfy { $0 != nil && $0! >= 0 } ? p.map { $0! } : nil }
    static func newer(_ a: String, than b: String) -> Bool { guard let x = numbers(a), let y = numbers(b) else { return false }; return y.lexicographicallyPrecedes(x) }
    /// GitHub's answer. Nil: nothing newer, or nothing that can be used.
    static func read(_ d: Data, current: String) -> Found? {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let tag = j["tag_name"] as? String, tag.hasPrefix("v"), j["draft"] as? Bool != true, j["prerelease"] as? Bool != true else { return nil }
        let v = String(tag.dropFirst()); guard newer(v, than: current) else { return nil }
        let zip = (j["assets"] as? [[String: Any]])?.first { $0["name"] as? String == "Vanilla.zip" }?["browser_download_url"] as? String
        guard let zip, zip.hasPrefix(from), let u = URL(string: zip) else { return nil }; return Found(version: v, zip: u)
    }
    private static var web: URLSession { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 30; c.timeoutIntervalForResource = 600; return URLSession(configuration: c) }
    static func look() async throws -> Found? {
        var r = URLRequest(url: feed); r.setValue("Vanilla", forHTTPHeaderField: "User-Agent"); r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (d, a) = try? await web.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200 else { throw Bad.offline }
        return read(d, current: current)
    }
    /// Downloads it into a folder of its own, and gives it back only if it is really ours, whole and newer.
    static func fetch(_ f: Found) async throws -> URL {
        guard let (tmp, a) = try? await web.download(from: f.zip), (a as? HTTPURLResponse)?.statusCode == 200 else { throw Bad.offline }
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("vanilla-update-" + UUID().uuidString); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            let z = d.appendingPathComponent("Vanilla.zip"); try FileManager.default.moveItem(at: tmp, to: z)
            guard await run("/usr/bin/ditto", ["-x", "-k", z.path, d.path]) == 0 else { throw Bad.damaged }
            let app = d.appendingPathComponent("Vanilla.app"); guard FileManager.default.fileExists(atPath: app.path) else { throw Bad.damaged }
            try check(app, version: f.version, id: Bundle.main.bundleIdentifier ?? ""); return app
        } catch { try? FileManager.default.removeItem(at: d); throw error }
    }
    static func check(_ app: URL, version: String, id: String, current: String = Update.current) throws {
        var c: SecStaticCode?, r: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &c) == errSecSuccess, let c, SecRequirementCreateWithString("identifier \"\(id)\" and certificate leaf = H\"\(leaf)\"" as CFString, [], &r) == errSecSuccess, let r else { throw Bad.damaged }
        let how = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(c, how, nil) == errSecSuccess else { throw Bad.damaged }
        guard SecStaticCodeCheckValidity(c, how, r) == errSecSuccess else { throw Bad.stranger }
        // The version it says inside its signature, not the one the web page says: an old release can't come back as a new one.
        let v = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
        guard let v, v == version, newer(v, than: current) else { throw Bad.notNewer }
    }
    /// The new one takes the old one's place in one step; if that fails, the old one is still there.
    static func swap(_ new: URL, for old: URL) throws {
        let folder = old.deletingLastPathComponent(); guard !old.path.contains("/AppTranslocation/"), FileManager.default.isWritableFile(atPath: folder.path) else { throw Bad.place(folder.path) }
        do { _ = try FileManager.default.replaceItemAt(old, withItemAt: new) } catch { throw Bad.place(folder.path) }
        try? FileManager.default.removeItem(at: new.deletingLastPathComponent())
    }
    /// Opens the new one as soon as this one has gone.
    @MainActor static func reopen(_ app: URL) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", "for i in $(seq 100); do kill -0 \"$1\" 2>/dev/null || break; sleep 0.2; done; exec /usr/bin/open \"$2\"", "sh", String(getpid()), app.path]
        try? p.run(); NSApp.terminate(nil)
    }
    private static func run(_ exe: String, _ args: [String]) async -> Int32 {
        await withCheckedContinuation { c in let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args; p.standardError = FileHandle.nullDevice; p.terminationHandler = { c.resume(returning: $0.terminationStatus) }; do { try p.run() } catch { p.terminationHandler = nil; c.resume(returning: -1) } }
    }
}
