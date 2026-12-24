import AVFoundation
import SallyCore
import Synchronization

/// A speculative second opinion. The Apple final is the only dispatch boundary.
@MainActor final class GemmaSpeech {
    static var resources: URL? {
        guard LocalVoice.gemmaInstalled, let url = Bundle.main.resourceURL,
              FileManager.default.isExecutableFile(atPath: url.appendingPathComponent("Gemma/runner/llama-server").path) else { return nil }
        return url
    }
    static var enabled: Bool {
        get { resources != nil && (UserDefaults.standard.object(forKey: "gemmaSearch") as? Bool ?? true) }
        set { UserDefaults.standard.set(newValue, forKey: "gemmaSearch") }
    }

    private var buffers = [AVAudioPCMBuffer]()
    private var duration = 0.0
    private var silence = 0.0
    private var voiced = false
    private var pending = false
    private var generation = 0
    private var root: URL?
    private(set) var transcript: String?
    private var lifecycle: Task<Void, Never>?

    func start(resources: URL) {
        reset()
        root = resources
        let last = lifecycle
        lifecycle = Task {
            await last?.value
            try? await LocalVoice.gemma.warm(resources: resources)
        }
    }

    func stop() {
        reset()
        root = nil
        let last = lifecycle
        lifecycle = Task {
            await last?.value
            await LocalVoice.gemma.stop()
        }
    }

    func waitForShutdown() async {
        await lifecycle?.value
    }

    func reset() {
        generation += 1
        buffers.removeAll()
        duration = 0
        silence = 0
        voiced = false
        pending = false
        transcript = nil
    }

    func observe(_ buffer: AVAudioPCMBuffer, level: Double, partial: String) {
        guard let root, buffer.frameLength > 0 else { return }
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        if level > 0.13 {
            if pending { generation += 1; pending = false; transcript = nil }
            silence = 0
            voiced = true
        } else {
            silence += seconds
            if silence > 1.2, voiced { reset() }
        }
        guard voiced || duration < 0.15 else {
            if !buffers.isEmpty { buffers.removeFirst() }
            buffers.append(buffer)
            return
        }
        duration += seconds
        if duration > 12 { buffers.removeAll(); return }
        buffers.append(buffer)
        guard voiced, !pending, silence >= 0.06,
              partial.contains(#/(?i)\bsearch\b/#),
              let samples = Self.samples(buffers) else { return }
        pending = true
        let id = generation
        Task { [weak self] in
            guard self?.generation == id else { return }
            let result = try? await LocalVoice.gemma.transcribe(samples, resources: root, keepWarm: true)
            guard let self, generation == id else { return }
            transcript = result
        }
    }

    func finish(_ apple: String) -> String {
        defer { reset() }
        guard let transcript, VoiceWorkflow.match(apple) == nil,
              VoiceWorkflow.match(transcript) == nil else { return apple }
        return Self.choose(apple: apple, gemma: transcript)
    }

    // Only substitute the query of an otherwise identical search. Preserve
    // workflows, dictation, cancellations, punctuation-sensitive and unrelated requests.
    static func choose(apple: String, gemma: String) -> String {
        guard let first = Commands.parseSpeech(apple), let second = Commands.parseSpeech(gemma),
              first.dropLast().elementsEqual(second.dropLast()), first.count <= 2,
              case .search(let original) = first.last, case .search(let proposed) = second.last,
              !original.isEmpty, !proposed.isEmpty, original != proposed else { return apple }
        if first.count == 2 {
            switch first[0] {
            case .launch, .shortcut("command t"): break
            default: return apple
            }
        }
        let a = original.lowercased().split(separator: " ")
        let b = proposed.lowercased().split(separator: " ")
        guard min(a.count,b.count) >= 3, abs(a.count-b.count) <= 1,
              a.filter({ $0.contains(where: \.isNumber) }) == b.filter({ $0.contains(where: \.isNumber) }),
              !original.contains(#/(?i)\b(not|never|without|don['’]t|instead|cancel)\b/#),
              !proposed.contains(#/(?i)\b(not|never|without|don['’]t|instead|cancel)\b/#),
              a.difference(from:b).count <= 3 else { return apple }
        return gemma
    }

    private static func samples(_ buffers: [AVAudioPCMBuffer]) -> [Float]? {
        guard let source = buffers.first?.format,
              let dest = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let converter = AVAudioConverter(from: source, to: dest) else { return nil }
        var result = [Float]()
        for buffer in buffers {
            guard buffer.format == source,
                  let out = AVAudioPCMBuffer(pcmFormat: dest, frameCapacity: AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16000 / source.sampleRate)) + 64) else { return nil }
            let sourceBuffer = Mutex<AVAudioPCMBuffer?>(buffer)
            var error: NSError?
            converter.convert(to: out, error: &error) { _, state in
                sourceBuffer.withLock { input in
                    state.pointee = input == nil ? .noDataNow : .haveData
                    defer { input = nil }
                    return input
                }
            }
            guard error == nil, let data = out.floatChannelData?[0] else { return nil }
            result.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(out.frameLength)))
        }
        return result
    }
}
