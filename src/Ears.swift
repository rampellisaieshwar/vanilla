import AVFoundation
import CoreAudio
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
    /// Set: it only waits for this phrase. What is said before it is dropped here, and nobody else gets it.
    var phrase = "", waking = false, woke: () -> Void = {}
    var open: Bool { q.sync { timer != nil } }
    private var cut = false                         // the phrase is still in front of this request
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
        if waking { Ears.useOwnMic(n) } else if cleanEcho { try? n.setVoiceProcessingEnabled(true); n.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min) }
        let f = n.outputFormat(forBus: 0)
        guard f.sampleRate > 0 else { throw Trouble("I can't find a microphone.") }
        n.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, _ in self?.push(b) }
        e.prepare(); try e.start(); q.sync { engine = e; lastSound = Date() }
    }
    /// Bluetooth headphones play worse while their microphone is on, so waiting is done with the Mac's own.
    private static func useOwnMic(_ n: AVAudioInputNode) {
        func ask<T>(_ d: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ v: T) -> T? { var a = AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: 0), v = v, z = UInt32(MemoryLayout<T>.size); return AudioObjectGetPropertyData(d, &a, 0, nil, &z, &v) == noErr ? v : nil }
        let all = AudioObjectID(kAudioObjectSystemObject), blue = [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE]
        guard let now = ask(all, kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, AudioObjectID(0)), blue.contains(ask(now, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0)) ?? 0) else { return }
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), z = UInt32(0); AudioObjectGetPropertyDataSize(all, &a, 0, nil, &z)
        var ds = [AudioObjectID](repeating: 0, count: Int(z) / 4); AudioObjectGetPropertyData(all, &a, 0, nil, &z, &ds)
        for d in ds where ask(d, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn {
            var s = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeInput, mElement: 0), n2 = UInt32(0); AudioObjectGetPropertyDataSize(d, &s, 0, nil, &n2)
            if n2 > 0, let u = n.audioUnit { var id = d; AudioUnitSetProperty(u, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, 4); return }
        }
    }
    /// After the first request of a talk that began with the phrase: the microphone that can be talked over.
    func full() { q.async { [self] in guard let e = engine, !e.inputNode.isVoiceProcessingEnabled, cleanEcho else { return }; engine = nil
        DispatchQueue.main.async { e.inputNode.removeTap(onBus: 0); e.stop(); do { try self.openMic() } catch { self.failed("The microphone stopped, and I can't open it again.") } } } }
    /// The words without the phrase.
    private var text: String { let t = (done + live).trimmingCharacters(in: .whitespacesAndNewlines); return cut ? Talk.rest(phrase, in: t) : t }
    func stop() {
        let (e, f, a): (AVAudioEngine?, AsyncStream<AnalyzerInput>.Continuation?, SpeechAnalyzer?) = q.sync { turn += 1; timer?.cancel(); timer = nil; done = ""; live = ""; cut = false; waking = false; defer { engine = nil; feed = nil; analyzer = nil }; return (engine, feed, analyzer) }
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
            if let d = c.floatChannelData { var s: Float = 0; for i in 0..<Int(c.frameLength) { s += d[0][i] * d[0][i] }; let r = sqrt(s / Float(max(1, c.frameLength))); if !waking { level(r) }; if r > 0.012 { loud = Date() } }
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
        let known = (phrase.isEmpty ? [] : [phrase]) + (waking ? [] : hints); if !known.isEmpty { let x = AnalysisContext(); x.contextualStrings[.general] = known; try? await a.setContext(x) }
        let old: (AsyncStream<AnalyzerInput>.Continuation?, SpeechAnalyzer?, Int) = q.sync { let o = (feed, analyzer); feed = c; analyzer = a; done = ""; live = ""; ending = false; turn += 1; changed = Date(); return (o.0, o.1, turn) }
        old.0?.finish(); if let x = old.1 { Task { await x.cancelAndFinishNow() } }
        let me = old.2
        Task { [weak self] in
            do { for try await r in t.results { let s = String(r.text.characters), fin = r.isFinal
                self?.q.async { guard let self, self.turn == me, !self.ending else { return }
                    if fin { self.done += s; self.live = "" } else { self.live = s }
                    self.changed = Date()
                    if self.waking { guard Talk.after(self.phrase, in: self.done + self.live) != nil else { return }; self.waking = false; self.cut = true; self.woke() }
                    let all = self.text; if !all.isEmpty { self.heard(all) } } } } catch { self?.q.async { if self?.turn == me { self?.failed("The Mac's speech recognition stopped.") } } }
        }
        do { try await a.start(inputSequence: st) } catch { failed("The Mac's speech recognition didn't start.") }
    }
    private func tick() {
        let t = text, wait = quick ? (Talk.plain(t).contains { Talk.yesWords.contains($0) || Talk.noWords.contains($0) } ? 0.65 : 1.5) : Talk.patience(t, slow: slow)
        if !(done + live).isEmpty, (Date().timeIntervalSince(loud) > wait && Date().timeIntervalSince(changed) > min(wait, 0.8)) || Date().timeIntervalSince(changed) > wait + 0.9 { end() }      // the second: a noisy room is never quiet
        if let e = engine, Date().timeIntervalSince(lastSound) > 2.5 {             // a silent microphone still gives sound; none at all means it died: open it again
            lastSound = Date(); engine = nil
            DispatchQueue.main.async { e.inputNode.removeTap(onBus: 0); e.stop(); do { try self.openMic() } catch { self.failed("The microphone stopped, and I can't open it again.") } }
        }
    }
    private func end() {
        let t = text; guard !(done + live).isEmpty, !ending else { return }
        if t.isEmpty, cut, Date().timeIntervalSince(changed) < 1.5 { return }              // only the phrase so far
        ending = true; let w = waking; cut = false; if !w, !t.isEmpty { said(t) }; Task { await newTurn() }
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
