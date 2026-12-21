import AVFoundation
import Accelerate
import Foundation

// Usage: say -v Samantha -o sample.aiff "Open Safari. [[slnc 1000]] Scroll down. [[slnc 1000]] Type a quick note for me. [[slnc 1100]] Stop listening. [[slnc 1700]]"
// Run this executable with sample.aiff as its first argument. No microphone or control permissions required.
@main struct SpeechCheck {
    @MainActor static func main() async throws {
        guard CommandLine.arguments.count == 2 else {
            print("Usage: SpeechCheck sample.aiff")
            exit(2)
        }
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
        let format = file.processingFormat
        let blockSize = AVAudioFrameCount(format.sampleRate * 0.040)
        let speech = SpeechEngine()
        let tap = try await speech.prepare(for: format)
        var commands: [String] = []
        var partials = 0
        var lastSound = 0.0
        let start = ContinuousClock.now
        speech.onPartial = { _ in partials += 1 }
        speech.onError = { message in print(message); exit(1) }
        speech.onCommand = { text in
            let duration = (ContinuousClock.now - start - Duration.seconds(lastSound))
            commands.append(text.lowercased())
            print(text, duration.formatted(.units(allowed: [.milliseconds])))
        }
        while file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: blockSize)!
            try file.read(into: buffer)
            let elapsed = Double(file.framePosition) / format.sampleRate
            try await Task.sleep(until: start.advanced(by: .seconds(elapsed)), clock: .continuous)
            // Measure the delivered block before reading ahead to avoid skew from asynchronous callbacks.
            var rms: Float = 0
            vDSP_rmsqv(buffer.floatChannelData![0], 1, &rms, vDSP_Length(buffer.frameLength))
            if rms > 0.0028 { lastSound = elapsed }
            tap(buffer, AVAudioTime(sampleTime: file.framePosition, atRate: format.sampleRate))
        }
        speech.stop()
        try await Task.sleep(for: .milliseconds(200))
        precondition(partials > 0, "No partials received.")
        let expected = switch file.url.lastPathComponent {
        case "browser.aiff": ["open google chrome", "open a new tab", "next tab", "open a new tab", "scroll down", "stop listening"]
        case "section.aiff": ["click on the first article in the newest section", "click the first article in the newest section"]
        case "desktop.aiff": ["close the settings notification", "read that notification", "close it"]
        case "search.aiff": ["search for the best decision models"]
        case "paragraph.aiff": ["highlight the first paragraph", "highlight the second paragraph", "highlight the second sentence in the third paragraph", "can you get rid of that banner"]
        case "spatial.aiff": ["click alpha", "the one underneath that", "click the magnifying glass"]
        default: ["open safari", "scroll down", "type a quick note for me", "stop listening"]
        }
        // Apple's recognizer can emit either spelling for this spoken ordinal.
        let normalized = commands.map { $0 == "highlight the 2nd paragraph" ? "highlight the second paragraph" : $0 }
        precondition(normalized == expected, "Unexpected commands: \(commands)")
        print("Verified \(partials) partials and \(commands.count) final commands.")
    }
}
