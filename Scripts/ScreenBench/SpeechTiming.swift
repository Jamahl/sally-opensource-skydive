// Offline probe. Feed generated speech in 20 ms blocks, recording when Sally
// can first parse the *eventual* action. This code never runs that action.
import AVFoundation
import Accelerate
import SallyCore

@main struct SpeechTiming {
    @MainActor static func main() async throws {
        let speech = SpeechEngine()
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
        let format = file.processingFormat
        let tap = try await speech.prepare(for: format)
        let bufferSize = AVAudioFrameCount(format.sampleRate * 0.020)
        let start = ContinuousClock.now
        var lastSound = start
        var revisions = [(ContinuousClock.Instant, String, [Action]?)]()
        var count = 0
        func ms(_ delta: Duration) -> Int { Int(delta / .milliseconds(1)) }
        speech.onPartial = { text in
            revisions.append((.now, text, Commands.parseSpeech(text)))
        }
        speech.onError = { message in print(message); exit(2) }
        speech.onCommand = { text in
            let now = ContinuousClock.now
            let final = Commands.parseSpeech(text)
            let stable = revisions.reversed().prefix { final != nil && $0.2 == final }.last
            let wrong = revisions.filter { $0.2 != nil && $0.2 != final }
            count += 1
            let preview = stable.map { String(ms($0.0 - lastSound)) } ?? "none"
            let lead = stable.map { String(ms(now - $0.0)) } ?? "none"
            print([String(count), text, String(ms(now - lastSound)), preview, lead,
                   String(revisions.count), wrong.first?.1 ?? "-", String(final != nil),
                   String(describing: final)].joined(separator:"\t"))
            revisions.removeAll()
        }
        while file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: bufferSize)!
            try file.read(into: buffer)
            let elapsed = Double(file.framePosition) / format.sampleRate
            try await Task.sleep(until: start.advanced(by: .seconds(elapsed)), clock: .continuous)
            var rms: Float = 0
            vDSP_rmsqv(buffer.floatChannelData![0], 1, &rms, vDSP_Length(buffer.frameLength))
            if rms > 0.0028 { lastSound = .now }
            tap(buffer, AVAudioTime(sampleTime: file.framePosition, atRate: format.sampleRate))
        }
        speech.stop()
    }
}
