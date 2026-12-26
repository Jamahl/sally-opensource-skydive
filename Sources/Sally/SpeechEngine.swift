import AVFoundation
import Accelerate
import Speech
import Synchronization

/// All UI callbacks run on the main actor. Only finalized speech can execute a command.
@MainActor
final class SpeechEngine {
    /// Audio, its level, and the host clock time it began.
    var onAudio: ((AVAudioPCMBuffer, Double, TimeInterval?) -> Void)?
    var onPartial: (String) -> Void = { _ in }
    var onCommand: (String) -> Void = { _ in }
    /// When each “this”, “that” and “here” in the latest final text was spoken, in host clock seconds.
    private(set) var pointed = [TimeInterval]()
    /// How sure Apple was of the least certain word in the latest final text, from 0 to 1.
    private(set) var confidence = 1.0
    /// The last voiced audio before the current command.
    private(set) var lastVoice: ContinuousClock.Instant?
    var onLevel: (Double) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }

    private var session = UUID()
    private var microphone: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var continuation: AsyncThrowingStream<AnalyzerInput, Error>.Continuation?
    private var recognition: Task<Void, Never>?
    private var inputChange: NSObjectProtocol?

    // The previous input-only implementation was disabled on affected installations.
    // Keep an explicit opt-out for audio hardware without voice processing.
    static var filterPlayback: Bool {
        get { UserDefaults.standard.object(forKey: "filterMacPlayback") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "filterMacPlayback") }
    }

    static func makeMicrophone(filterPlayback: Bool) throws -> AVAudioEngine {
        let engine = AVAudioEngine()
        guard filterPlayback else { return engine }
        let input = engine.inputNode
        let output = engine.outputNode
        do {
            try input.setVoiceProcessingEnabled(true)
            input.isVoiceProcessingBypassed = false
            input.isVoiceProcessingAGCEnabled = false
            input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
            guard input.isVoiceProcessingEnabled, output.isVoiceProcessingEnabled,
                  let mono = AVAudioFormat(standardFormatWithSampleRate: input.outputFormat(forBus: 0).sampleRate, channels: 1)
            else { throw AudioError("Voice processing unavailable.") }
            // Keep the output side rendering at the microphone rate. An input-only
            // graph can fail downlink processing. Never feed the mic to the speakers.
            engine.connect(engine.mainMixerNode, to: output, format: mono)
            return engine
        } catch {
            throw AudioError("Can’t filter playback on this device. Try the built-in microphone and speakers, or use headphones and turn off Filter Mac playback.")
        }
    }

    func start(vocabulary: [String] = [], observeAudio: AVAudioNodeTapBlock? = nil) async throws {
        stop()
        let id = session
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw AudioError("Allow Microphone access in System Settings → Privacy & Security.")
        }
        try checkSession(id)
        let filtering = Self.filterPlayback
        let engine = try Self.makeMicrophone(filterPlayback: filtering)
        let input = engine.inputNode
        let tap = try await prepare(for: input.outputFormat(forBus: 0), filtered: filtering, vocabulary: vocabulary)
        try checkSession(id)
        microphone = engine
        if let observeAudio {
            input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, time in
                tap(buffer, time)
                observeAudio(buffer, time)
            }
        } else {
            input.installTap(onBus: 0, bufferSize: 1024, format: nil, block: tap)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            stop()
            if filtering { throw AudioError("Playback filtering couldn’t start. Try the built-in microphone or use headphones and turn off Filter Mac playback.") }
            throw error
        }

        inputChange = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.fail("Audio device changed. Start listening again.", session: id)
            }
        }
    }

    func stop() {
        session = UUID() // Discard in-flight results, even across a rapid restart.
        if let inputChange { NotificationCenter.default.removeObserver(inputChange) }
        inputChange = nil
        microphone?.inputNode.removeTap(onBus: 0)
        microphone?.stop()
        microphone = nil
        continuation?.finish()
        continuation = nil
        recognition?.cancel()
        recognition = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }

    // Keep the bias list short. Hints improve spelling but never authorize a command.
    nonisolated static func hints(adding vocabulary: [String]) -> [String] {
        var hints = ["Techmeme", "Techmeme.com", "Open Techmeme", "Hacker News", "Stremio", "Leaderboards",
            "Google Chrome", "Sally", "Ollama", "Open Ollama", "Safari", "Finder", "Downloads folder", "ChatGPT", "Codex",
            "YouTube", "GitHub", "Reddit", "Wikipedia", "Notion", "Spotify", "Bluetooth", "Wi-Fi",
            "newest section", "latest news", "sidebar", "address bar", "AU", "UK", "press Enter", "input box", "scroll down", "new tab",
            "right click"]
        var seen = Set(hints.map { $0.lowercased() })
        for phrase in vocabulary {
            let term = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (2...50).contains(term.count), !term.contains(where: \.isNewline),
                  seen.insert(term.lowercased()).inserted else { continue }
            hints.append(term)
            if hints.count >= 64 { break }
        }
        return hints
    }

    // Also accepts file-backed audio for a repeatable test without microphone access.
    func prepare(for input: AVAudioFormat, filtered: Bool = false, vocabulary: [String] = []) async throws -> AVAudioNodeTapBlock {
        let id = session
        guard input.channelCount > 0, input.sampleRate > 0 else {
            throw AudioError("No active microphone. Check Sound → Input in System Settings.")
        }
        let available = await DictationTranscriber.installedLocales.filter { $0.language.languageCode == "en" }
        let preferred = await DictationTranscriber.supportedLocale(equivalentTo: .current)
        guard let locale = available.first(where: { $0 == preferred }) ?? available.first else {
            throw AudioError("Install an English dictation language in System Settings → Keyboard → Dictation.")
        }
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [.audioTimeRange, .transcriptionConfidence]
        )
        guard let output = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]),
              let converter = AVAudioConverter(from: input, to: output) else {
            throw AudioError("This input format doesn’t support local transcription.")
        }
        // Voice processing on a Mac can expose multiple channels even for a mono mic.
        if filtered && input.channelCount > 1 && output.channelCount == 1 { converter.channelMap = [0] }
        try checkSession(id)
        let analyzer = SpeechAnalyzer(modules: [transcriber], options: .init(
            priority: .userInitiated, modelRetention: .lingering
        ))
        let (stream, continuation) = AsyncThrowingStream<AnalyzerInput, Error>.makeStream()
        let context = AnalysisContext()
        context.contextualStrings[.general] = Self.hints(adding: vocabulary)
        do { try await analyzer.setContext(context) }
        catch {
            try checkSession(id)
            NSLog("Sally speech vocabulary unavailable, using standard recognition")
        }
        try await analyzer.prepareToAnalyze(in: output)
        try checkSession(id)
        do {
            try await analyzer.start(inputSequence: stream)
            try checkSession(id)
        } catch {
            continuation.finish()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        self.analyzer = analyzer
        self.continuation = continuation
        let pause = SpeechEndpoint(vocabulary: vocabulary)
        let clock = AudioClock()
        recognition = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self, self.session == id else { return }
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    pause.update(partial: result.isFinal ? nil : text)
                    if result.isFinal {
                        self.lastVoice = pause.lastVoice
                        self.pointed = Self.pointingTimes(result.text, clock: clock)
                        self.confidence = result.text.runs.compactMap(\.transcriptionConfidence).min() ?? 1
                        if !text.isEmpty { self.onCommand(text) }
                    } else {
                        self.onPartial(text)
                    }
                }
                self?.fail("Listening ended. Start listening again.", session: id)
            } catch {
                self?.fail(error.localizedDescription, session: id)
            }
        }
        return Self.makeTap(pause: pause, clock: clock, converter: converter, filtered: filtered, continuation: continuation) { [weak self] level, endpoint, audio, began in
            Task { @MainActor in
                guard self?.session == id else { return }
                self?.onLevel(level)
                self?.onAudio?(audio, level, began)
                // A queued callback may arrive after the speaker has resumed.
                guard endpoint, pause.consume() else { return }
                do { try await analyzer.finalize(through: nil) }
                catch { self?.fail(error.localizedDescription, session: id) }
            }
        }
    }

    /// Dictation often writes “here” as “hear”.
    private nonisolated static let pointers: Set<String> = ["this", "that", "here", "hear"]
    nonisolated static func isPointer(_ word: String) -> Bool { pointers.contains(word.filter(\.isLetter).lowercased()) }

    private static func pointingTimes(_ text: AttributedString, clock: AudioClock) -> [TimeInterval] {
        text.runs.compactMap { run in
            // Only a word with its own range has a trustworthy time. A phrase returned as one run doesn't
            // say where its pauses were, so its words stay unaimed.
            let word = text[run.range].characters.filter(\.isLetter)
            guard isPointer(String(word)), let range = run.audioTimeRange else { return nil }
            return clock.host(range.start.seconds + range.duration.seconds / 2)
        }
    }

    private func checkSession(_ id: UUID) throws {
        try Task.checkCancellation()
        guard id == session else { throw CancellationError() }
    }

    private func fail(_ message: String, session id: UUID) {
        guard session == id else { return }
        stop()
        onError(message)
    }

    /// The audio tap runs on AVFoundation's queue and owns its converter.
    private nonisolated static func makeTap(
        pause: SpeechEndpoint,
        clock: AudioClock,
        converter: AVAudioConverter,
        filtered: Bool,
        continuation: AsyncThrowingStream<AnalyzerInput, Error>.Continuation,
        update: @escaping @Sendable (Double, Bool, AVAudioPCMBuffer, TimeInterval?) -> Void
    ) -> AVAudioNodeTapBlock {
        let format = converter.outputFormat
        let ratio = format.sampleRate / converter.inputFormat.sampleRate
        return { buffer, time in
            let frames = Double(buffer.frameLength)
            guard frames > 0 else { return }
            guard let samples = buffer.floatChannelData?[0] else { return }
            var rms: Float = 0
            vDSP_rmsqv(samples, 1, &rms, vDSP_Length(buffer.frameLength))
            let db = 20 * log10(max(0.00001, Double(rms)))
            guard let audio = AVAudioPCMBuffer(
                pcmFormat: format, frameCapacity: AVAudioFrameCount(ceil(frames * ratio)) + 32
            ) else {
                continuation.finish(throwing: AudioError("Unable to allocate an audio buffer."))
                return
            }
            // A converter may ask repeatedly for input. Never play the same frames twice.
            let source = Mutex<AnalyzerInput?>(AnalyzerInput(buffer: buffer))
            var error: NSError?
            let status = converter.convert(to: audio, error: &error) { _, state in
                source.withLock { item in
                    defer { item = nil }
                    state.pointee = item == nil ? .noDataNow : .haveData
                    return item?.buffer
                }
            }
            guard status != .error else {
                continuation.finish(throwing: error ?? AudioError("Audio conversion failed."))
                return
            }
            // Preserve timing while silencing very quiet residual echo before dictation.
            if filtered && db < -60 {
                for channel in UnsafeMutableAudioBufferListPointer(audio.mutableAudioBufferList) {
                    if let data = channel.mData { memset(data, 0, Int(channel.mDataByteSize)) }
                }
            }
            var began: TimeInterval?
            if audio.frameLength > 0 {
                began = clock.advance(Double(audio.frameLength) / format.sampleRate, from: time)
                continuation.yield(AnalyzerInput(buffer: audio))
            }
            let endpoint = pause.observe(db: db, duration: frames / buffer.format.sampleRate)
            update(min(1, max(0, (db + 58) / 46)), endpoint, audio, began)
        }
    }
}

/// Matches positions in the recognized audio to the clock that stamps pointer samples.
private final class AudioClock: Sendable {
    private let state = Mutex<(heard: TimeInterval, offset: TimeInterval?)>((0, nil))

    /// Returns when this audio began.
    func advance(_ duration: TimeInterval, from time: AVAudioTime) -> TimeInterval? {
        state.withLock { state in
            if time.isHostTimeValid { state.offset = AVAudioTime.seconds(forHostTime: time.hostTime) - state.heard }
            defer { state.heard += duration }
            return state.offset.map { $0 + state.heard }
        }
    }

    func host(_ position: TimeInterval) -> TimeInterval? { state.withLock { $0.offset.map { $0 + position } } }
}

/// Partials only tune silence detection. The recognizer still decides the final text.
final class SpeechEndpoint: Sendable {
    private let detector = Mutex(SilenceDetector())
    private static let shortCommands: Set<String> = [
        "press enter on the input box", "press enter in the input box", "play video", "pause video",
        "scroll down", "scroll up", "next field", "previous field", "open a new tab", "open new tab",
        "open a new window", "next tab", "previous tab", "address bar", "new tab", "stop listening",
        "cancel", "show grid", "hide grid", "open google chrome", "open chrome", "open safari"
    ]

    private static let openEnded = #/(?:^|\b(?:and|then) )(?:hey[, ]+sally[, ]+)?(?:(?:can|could|would) you )?(?:please )?(?:search (?:(?:the web|online|this \w+|\w+) )?for|google (?!chrome)|look up|find (?:a|an|the|me|some|out)|type|write|dictate|enter|insert|fill)\b/#
    // “Click on the”, “go to” or “click send, actually” is still being said.
    private static let midPhrase = #/\b(?:the|a|an|and|or|then|to|for|of|with|from|my|your|called|actually|i meant?|no make that|or rather|scratch that|no wait|wait no)$|^\w+ .+ (?:no|sorry)$/#

    /// When the speaker was last heard. Used only to measure delay.
    var lastVoice: ContinuousClock.Instant? { detector.withLock { $0.lastVoice } }

    private static let midDrag = #/(?:.+ )?(?:drag|move)(?: (?:this|that)(?: (?!to\b|over\b|here\b|hear\b)\w+)?(?: over)?(?: (?:to|onto|into|on|in))?)?/#

    private let launches: Set<String>

    init(vocabulary: [String] = []) {
        let names = vocabulary.map { $0.lowercased() }.filter {
            $0.wholeMatch(of: #/[\p{L}\p{N}][\p{L}\p{N} ]{2,39}/#) != nil
        }
        // A partial app name may still grow into a longer installed name.
        let prefixes = Set(names.flatMap { name in name.indices.filter { name[$0] == " " }.map { String(name[..<$0]) } })
        launches = Set(names).subtracting(prefixes)
    }

    func update(partial: String?) {
        let delay = partial.map(delay) ?? 0.32
        detector.withLock { $0.threshold = delay }
    }

    func delay(for partial: String) -> Double {
        let text = partial.lowercased().trimmingCharacters(in: .punctuationCharacters)
        if Self.shortCommands.contains(text) { return 0.16 }
        // The speaker is moving the pointer to the destination. “This” is often withheld until finalization.
        if text.wholeMatch(of: Self.midDrag) != nil { return 1.8 }
        if ["paste", "enter", "google"].contains(text) { return 0.44 }
        // Queries and typed text have no natural end. A pause mid-phrase must not run half of it.
        if text.contains(Self.openEnded) || text.contains(Self.midPhrase) { return 0.65 }
        // The recognizer often withholds the last word of navigation commands until finalization.
        switch text {
        case "open a new", "open new", "scroll", "next", "previous": return 0.28
        case "click", "open", "search": return 0.44
        default: break
        }
        let words = text.split(separator: " ")
        // Ordinals can still acquire a section. Do not dispatch an
        // unqualified main-feed click during a pause before the qualifier.
        if ["click","open","select","tap","follow"].contains(words.first ?? "") {
            if text.hasSuffix(" section") { return 0.22 }
            if let last = words.last, ["in","under","from","on","below","the","first","second","third",
                "fourth","fifth","article","link","story","headline","result"].contains(last) { return 0.46 }
        }
        // Give the speaker a chance to finish a correction such as “click send … actually don't”.
        if let last = words.last, ["send", "submit", "delete", "buy", "pay", "publish"].contains(last) {
            return 0.44
        }
        if text.hasPrefix("open "), launches.contains(String(text.dropFirst(5))) { return 0.23 }
        return 0.32
    }

    func observe(db: Double, duration: Double) -> Bool {
        detector.withLock { $0.observe(db: db, duration: duration) }
    }

    func consume() -> Bool {
        detector.withLock { state in
            guard state.ready else { return false }
            state.voiced = 0
            return true
        }
    }
}

private nonisolated struct SilenceDetector {
    private var noise = -65.0
    private var quiet = 0.0
    var voiced = 0.0
    var threshold = 0.32
    private(set) var lastVoice: ContinuousClock.Instant?
    var ready: Bool { quiet >= threshold && voiced >= 0.06 }

    mutating func observe(db: Double, duration: Double) -> Bool {
        let smoothing = db < noise ? 0.3 : 3.0
        noise += (db - noise) * (1 - exp(-duration / smoothing))
        if db > min(-35, max(-52, noise + 8)) {
            quiet = 0
            voiced += duration
            lastVoice = .now
            return false
        }
        quiet += duration
        if quiet >= threshold && voiced < 0.06 { voiced = 0 }
        return ready
    }
}

private struct AudioError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
