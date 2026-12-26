import AVFoundation
import CTranscribe
import SallyCore

/// Final words with the host clock time each “this”, “that” and “here” was spoken.
struct Heard {
    var text: String
    var pointed: [TimeInterval]
}

/// Keeps the current utterance in memory so Cohere can hear it again when Apple's words make no sense or Apple is unsure of them.
/// Audio is never saved, and Apple's words stand whenever the second hearing is missing, late or no clearer.
@MainActor final class SecondListener {
    struct Clip {
        let audio: [AVAudioPCMBuffer]
        let start: TimeInterval?
    }

    private static let leadIn = 0.6, longest = 12.0, limit = Duration.milliseconds(500)
    private let model = CohereModel()
    private var lifecycle: Task<Void, Never>?
    /// Loading can take seconds. Commands never wait for it.
    private var ready = false
    private var buffers = [(audio: AVAudioPCMBuffer, seconds: Double, at: TimeInterval?)]()
    private var length = 0.0
    private var quiet = 0.0
    private var voiced = false

    func start() {
        reset()
        change { [weak self] in
            let loaded = await $0.load()
            await self?.finishLoading(loaded)
        }
    }

    func stop() {
        reset()
        ready = false
        change { await $0.unload() }
    }

    func waitForShutdown() async { await lifecycle?.value }

    private func finishLoading(_ loaded: Bool) { ready = loaded }

    private func change(_ step: @escaping @Sendable (CohereModel) async -> Void) {
        let last = lifecycle
        lifecycle = Task { [model] in
            await last?.value
            await step(model)
        }
    }

    func reset() {
        buffers = []
        length = 0
        quiet = 0
        voiced = false
    }

    func observe(_ audio: AVAudioPCMBuffer, level: Double, at time: TimeInterval?) {
        let seconds = Double(audio.frameLength) / audio.format.sampleRate
        buffers.append((audio, seconds, time))
        length += seconds
        quiet = level > 0.13 ? 0 : quiet + seconds
        if level > 0.13 { voiced = true }
        // Longer than any pause Sally waits through, so the sound wasn't part of a command.
        if quiet > 2.5 { voiced = false }
        while let first = buffers.first, length - first.seconds >= (voiced ? Self.longest : Self.leadIn) {
            length -= first.seconds
            buffers.removeFirst()
        }
    }

    /// The audio behind the words Apple just finalized. Nil when it was too long to be a command.
    func take() -> Clip? {
        defer { reset() }
        guard voiced, length < Self.longest - 0.2 else { return nil }
        return Clip(audio: buffers.map(\.audio), start: buffers.first?.at)
    }

    func recheck(_ first: String, in clip: Clip, apps: [String]) async -> Heard? {
        guard ready, let samples = GemmaSpeech.samples(clip.audio),
              let result = await model.hear(samples, limit: Self.limit) else { return nil }
        let text = Commands.afterWake(result.text) ?? result.text
        guard SecondOpinion.prefers(text, over: first, apps: { apps }) else { return nil }
        return Heard(text: text, pointed: clip.start.map { start in result.pointed.map { start + $0 } } ?? [])
    }
}

/// The C library works on one clip at a time. This actor owns its session.
actor CohereModel {
    static let file = URL.applicationSupportDirectory
        .appendingPathComponent("Sally/Models/Cohere/cohere-transcribe-2.0-nano-Q8_0.gguf")
    private var session: OpaquePointer?

    func load() -> Bool {
        if session != nil { return true }
        guard FileManager.default.isReadableFile(atPath: Self.file.path) else { return false }
        transcribe_log_set(nil, nil)
        guard transcribe_open(Self.file.path, nil, nil, &session) == TRANSCRIBE_OK else {
            session = nil
            NSLog("Sally couldn’t load the second listener")
            return false
        }
        // The first run prepares the GPU, which would otherwise delay the first command.
        _ = hear([Float](repeating: 0, count: 32000), limit: .seconds(20))
        return true
    }

    func unload() {
        transcribe_session_free(session)
        session = nil
    }

    func hear(_ samples: [Float], limit: Duration) -> (text: String, pointed: [TimeInterval])? {
        guard let session else { return nil }
        var deadline = ContinuousClock.now + limit
        return withUnsafeMutablePointer(to: &deadline) { deadline in
            transcribe_set_abort_callback(session, { $0!.load(as: ContinuousClock.Instant.self) < .now }, deadline)
            defer { transcribe_set_abort_callback(session, nil, nil) }
            var options = transcribe_run_params()
            transcribe_run_params_init(&options)
            options.timestamps = TRANSCRIBE_TIMESTAMPS_WORD
            let status = "en".withCString { language in
                options.language = language
                return transcribe_run(session, samples, Int32(samples.count), &options)
            }
            guard status == TRANSCRIBE_OK, let text = transcribe_full_text(session) else { return nil }
            let pointed = (0..<transcribe_n_words(session)).compactMap { index -> TimeInterval? in
                var word = transcribe_word()
                transcribe_word_init(&word)
                guard transcribe_get_word(session, index, &word) == TRANSCRIBE_OK, let text = word.text,
                      SpeechEngine.isPointer(String(cString: text)) else { return nil }
                return Double(word.t0_ms + word.t1_ms) / 2000
            }
            return (String(cString: text).trimmingCharacters(in: .whitespacesAndNewlines), pointed)
        }
    }
}
