import AppKit
import IOKit.pwr_mgt
import AVFoundation
import Carbon
import ScreenCaptureKit
import SwiftUI

enum Mode: String { case off = "Off", listening = "Listening", working = "Working", asking = "Needs your OK", speaking = "Speaking" }

@MainActor final class Vanilla: NSObject, ObservableObject, NSApplicationDelegate, NSMenuDelegate {
    @Published var mode = Mode.off
    @Published var you = ""
    @Published var it = ""
    @Published var now = ""
    @Published var missed = ""
    @Published var question = ""
    @Published var level: Float = 0
    @Published var next: [String] = []
    @Published var setup = false
    @Published var mic = false
    @Published var see = false
    @Published var control = false
    @Published var claude = false
    @Published var words = false
    @Published var loading = false
    @Published var hasKey = Key.read() != nil
    let mac = Mac(), ears = Ears(), mouth = Mouth(); lazy var brain = Brain(mac)
    var panel: NSPanel!, item: NSStatusItem!, hot: EventHotKeyRef?, reply: ((Bool) -> Void)?, lastTalk = Date(), clock: Timer?, hide: DispatchWorkItem?, round = 0, talking = Date.distantPast, asked = Date(), aimed: CGPoint?, pinned = false, moving = false, top: CGPoint?, log: Log!
    let store = UserDefaults.standard
    var found: Update.Found?, updating = false
    var asking: UUID?
    // ---- work from the phone: /mac in Telegram, through AgentBridge
    var remote: String?, worker: Task<Void, Never>?
    var takes: Bool { store.bool(forKey: "takes") && Phone.token != nil }
    func watchPhone() {
        worker?.cancel(); worker = nil; guard takes else { return }
        worker = Task { [weak self] in while !Task.isCancelled { guard let self else { return }
            switch await Phone.next(running: self.remote) {
            case .job(let id, let text): self.work(id, text)
            case .stop(let id): if id == self.remote { self.end("Stopped from your phone.") }; try? await Task.sleep(for: .milliseconds(300))
            case .tooOld: if self.mode == .off { self.it = "/mac needs AgentBridge 0.4.15 or newer. Update it with: agb update"; self.fade(6) }; try? await Task.sleep(for: .seconds(300))
            case .away: try? await Task.sleep(for: .seconds(5))
            case .nothing: break }
        } }
    }
    static var locked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }
    /// No microphone and no voice: the person is somewhere else. Its questions go to the phone, and the keys here stop it.
    func work(_ id: String, _ text: String) {
        func no(_ s: String) { log.add(["event": "phone_job", "refused": true]); Task { await Phone.done(id, s, nil) } }
        refresh(); guard see, control, claude else { return no("I can't: a permission or the AI's program is missing on the Mac. Open me there.") }
        guard !Vanilla.locked else { return no("The Mac is locked, so I can't see or do anything. Nothing was done.") }
        guard mode == .off, !setup else { return no("Somebody is using me at the Mac right now. Nothing was done.") }
        var a = IOPMAssertionID(0); IOPMAssertionDeclareUserActivity("Work from the phone" as CFString, kIOPMUserActiveLocal, &a)          // wakes the display
        round += 1; let me = round; remote = id; you = "From your phone: " + text; it = ""; question = ""; next = []; pinned = false; aimed = nil; now = "Starting"; mode = .working; asked = Date(); show(); draw(); log.add(["event": "phone_job"])
        Task {
            brain.stop(); await brain.idle(); var out = "Stopped at the Mac.", shot: Data?
            if me == round { do { out = try await brain.request(text); if brain.looked, let i = mac.last { shot = jpeg(i) } } catch is CancellationError { out = "Stopped." } catch { out = "\(error)" } }
            if me == round { round += 1; remote = nil; mode = .off; aimed = nil; it = out; draw(); fade(6) } else if remote == id { remote = nil }
            await Phone.done(id, out, shot)
        }
    }
    var phone: Bool { store.bool(forKey: "phone") && Phone.token != nil }
    let started = Date()
    var again = Date.distantPast, opening = false, byVoice = false
    var aloud: Bool { store.object(forKey: "aloud") as? Bool ?? true }

    func applicationDidFinishLaunching(_ n: Notification) {
        // Keep relay processes invisible. Only the interactive app has a Dock icon and app menu.
        let bar = NSMenu(), appMenu = NSMenu(title: "Vanilla")
        appMenu.delegate = self
        bar.addItem(withTitle: "Vanilla", action: nil, keyEquivalent: "").submenu = appMenu
        NSApp.mainMenu = bar
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); let m = NSMenu(); m.delegate = self; item.menu = m
        panel = NSPanel(contentRect: .init(x: 0, y: 0, width: 340, height: 120), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.isMovableByWindowBackground = true; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let h = NSHostingController(rootView: Card(g: self)); h.sizingOptions = .preferredContentSize; panel.contentViewController = h
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.resized() } }
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in MainActor.assumeIsolated { guard let self, !self.moving, NSEvent.pressedMouseButtons != 0 else { return }; self.pinned = true; self.top = CGPoint(x: self.panel.frame.midX, y: self.panel.frame.maxY) } }      // dragged by the person: it stays there
        brain.ai = AI(rawValue: store.string(forKey: "ai") ?? "") ?? AI.allCases.first { $0.program != nil } ?? .claude
        brain.doing = { [weak self] s in DispatchQueue.main.async { if self?.mode == .working { self?.now = s } } }
        brain.ask = { [weak self] w in await self?.approve(w) ?? false }
        let l = Log(); log = l; brain.log = { l.add($0) }; ears.slow = store.bool(forKey: "slow")
        brain.hold = { [weak self] in for _ in 0..<80 { guard await self?.isTalking == true else { return }; try? await Task.sleep(for: .milliseconds(100)) } }
        mac.ownPanel = { [weak self] in onMain { self?.panelFrame() ?? .zero } }
        mac.aim = { [weak self] p in onMain { self?.aimed = self?.flip(p); self?.place() } }
        watchPhone(); ears.hints = ["Telegram", "WhatsApp", "pinned tab"] + Mac.apps().keys.map(\.capitalized).filter { $0.count < 25 }.prefix(80)
        ears.heard = { [weak self] s in DispatchQueue.main.async { self?.hears(s) } }
        ears.said = { [weak self] s in DispatchQueue.main.async { self?.said(s) } }
        ears.level = { [weak self] l in DispatchQueue.main.async { self?.level = l } }
        ears.failed = { [weak self] s in DispatchQueue.main.async { guard let self else { return }; if self.mode == .off { self.ears.stop(); self.again = Date() + 30 } else { self.end(s) } } }
        ears.woke = { [weak self] in DispatchQueue.main.async { self?.woke() } }
        menuNeedsUpdate(appMenu)
        hotkey(); refresh(); draw()
        if keepShortcut { startShortcutHelper() }
        Task {
            words = await Ears.ready()
            refresh()
            if !ok { setup = true; show() }
            else if CommandLine.arguments.contains("--listen") { setup = false; begin() }
            else { greet() }
        }
        #if UPDATETEST
        Task { try? await Task.sleep(for: .seconds(2)); setup = false; words = true; found = try? await Update.look(); print("found", found?.version ?? "nothing"); updateNow(); try? await Task.sleep(for: .seconds(6)); try? it.write(toFile: "/tmp/vanilla-update-test.txt", atomically: true, encoding: .utf8); NSApp.terminate(nil) }
        #endif
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    }
    func applicationWillTerminate(_ n: Notification) {
        if let hot { UnregisterEventHotKey(hot) }
        if updating { stopShortcutHelper() }
        ears.stop(); mouth.hush(); brain.quit()
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool {
        if s.isHidden { s.unhide(nil) }
        if mode == .off { begin() } else { show() }
        return false
    }
    var ok: Bool { mic && see && control && claude && words }
    func refresh() { mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized; see = Mac.canSee(); control = Mac.canControl(); claude = brain.ai.program != nil }
    func tick() {
        if setup, panel.isVisible, NSEvent.pressedMouseButtons == 0 { place() }
        if setup { refresh(); if ok { setup = false; it = "Ready. \(how) and talk."; fade(8) } }
        if mode != .off, mode != .asking { place() }
        wait4()
        if looks, !updating, started.timeIntervalSinceNow < -20, Date().timeIntervalSince(store.object(forKey: "looked") as? Date ?? .distantPast) > 86400 { lookForNew() }
        if mode == .listening, Date().timeIntervalSince(lastTalk) > 45 { end("Stopped listening. \(how) to start again.") }
    }

    // ---- new versions
    var looks: Bool { store.object(forKey: "looks") as? Bool ?? true }
    var idle: Bool { mode == .off && !setup && remote == nil }
    func lookForNew(asked: Bool = false) {
        guard !updating else { return }; store.set(Date(), forKey: "looked"); if asked { it = "Looking for a new version."; fade(20) }
        Task {
            do { found = try await Update.look()
                if let f = found { if asked || (idle && store.string(forKey: "told") != f.version) { store.set(f.version, forKey: "told"); it = "Vanilla \(f.version) is out. To get it, choose “Update to \(f.version)” in my menu."; fade(10) } }
                else if asked { it = "You have the newest Vanilla, \(Update.current)."; fade(5) }
            } catch { if asked { it = "\(error)"; fade(7) } }
        }
    }
    @objc func lookNow() { if mode != .off { end("Stopped.") }; lookForNew(asked: true) }
    @objc func flipLooks() { store.set(!looks, forKey: "looks") }
    @objc func updateNow() {
        guard let f = found, !updating else { return }; if mode != .off { end("Stopped.") }; updating = true; it = "Getting Vanilla \(f.version)…"; fade(600)
        Task {
            do { let new = try await Update.fetch(f), me = Bundle.main.bundleURL
                // Somebody started to use it meanwhile: not under their hands.
                while !idle { try await Task.sleep(for: .seconds(1)) }
                try Update.swap(new, for: me); log.add(["event": "updated", "to": f.version]); Update.reopen(me)
            } catch { updating = false; log.add(["event": "update_failed"]); it = "\(error)"; fade(10) }
        }
    }
    /// Once, after an update.
    func greet() { let was = store.string(forKey: "ran"); store.set(Update.current, forKey: "ran"); if let was, Update.newer(Update.current, than: was), idle { it = "Updated to Vanilla \(Update.current)."; fade(6) } }

    // ---- the wake phrase: off until the person chooses one
    var wake: String { store.string(forKey: "wake") ?? "" }
    var how: String { wake.isEmpty ? "Press Control-Option-Space" : "Say “\(wake)” or press Control-Option-Space" }
    /// Every second: does the microphone wait for the phrase when it should, and only then?
    func wait4() {
        let should = !wake.isEmpty && mode == .off && !setup && mic && words && !Vanilla.locked && Date() > again
        if should, !ears.open, !opening { opening = true; ears.phrase = wake; ears.waking = true; Task { do { try await ears.start() } catch { ears.stop(); again = Date() + 30 }; opening = false } }
        else if !should, mode == .off, ears.open, ears.waking { ears.stop() }
    }
    func woke() {
        guard mode == .off else { return }; refresh(); guard ok else { ears.stop(); setup = true; show(); return }
        NSSound(named: "Pop")?.play(); log.add(["event": "woke"]); fresh(); byVoice = true
    }
    func fresh() { you = ""; it = ""; question = ""; next = []; pinned = false; aimed = nil; mode = .listening; lastTalk = Date(); show(); draw(); brain.warm() }
    @objc func pickWake(_ i: NSMenuItem) {
        var p = i.representedObject as? String ?? ""
        if p == "own" {
            let a = NSAlert(), f = NSTextField(frame: .init(x: 0, y: 0, width: 260, height: 24)); a.messageText = "Your own wake phrase"; a.informativeText = "Use one to five English words, like “Edith” or “Hey Vanilla”. A single word needs at least four letters."; f.stringValue = wake; a.accessoryView = f
            a.addButton(withTitle: "Use It"); a.addButton(withTitle: "Cancel"); a.window.initialFirstResponder = f; NSApp.activate()
            while true { guard a.runModal() == .alertFirstButtonReturn else { return }; p = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines); guard let w = Talk.badPhrase(p) else { break }; a.informativeText = w }
        }
        if mode != .off { end("Stopped.") }; ears.stop(); store.set(p, forKey: "wake"); again = .distantPast
        it = p.isEmpty ? "Wake phrase off. The microphone is on only after you press Control-Option-Space." : "Say “\(p)”. The microphone stays on for it. What you say before it stays on this Mac and isn't kept."; fade(9)
    }

    // ---- start, stop, and what was said
    func toggle() {
        switch mode {
        case .off: begin()
        case _ where remote != nil: end("Stopped.")
        case .listening: you.isEmpty ? end("Stopped.") : ears.sendNow()
        case .working: stop()
        case .asking: answer(false); stop()
        case .speaking: mouth.hush(); listen(); ears.fresh()
        }
    }
    func begin() {
        refresh(); guard ok else { setup = true; show(); return }
        setup = false; byVoice = false; fresh()
        Task { while opening { try? await Task.sleep(for: .milliseconds(50)) }; guard mode == .listening else { return }; if ears.open { ears.stop() }; ears.phrase = ""
            do { try await ears.start() } catch { end("\(error)") } }
    }
    func end(_ why: String) { round += 1; ears.quick = false; next = []; talking = .distantPast; ears.stop(); mouth.hush(); if mode == .working || mode == .asking { reply?(false); reply = nil; brain.stop() }; mode = .off; question = ""; you = ""; it = why; level = 0; draw(); fade(5) }
    func stop() { round += 1; next = []; brain.stop(); mode = .listening; it = "Stopped."; you = ""; lastTalk = Date(); talking = .distantPast; draw() }
    func listen() { round += 1; mode = .listening; you = ""; lastTalk = Date(); talking = .distantPast; draw() }

    enum Said: Equatable { case stop, end, yes, no, instead(String), request }
    nonisolated static func read(_ s: String) -> Said {
        let t = s.lowercased().replacingOccurrences(of: "’", with: "'").components(separatedBy: CharacterSet(charactersIn: ".,!?")).joined(separator: " ").split(separator: " ").joined(separator: " ")
        func has(_ p: String) -> Bool { t.range(of: "^(?:\(p))$", options: .regularExpression) != nil }
        if has("(please |okay |ok |just )*(stop|cancel|stop it|stop that|never ?mind|cancel that|wait|wait wait|hold on|one second|one moment)( stop| please| now)*") { return .stop }
        if has("(okay |ok |hey )*(that's all|that is all|that's it|goodbye|good bye|bye|bye bye|stop listening|go to sleep|mute yourself|turn off)( thanks| thank you| now)*") { return .end }
        if has("(yes|yeah|yep|yes please|go ahead|yes go ahead|do it|yes do it|allow|allow it|send it|yes send it|okay|ok|sure)") { return .yes }
        if has("(no|nope|no don't|don't|do not|no thanks|no thank you|don't do it|no stop)") { return .no }
        if let r = t.range(of: "^(no|wait|stop|actually)( no| wait| stop)* ", options: .regularExpression), t[r.upperBound...].split(separator: " ").count > 1 { return .instead(String(t[r.upperBound...])) }
        return .request
    }
    var isTalking: Bool { Date().timeIntervalSince(talking) < 3.5 }
    /// Words as they come.
    func hears(_ s: String) {
        lastTalk = Date()
        switch mode {
        case .listening: you = s
        case .working: if !Talk.isFiller(s) { talking = Date(); if brain.stepsDone == 0 { now = "Listening" } }
        case .speaking: if Talk.isPerson(s, over: it) { log.add(["event": "cut_in"]); round += 1; mouth.hush(); mode = .listening; you = s; draw() }      // talked over: it is quiet at once, and keeps what it heard
        case .asking: if s.count > 1 { missed = s }
        default: break }
    }
    func said(_ s: String) {
        if byVoice { byVoice = false; ears.full() }
        let r = Vanilla.read(s); talking = .distantPast; lastTalk = Date()
        switch mode {
        case .listening:
            if r == .end { end("Bye. \(how) to start again.") } else if r == .stop { you = "" }
            else if Talk.isFiller(s), !it.hasSuffix("?") { you = "" } else { ask(s) }
        case .working:
            if r == .stop { stop() } else if r == .end { end("Stopped.") }
            else if case .instead(let t) = r { log.add(["event": "corrected"]); ask(t) }
            else if Talk.isFiller(s) { return }
            else if brain.stepsDone == 0, Date().timeIntervalSince(asked) < 12 { log.add(["event": "joined"]); ask(Talk.join(you, s)) }      // the rest of the same request: nothing has been done yet, so it starts over with all of it
            else if Talk.plain(s).count >= 3 { next.append(s); log.add(["event": "next"]) }
        case .asking:
            if r == .end { end("Stopped. I didn't do that.") } else if let y = Talk.answer(s, asked: question) { log.add(["event": "answered_by_voice", "yes": y]); answer(y) }
            else { log.add(["event": "answer_not_clear"]); missed = s }          // shown, so it never looks as if nobody listened
        case .speaking: if case .yes = r {} else if r == .stop { mouth.hush(); listen() }
        default: break
        }
    }
    func ask(_ s: String) {
        round += 1; let me = round; you = s; it = ""; now = Talk.needsScreen(s) ? "Looking" : "Thinking"; mode = .working; asked = Date(); draw()
        Task {
            brain.stop(); await brain.idle(); guard me == round else { return }
            do { let a = try await brain.request(s); if me == round { tell(a) } }
            catch is CancellationError { if me == round { listen() } }
            catch { if me == round { tell("\(error)") } }
        }
    }
    func tell(_ s: String) {
        it = s; aimed = nil
        if !next.isEmpty { let n = next.joined(separator: " "); next = []; ask(n); return }
        guard aloud else { listen(); return }
        mode = .speaking; round += 1; let me = round; ears.fresh(); draw()
        mouth.say(s) { DispatchQueue.main.async { guard me == self.round, self.mode == .speaking else { return }; let y = self.you; self.listen(); self.ears.fresh(); self.you = y; self.fadeYou() } }
    }
    func fadeYou() { let r = round; DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if r == self.round, self.mode == .listening, Date().timeIntervalSince(self.lastTalk) > 2.5 { self.you = "" } } }
    func approve(_ w: String) async -> Bool {
        guard mode == .working else { return false }
        question = w; mode = .asking; draw(); show(); let me = round
        missed = ""; if remote == nil { ears.quick = true; ears.fresh() }; if aloud, remote == nil { mouth.say("May I? " + w.prefix(120)) {} }
        let id = UUID(); asking = id; var far: Task<Void, Never>?
        let far1 = remote != nil; if phone || far1 { let a = brain.about, app = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
            far = Task { [weak self] in let r = await Phone.ask(w, app: app, typed: a.typed, said: a.said); if let y = r ?? (far1 ? false : nil), let self, !Task.isCancelled, self.asking == id, self.mode == .asking { self.log?.add(["event": "phone", "yes": y]); self.answer(y) } } }
        defer { far?.cancel(); asking = nil }
        let r: Bool = await withCheckedContinuation { c in reply = { c.resume(returning: $0) }; DispatchQueue.main.asyncAfter(deadline: .now() + (phone || far1 ? Phone.wait : 90)) { if self.asking == id, self.mode == .asking { self.answer(false) } } }
        return r && me == round
    }
    func answer(_ y: Bool) { guard let r = reply else { return }; reply = nil; ears.quick = false; missed = ""; question = ""; mouth.hush(); if mode == .asking { mode = .working; now = y ? "Going on" : "Not doing that" }; draw(); r(y) }

    // ---- what it looks like
    func panelFrame() -> CGRect { guard panel.isVisible, let s = NSScreen.screens.first else { return .zero }; let f = panel.frame; return CGRect(x: f.minX, y: s.frame.height - f.maxY, width: f.width, height: f.height) }
    var high: Double { Double(NSScreen.screens.first?.frame.height ?? 0) }
    func flip(_ p: CGPoint) -> CGPoint { .init(x: p.x, y: high - p.y) }
    func flip(_ r: CGRect) -> CGRect { .init(x: r.minX, y: high - r.maxY, width: r.width, height: r.height) }
    /// Beside the window that is being worked in, near where it clicks, and never over that or the person's pointer.
    func place(first: Bool = false) {
        if setup {                                              // under the menu bar at the right, beside System Settings; dragged: where the person put it, but whole
            guard let v = (pinned ? panel.screen : nil)?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
            return move(Spot.setup(size: panel.frame.size, screen: v, at: pinned ? panel.frame.origin : nil), slow: false)
        }
        guard !pinned || first, mode != .asking || first else { return }
        let w = mac.frontWindowFrame().map(flip), mouse = NSEvent.mouseLocation, p = aimed ?? w.map { CGPoint(x: $0.midX, y: $0.midY) } ?? mouse
        guard let v = (NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main)?.visibleFrame else { return }
        var avoid = [CGRect(x: mouse.x - 45, y: mouse.y - 45, width: 90, height: 90)]; if let a = aimed { avoid.append(CGRect(x: a.x - 90, y: a.y - 60, width: 180, height: 120)) }
        let r = Spot.best(size: panel.frame.size, screen: v, window: w, avoid: avoid, near: aimed, now: first ? nil : panel.frame)
        move(r.origin, slow: panel.isVisible && !(aimed.map { panel.frame.insetBy(dx: -8, dy: -8).contains($0) } ?? false))      // in the way of a click: gone at once
    }
    func move(_ o: CGPoint, slow: Bool) {
        top = CGPoint(x: o.x + panel.frame.width / 2, y: o.y + panel.frame.height); guard hypot(o.x - panel.frame.minX, o.y - panel.frame.minY) > 2 else { return }; moving = true
        if slow { NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; $0.timingFunction = .init(name: .easeInEaseOut); panel.animator().setFrameOrigin(o) }) { MainActor.assumeIsolated { self.moving = false } } } else { panel.setFrameOrigin(o); moving = false }
    }
    /// More or fewer words: the icon stays where it is, and the words grow under it.
    func resized() { if setup { if !moving { place() }; return }; guard let t = top, !moving else { return }; moving = true; let s = panel.frame.size, v = (panel.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        panel.setFrameOrigin(.init(x: min(max(t.x - s.width / 2, v.minX + 4), v.maxX - s.width - 4), y: max(t.y - s.height, v.minY + 4))); moving = false }
    func show() { hide?.cancel(); if !panel.isVisible { panel.contentView?.layoutSubtreeIfNeeded(); place(first: true) }; panel.orderFrontRegardless() }
    func fade(_ s: Double) { show(); let w = DispatchWorkItem { [weak self] in if self?.mode == .off, self?.setup == false { self?.panel.orderOut(nil) } }; hide = w; DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w) }
    func draw() { item.button?.image = mode == .off || mode == .working || mode == .speaking ? Cone.menu(full: mode != .off) : NSImage(systemSymbolName: mode == .asking ? "exclamationmark.bubble.fill" : "waveform", accessibilityDescription: "Vanilla: \(mode.rawValue)") }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems(); func add(_ t: String, _ a: Selector, on: Bool = false, _ o: Any? = nil) { let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; i.representedObject = o; m.addItem(i) }
        add(mode == .off ? "Start listening (⌃⌥Space)" : "Stop", #selector(menuToggle)); m.addItem(.separator())
        add("Keep shortcut active after quitting", #selector(flipShortcut), on: keepShortcut)
        m.addItem(.separator())
        let head = NSMenuItem(title: "Who does the thinking", action: nil, keyEquivalent: ""); head.isEnabled = false; m.addItem(head)
        for a in AI.allCases { let i = NSMenuItem(title: a.title + (a.program == nil ? " (needs \(a.toolName))" : ""), action: a.program == nil ? nil : #selector(pick), keyEquivalent: ""); i.target = self; i.state = brain.ai == a ? .on : .off; i.representedObject = a.rawValue; m.addItem(i) }
        m.addItem(.separator())
        add("Wait longer when I pause", #selector(flipSlow), on: ears.slow); let sp = NSMenuItem(title: "Your English", action: nil, keyEquivalent: ""), sm = NSMenu(); for k in Ears.kinds { let i = NSMenuItem(title: Locale.current.localizedString(forIdentifier: k) ?? k, action: #selector(pickSpeech), keyEquivalent: ""); i.target = self; i.representedObject = k; i.state = Ears.locale.identifier(.bcp47) == k ? .on : .off; sm.addItem(i) }; sp.submenu = sm; m.addItem(sp); let wi = NSMenuItem(title: "Wake phrase" + (wake.isEmpty ? "" : ": “\(wake)”"), action: nil, keyEquivalent: ""), wm = NSMenu(); for (t, v) in [("Off", ""), ("Hey Vanilla", "Hey Vanilla"), ("Your own…", "own")] { let i = NSMenuItem(title: t, action: #selector(pickWake), keyEquivalent: ""); i.target = self; i.representedObject = v; i.state = wake == v || (v == "own" && !["", "Hey Vanilla"].contains(wake)) ? .on : .off; wm.addItem(i) }; wi.submenu = wm; m.addItem(wi); add("Read answers aloud", #selector(flipAloud), on: aloud); if Phone.token != nil { add("Also ask on my phone (AgentBridge)", #selector(flipPhone), on: phone); add("Take work from my phone (/mac)", #selector(flipTakes), on: takes) }; add("Forget this conversation", #selector(forget)); add(hasKey ? "Claude API key: in use…" : "Use a Claude API key…", #selector(setKey)); add("Permissions…", #selector(openSetup)); m.addItem(.separator())
        if let f = found { let i = NSMenuItem(title: updating ? "Updating to \(f.version)…" : "Update to \(f.version)", action: updating ? nil : #selector(updateNow), keyEquivalent: ""); i.target = self; m.addItem(i) }
        else { add("Look for a new version", #selector(lookNow)) }
        add("Look once a day", #selector(flipLooks), on: looks); m.addItem(.separator())
        let q = NSMenuItem(title: "Quit Vanilla", action: #selector(NSApplication.terminate), keyEquivalent: "q"); m.addItem(q)
    }
    @objc func menuToggle() { mode == .off ? begin() : end("Stopped.") }
    @objc func pick(_ i: NSMenuItem) { if let s = i.representedObject as? String, let a = AI(rawValue: s) { store.set(s, forKey: "ai"); if mode != .off { end("Stopped.") }; brain.reset(); brain.ai = a; it = "Now with \(a.name). Your words and pictures of the screen go to \(a.company)."; fade(6) } }
    @objc func flipAloud() { store.set(!aloud, forKey: "aloud") }
    @objc func flipPhone() { let on = !phone; store.set(on, forKey: "phone"); it = on ? "I'll also ask in your Telegram. The question, your words and what I typed go there." : "I'll only ask here."; fade(7) }
    @objc func flipTakes() { let on = !takes; store.set(on, forKey: "takes"); if !on, remote != nil { end("Stopped.") }; watchPhone()
        it = on ? "In Telegram, start with /mac. The answer and a picture of your screen go there. AgentBridge asks for your PIN." : "I don't take work from the phone."; fade(9) }
    @objc func setKey() {
        let a = NSAlert(), f = NSSecureTextField(frame: .init(x: 0, y: 0, width: 300, height: 24)); a.messageText = hasKey ? "Change your Claude API key" : "Use a Claude API key"
        a.informativeText = "From platform.claude.com. Anthropic then bills what you use to that key instead of your Claude plan. It is kept in this Mac's keychain."; f.placeholderString = "sk-ant-…"; a.accessoryView = f
        a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel"); if hasKey { a.addButton(withTitle: "Remove Key") }; a.window.initialFirstResponder = f; NSApp.activate()
        let r = a.runModal(), k = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines); if r == .alertFirstButtonReturn, !k.isEmpty { it = Key.save(k) ? "Claude now uses your API key." : "The keychain didn't take the key." } else if r == .alertThirdButtonReturn { Key.save(nil); it = "Key removed. Claude uses your Claude plan again." } else { return }
        hasKey = Key.read() != nil; if mode != .off { let t = it; end(t) }; brain.reset(); fade(6)
    }
    @objc func pickSpeech(_ i: NSMenuItem) { guard let k = i.representedObject as? String else { return }; store.set(k, forKey: "speech"); if mode != .off { end("Stopped.") }; Task { words = await Ears.ready(); if words { it = "Listening for \(i.title)."; fade(5) } else { setup = true; show() } } }
    func getWords() { loading = true; Task { do { try await Ears.download() } catch { it = "The download didn't work: \(error.localizedDescription)" }; words = await Ears.ready(); loading = false } }
    @objc func flipSlow() { ears.slow.toggle(); store.set(ears.slow, forKey: "slow") }
    @objc func forget() { if mode != .off { end("Forgotten.") }; brain.reset() }
    @objc func openSetup() { refresh(); setup = true; show(); if ok { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.fade(1) } } }
    var keepShortcut: Bool { store.object(forKey: "keepShortcut") as? Bool ?? true }
    @objc func flipShortcut() {
        store.set(!keepShortcut, forKey: "keepShortcut")
        if keepShortcut { startShortcutHelper() } else { stopShortcutHelper() }
    }
    func startShortcutHelper() {
        guard Bundle.main.bundleIdentifier == "io.github.rampellisaieshwar.vanilla" else { return }
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LoginItems/VanillaShortcut.app")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] _, error in
            guard error != nil else { return }
            DispatchQueue.main.async {
                self?.it = "The shortcut helper could not start. After quitting, open Vanilla from Applications."
                self?.fade(8)
            }
        }
    }
    func stopShortcutHelper() {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.rampellisaieshwar.vanilla.shortcut")
            where app.bundleURL?.path.hasPrefix(Bundle.main.bundlePath + "/") == true { app.terminate() }
    }
    func hotkey() {
        var t = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in let g = Unmanaged<Vanilla>.fromOpaque(me!).takeUnretainedValue(); DispatchQueue.main.async { g.toggle() }; return noErr }, 1, &t, Unmanaged.passUnretained(self).toOpaque(), nil)
        claimShortcut()
    }
    // On manual launch the helper releases the shortcut when macOS announces our launch.
    func claimShortcut(_ retries: Int = 10) {
        if RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x474C4944, id: 1), GetApplicationEventTarget(), 0, &hot) != noErr {
            if retries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.claimShortcut(retries - 1) }
            } else {
                it = "Control-Option-Space is taken by another app. Click Vanilla in the Dock."
                fade(8)
            }
        }
    }
    // Each only after the person pressed its button.
    func allowMic() { if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined { AVCaptureDevice.requestAccess(for: .audio) { _ in } } else { pane("Privacy_Microphone") } }
    func allowSee() { _ = CGRequestScreenCaptureAccess(); SCShareableContent.getWithCompletionHandler { _, _ in }; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if !Mac.canSee() { self.pane("Privacy_ScreenCapture") } } }
    func allowControl() { var o: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]; o.merge(Mac.everyApp ?? [:]) { $1 }; _ = AXIsProcessTrustedWithOptions(o as CFDictionary); DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if !Mac.canControl() { self.pane("Privacy_Accessibility") } } }
    func pane(_ p: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(p)")!) }
}
func onMain<T>(_ f: @MainActor () -> T) -> T { Thread.isMainThread ? MainActor.assumeIsolated(f) : DispatchQueue.main.sync { MainActor.assumeIsolated(f) } }

/// What kind of steps it did and how long they took. Never what was said, typed or seen.
final class Log: @unchecked Sendable {
    let u: URL, q = DispatchQueue(label: "log")
    init() { let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Vanilla"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); u = d.appendingPathComponent("events.jsonl")
        if let s = try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int, s > 500_000 { try? FileManager.default.removeItem(at: u) } }
    func add(_ e: [String: Any]) { q.async { var e = e; e["t"] = Int(Date().timeIntervalSince1970); guard var d = try? JSONSerialization.data(withJSONObject: e, options: .sortedKeys) else { return }; d.append(10)
        if let h = try? FileHandle(forWritingTo: self.u) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: self.u) } } }
}

/// Vanilla's own sign: a small glowing sun with a paper plane. It breathes with your voice and turns while it works.
struct Sign: View {
    var mode: Mode, level: Float
    @State private var turn = false
    var body: some View {
        let ink = mode == .off ? Color.white : Color(red: 0.29, green: 0.18, blue: 0.1)
        let two: [Color] = mode == .asking ? [.yellow, .orange] : mode == .off ? [Color(white: 0.75), Color(white: 0.5)] : [Color(red: 1, green: 0.96, blue: 0.84), Color(red: 0.95, green: 0.83, blue: 0.56)]
        ZStack {
            Circle().fill(two[0].opacity(0.35)).frame(width: 56, height: 56).blur(radius: 7).scaleEffect(mode == .listening ? 0.9 + CGFloat(min(level * 9, 0.5)) : 0.95)
            Circle().fill(LinearGradient(colors: two, startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 44, height: 44).shadow(color: .black.opacity(0.25), radius: 4, y: 2).scaleEffect(mode == .listening ? 1 + CGFloat(min(level * 4, 0.16)) : 1)
            if mode == .working { Circle().trim(from: 0, to: 0.28).stroke(Color(red: 0.55, green: 0.33, blue: 0.16), style: .init(lineWidth: 2.5, lineCap: .round)).frame(width: 37, height: 37).rotationEffect(.degrees(turn ? 360 : 0)).onAppear { withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { turn = true } }.onDisappear { turn = false } }
            if mode == .asking || mode == .speaking { Image(systemName: mode == .asking ? "questionmark" : "speaker.wave.2.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(ink) }
            else { Cone.Wafer().fill(mode == .off ? .white : Color(red: 0.72, green: 0.43, blue: 0.17)).frame(width: 27, height: 27); Cone.Scoop().fill(ink).frame(width: 27, height: 27) }
        }.frame(width: 64, height: 60).animation(.easeOut(duration: 0.12), value: level)
    }
}
struct Card: View {
    @ObservedObject var g: Vanilla
    var line: String {
        switch g.mode { case .listening: return g.you.isEmpty ? (g.it.isEmpty ? "Listening" : g.it) : g.you; case .working: return g.now; case .asking: return g.question + "?"; default: return g.it.isEmpty ? "Bye" : g.it }
    }
    /// The other one's words, small, so both can be read.
    var small: String { g.mode == .working || g.mode == .speaking || g.mode == .asking ? g.you : g.mode == .listening && !g.you.isEmpty ? g.it : "" }
    var body: some View {
        if g.setup {
            VStack(alignment: .leading, spacing: 9) {
                HStack { Text("Set up Vanilla").font(.system(size: 13, weight: .semibold)); Spacer(); Button { g.setup = false; g.panel.orderOut(nil) } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Close") }
                setup
            }.fixedSize(horizontal: false, vertical: true).padding(14).frame(width: 360, alignment: .leading).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        } else {
            VStack(spacing: -7) {
                Sign(mode: g.mode, level: g.level).zIndex(1).onTapGesture { g.toggle() }.help("Click to stop or start").accessibilityLabel("Vanilla: \(g.mode.rawValue)")
                VStack(spacing: 5) {
                    HStack(alignment: .center, spacing: 9) {
                        Text(line).font(.system(size: 13.5, weight: .medium)).foregroundStyle(.white).lineLimit(6).multilineTextAlignment(.leading)
                        if g.mode != .off { Button { g.end("Stopped.") } label: { ZStack { Circle().fill(.white).frame(width: 20, height: 20); RoundedRectangle(cornerRadius: 2).fill(.black.opacity(0.75)).frame(width: 7.5, height: 7.5) } }.buttonStyle(.plain).accessibilityLabel("Stop") }
                    }
                    if g.mode == .asking { HStack { Button("Allow") { g.answer(true) }.buttonStyle(.borderedProminent).tint(.orange); Button("Don't") { g.answer(false) }.buttonStyle(.bordered).tint(.white); Text(g.missed.isEmpty ? "or say yes / no" : "“\(g.missed)”: yes or no?").font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1) } }
                    if !small.isEmpty { Text(small).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.68)).lineLimit(3) }
                    if !g.next.isEmpty { Text("Next: " + g.next.joined(separator: " ")).font(.system(size: 11.5)).foregroundStyle(.orange).lineLimit(2) }
                }.padding(.horizontal, 14).padding(.top, 11).padding(.bottom, 9).background(Color(red: 0.13, green: 0.12, blue: 0.16).opacity(0.93), in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.13)))
            }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: 330).padding(8)
        }
    }
    @ViewBuilder var setup: some View {
        row("Microphone", "to hear you", g.mic) { g.allowMic() }
        row("Screen Recording", "to see what you see", g.see) { g.allowSee() }
        row("Control your Mac", "to click and type", g.control) { g.allowControl() }
        if !g.control, Mac.everyApp != nil { Text("In that list: +, pick Vanilla, then “Override System Protections” (not “Choose Apps”).").font(.caption).foregroundStyle(.secondary) }
        if !g.claude { Text("\(g.brain.ai.toolName) isn't on this Mac yet. Pick another AI in the menu, or add it.").font(.caption).foregroundStyle(.red) }
        row("English speech", g.loading ? "downloading from Apple…" : "Apple's, so your voice stays on this Mac", g.words, g.loading ? nil : "Download") { g.getWords() }
        Text("While it works on a request, pictures of your whole screen go to \(g.brain.ai.company), \(g.brain.ai.name == "Claude" && g.hasKey ? "with your API key" : "on your \(g.brain.ai.name) plan"). Your voice stays on this Mac.").font(.caption).foregroundStyle(.secondary)
    }
    func row(_ t: String, _ w: String, _ ok: Bool, _ b: String? = "Allow…", _ f: @escaping () -> Void) -> some View {
        HStack { Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? .green : .secondary); VStack(alignment: .leading) { Text(t).font(.system(size: 13, weight: .medium)); Text(w).font(.caption).foregroundStyle(.secondary) }; Spacer(); if !ok, let b { Button(b, action: f).controlSize(.small) } }
    }
}
