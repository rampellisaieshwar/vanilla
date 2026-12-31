import AVFoundation
import Speech

/// Turns speech into words on this Mac (Apple's own recognizer), one request at a time: a pause ends it.
final class Ears: @unchecked Sendable {
    var heard: (String) -> Void = { _ in }          // so far, for the caption
    var said: (String) -> Void = { _ in }           // the whole request
    var level: (Float) -> Void = { _ in }
    var failed: (String) -> Void = { _ in }
    var slow = false                                // for somebody who likes to think between words
    var cleanEcho = true
    var quick = false                               // only a yes or no is expected
    var hints: [String] = []
    private let q = DispatchQueue(label: "ears")
    private var engine: AVAudioEngine?, feed: AsyncStream<AnalyzerInput>.Continuation?, analyzer: SpeechAnalyzer?, conv: AVAudioConverter?, format: AVAudioFormat?
    private var done = "", live = "", changed = Date(), loud = Date.distantPast, turn = 0, timer: DispatchSourceTimer?, lastSound = Date(), ending = false
    nonisolated(unsafe) static var locale = Locale(identifier: "en-US")

    /// The one they chose; else an English that is on the Mac already, their region's first; else their region's, to download; else American.
    static func pick(chosen: String? = nil, region: String?, preferred: [String], known: [String], here: [String]) -> String {
        let mine = [region.map { "en-" + $0 }].compactMap { $0 } + preferred.filter { $0.hasPrefix("en-") }
        if let c = chosen, known.contains(c) { return c }
        return mine.first { here.contains($0) } ?? here.first { $0.hasPrefix("en-") } ?? mine.first { known.contains($0) } ?? "en-US"
    }
    nonisolated(unsafe) static var kinds: [String] = []
    static func ready() async -> Bool {
        let known = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }, here = await SpeechTranscriber.installedLocales.map { $0.identifier(.bcp47) }
        kinds = known.filter { $0.hasPrefix("en-") }.sorted()
        let l = pick(chosen: UserDefaults.standard.string(forKey: "speech"), region: Locale.current.region?.identifier, preferred: Locale.preferredLanguages, known: known, here: here); locale = Locale(identifier: l); return here.contains(l)
    }
    /// Apple's own download, after the person pressed the button.
    static func download() async throws {
        if let r = try await AssetInventory.assetInstallationRequest(supporting: [SpeechTranscriber(locale: locale, preset: .progressiveTranscription)]) { try await r.downloadAndInstall() }
    }

    /// `mic` off: the tests push sound in themselves.
    func start(mic: Bool = true) async throws {
        let t = SpeechTranscriber(locale: Ears.locale, preset: .progressiveTranscription)
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw Trouble("The Mac's speech recognition isn't ready.") }
        q.sync { format = f; lastSound = Date() }
        await newTurn()
        if mic { try openMic() }
        let s = DispatchSource.makeTimerSource(queue: q); s.schedule(deadline: .now() + 0.1, repeating: 0.1); s.setEventHandler { [weak self] in self?.tick() }; s.resume(); q.sync { timer = s }
    }
    private func openMic() throws {
        let e = AVAudioEngine(), n = e.inputNode
        // The Mac takes its own sound out of the microphone, so it can be talked over while it speaks.
        if cleanEcho { try? n.setVoiceProcessingEnabled(true); n.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min) }
        let f = n.outputFormat(forBus: 0)
        guard f.sampleRate > 0 else { throw Trouble("I can't find a microphone.") }
        n.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, _ in self?.push(b) }
        e.prepare(); try e.start(); q.sync { engine = e; lastSound = Date() }
    }
    func stop() {
        let (e, f, a): (AVAudioEngine?, AsyncStream<AnalyzerInput>.Continuation?, SpeechAnalyzer?) = q.sync { turn += 1; timer?.cancel(); timer = nil; done = ""; live = ""; defer { engine = nil; feed = nil; analyzer = nil }; return (engine, feed, analyzer) }
        e?.inputNode.removeTap(onBus: 0); e?.stop(); f?.finish(); Task { await a?.cancelAndFinishNow() }
    }
    /// Forget what was heard so far: that was its own voice, or has been dealt with.
    func fresh() { Task { await newTurn() } }
    func sendNow() { q.async { self.end() } }

    func push(_ b: AVAudioPCMBuffer) {
        guard let c = mono(b) else { return }
        q.async { [self] in
            lastSound = Date()
            guard let format, let feed else { return }
            if let d = c.floatChannelData { var s: Float = 0; for i in 0..<Int(c.frameLength) { s += d[0][i] * d[0][i] }; let r = sqrt(s / Float(max(1, c.frameLength))); level(r); if r > 0.012 { loud = Date() } }
            if conv?.inputFormat != c.format { conv = AVAudioConverter(from: c.format, to: format); conv?.primeMethod = .none }
            guard let conv, let o = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(c.frameLength) * format.sampleRate / c.format.sampleRate) + 64) else { return }
            var given = false; var err: NSError?
            conv.convert(to: o, error: &err) { _, st in if given { st.pointee = .noDataNow; return nil }; given = true; st.pointee = .haveData; return c }
            if err == nil, o.frameLength > 0 { feed.yield(AnalyzerInput(buffer: o)) }
        }
    }
    /// With the echo taken out the microphone has several channels; the first is the voice.
    private func mono(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let s = b.floatChannelData, let f = AVAudioFormat(standardFormatWithSampleRate: b.format.sampleRate, channels: 1), let o = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: b.frameLength), b.frameLength > 0 else { return nil }
        o.frameLength = b.frameLength; let k = b.format.isInterleaved ? Int(b.format.channelCount) : 1; for i in 0..<Int(b.frameLength) { o.floatChannelData![0][i] = s[0][i * k] }; return o
    }
    private func newTurn() async {
        let t = SpeechTranscriber(locale: Ears.locale, preset: .progressiveTranscription), a = SpeechAnalyzer(modules: [t])
        let (st, c) = AsyncStream<AnalyzerInput>.makeStream()
        if !hints.isEmpty { let x = AnalysisContext(); x.contextualStrings[.general] = hints; try? await a.setContext(x) }
        let old: (AsyncStream<AnalyzerInput>.Continuation?, SpeechAnalyzer?, Int) = q.sync { let o = (feed, analyzer); feed = c; analyzer = a; done = ""; live = ""; ending = false; turn += 1; changed = Date(); return (o.0, o.1, turn) }
        old.0?.finish(); if let x = old.1 { Task { await x.cancelAndFinishNow() } }
        let me = old.2
        Task { [weak self] in
            do { for try await r in t.results { let s = String(r.text.characters), fin = r.isFinal
                self?.q.async { guard let self, self.turn == me, !self.ending else { return }
                    if fin { self.done += s; self.live = "" } else { self.live = s }
                    self.changed = Date(); let all = (self.done + self.live).trimmingCharacters(in: .whitespacesAndNewlines); if !all.isEmpty { self.heard(all) } } } } catch { self?.q.async { if self?.turn == me { self?.failed("The Mac's speech recognition stopped.") } } }
        }
        do { try await a.start(inputSequence: st) } catch { failed("The Mac's speech recognition didn't start.") }
    }
    private func tick() {
        let t = (done + live).trimmingCharacters(in: .whitespacesAndNewlines), wait = quick ? (Talk.plain(t).contains { Talk.yesWords.contains($0) || Talk.noWords.contains($0) } ? 0.65 : 1.5) : Talk.patience(t, slow: slow)
        if !t.isEmpty, (Date().timeIntervalSince(loud) > wait && Date().timeIntervalSince(changed) > min(wait, 0.8)) || Date().timeIntervalSince(changed) > wait + 0.9 { end() }      // the second: a noisy room is never quiet
        if let e = engine, Date().timeIntervalSince(lastSound) > 2.5 {             // a silent microphone still gives sound; none at all means it died: open it again
            lastSound = Date(); engine = nil
            DispatchQueue.main.async { e.inputNode.removeTap(onBus: 0); e.stop(); do { try self.openMic() } catch { self.failed("The microphone stopped, and I can't open it again.") } }
        }
    }
    private func end() {
        let t = (done + live).trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, !ending else { return }
        ending = true; said(t); Task { await newTurn() }
    }
}

/// Reads answers aloud with the Mac's own voice.
final class Mouth {
    private var p: Process?; private let lock = NSLock()
    var voice = ""                                  // empty: the voice and speed the person chose for this Mac
    func say(_ t: String, then: @escaping () -> Void) {
        hush(); let x = Process(); x.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        x.arguments = voice.isEmpty ? [] : ["-v", voice]; let i = Pipe(); x.standardInput = i; x.standardError = FileHandle.nullDevice
        x.terminationHandler = { _ in then() }
        lock.lock(); p = x; lock.unlock()
        do { try x.run(); i.fileHandleForWriting.write(Data(t.utf8)); try? i.fileHandleForWriting.close() } catch { then() }
    }
    func hush() { lock.lock(); let x = p; p = nil; lock.unlock(); if x?.isRunning == true { x?.terminate() } }
}
