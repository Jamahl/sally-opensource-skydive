// Read only synthetic files. Never open the mic, a model server or an action executor.
import AVFoundation
import Accelerate
import SallyCore

@main struct Compare {
    static func normalize(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    @MainActor static func main() async throws {
        let args = CommandLine.arguments
        let rows = try String(contentsOfFile: "cases.tsv", encoding: .utf8).split(separator: "\n")
        let speech = SpeechEngine()
        let verbs = ["Open Apps", "Open", "Type", "Type in", "Click on", "Search for", "Highlight",
                     "Close", "Open a new tab", "Press Enter", "Go back", "Play video", "Pause video"]
        let extra = args.last == "--commands" ? verbs : []
        var tap: AVAudioNodeTapBlock?
        var partials = [String](), finals = [String]()
        var lastSound = ContinuousClock.now
        var latency = 0
        speech.onError = { print($0); exit(1) }
        speech.onPartial = { partials.append($0) }
        speech.onCommand = {
            finals.append($0)
            latency = Int((ContinuousClock.now - lastSound) / .milliseconds(1))
        }
        #if PARAKEET
        ggml_backend_load_all()
        guard let model = parakeet_init_from_file_with_params(args[1], parakeet_context_default_params()) else { exit(2) }
        defer { parakeet_free(model) }
        #else
        let useWhisper = args.count > 1 && !args[1].hasPrefix("--")
        if useWhisper { ggml_backend_load_all() }
        let whisper = useWhisper ? whisper_init_from_file_with_params(args[1], whisper_context_default_params()) : nil
        if useWhisper && whisper == nil { exit(2) }
        defer { if let whisper { whisper_free(whisper) } }
        #endif
        for row in rows {
            let parts = row.split(separator: "\t").map(String.init)
            let file = try AVAudioFile(forReading: URL(fileURLWithPath: parts[0]))
            let format = file.processingFormat
            precondition(format.sampleRate == 16000 && format.channelCount == 1)
            partials = []; finals = []; latency = 0
            #if PARAKEET
            let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))!
            try file.read(into: audio)
            // Simulate delivery in 20 ms blocks. Parakeet provides no partials in
            // this mode, so the detector uses Sally's default silence threshold.
            var frames = Int(audio.frameLength)
            var endpointMS = 0
            if args.contains("--endpoint") {
                let pause = SpeechEndpoint()
                var lastVoiced = 0
                for offset in stride(from: 0, to: frames, by: 320) {
                    let size = min(320, frames - offset)
                    var rms: Float = 0
                    vDSP_rmsqv(audio.floatChannelData![0] + offset, 1, &rms, vDSP_Length(size))
                    if rms > 0.0028 { lastVoiced = offset + size }
                    if pause.observe(db: 20 * log10(max(0.00001, Double(rms))), duration: Double(size)/16000),
                       pause.consume() {
                        frames = offset + size
                        endpointMS = (frames - lastVoiced) / 16
                        break
                    }
                }
                precondition(endpointMS > 0, "Missing endpoint for " + parts[0])
            }
            var config = parakeet_full_default_params(PARAKEET_SAMPLING_GREEDY)
            config.no_context = true
            let start = ContinuousClock.now
            guard parakeet_full(model, config, audio.floatChannelData![0], Int32(frames)) == 0 else { exit(3) }
            latency = endpointMS + Int((ContinuousClock.now - start) / .milliseconds(1))
            finals = [(0..<parakeet_full_n_segments(model)).map { String(cString: parakeet_full_get_segment_text(model, $0)) }.joined()]
            #else
            if let whisper {
                let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))!
                try file.read(into: audio)
                var config = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
                config.print_progress = false
                config.print_realtime = false
                config.no_context = true
                config.no_timestamps = true
                config.greedy.best_of = 1
                let start = ContinuousClock.now
                let hints = args.count > 2 ? SpeechEngine.hints(adding: extra).joined(separator: args.contains("--plain") ? " " : ", ") : ""
                let code = hints.withCString { prompt in
                    if !hints.isEmpty { config.initial_prompt = prompt }
                    return whisper_full(whisper, config, audio.floatChannelData![0], Int32(audio.frameLength))
                }
                guard code == 0 else { exit(3) }
                latency = Int((ContinuousClock.now - start) / .milliseconds(1))
                finals = [(0..<whisper_full_n_segments(whisper)).map { String(cString: whisper_full_get_segment_text(whisper, $0)) }.joined()]
            } else {
                if tap == nil { tap = try await speech.prepare(for: format, vocabulary: extra) }
                let start = ContinuousClock.now
                while file.framePosition < file.length {
                    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 320)!
                    try file.read(into: buffer)
                    try await Task.sleep(until: start.advanced(by: .seconds(Double(file.framePosition)/16000)), clock: .continuous)
                    var rms: Float = 0
                    vDSP_rmsqv(buffer.floatChannelData![0], 1, &rms, vDSP_Length(buffer.frameLength))
                    if rms > 0.0028 { lastSound = .now }
                    tap!(buffer, AVAudioTime(sampleTime: file.framePosition, atRate: 16000))
                }
                // Let natural finalization finish without borrowing speech from the next sample.
                if args.contains("--natural") {
                    for _ in 0..<60 where finals.isEmpty {
                        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 320)!
                        silence.frameLength = 320
                        vDSP_vclr(silence.floatChannelData![0], 1, 320)
                        tap!(silence, AVAudioTime(hostTime: 0))
                        try await Task.sleep(for: .milliseconds(20))
                    }
                }
            }
            #endif
            let text = finals.joined(separator: " | ").trimmingCharacters(in: .whitespacesAndNewlines)
            let expected = normalize(parts[1])
            let correct = finals.count == 1 && normalize(text) == expected
            let preview = partials.contains { normalize($0) == expected }
            let action = Commands.parseSpeech(text)
            print([parts[0], parts[1], text, String(latency), String(correct), String(preview),
                   String(describing: action), partials.joined(separator: " → ")].joined(separator: "\t"))
            fflush(stdout)
        }
        speech.stop()
    }
}
