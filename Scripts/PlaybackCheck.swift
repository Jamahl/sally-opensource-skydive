import AVFoundation
import Accelerate

// File-only test of the input to SpeechAnalyzer. Hardware echo cancellation
// is tested separately with a live microphone and speaker level measurements.
@main struct PlaybackCheck {
    @MainActor static func main() async throws {
        let voice = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
        let residual = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[2]))
        let rate = voice.processingFormat.sampleRate
        let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | 9)!
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channelLayout: layout)
        let speech = SpeechEngine()
        var output = [String]()
        speech.onCommand = { output.append($0.lowercased()) }
        speech.onError = { print($0); exit(1) }
        let tap = try await speech.prepare(for: format, filtered: true)
        let frames = AVAudioFrameCount(rate * 0.04)
        let start = ContinuousClock.now
        var offset: AVAudioFramePosition = 0
        for file in [residual, voice] {
            let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)!
            while file.framePosition < file.length {
                try file.read(into: input)
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
                buffer.frameLength = input.frameLength
                let samples = input.floatChannelData![0]
                let channels = buffer.floatChannelData!
                // A loud signal on the extra channels must not leak into channel zero.
                var gain: Float = file === voice ? 0.15 : 0.0001
                vDSP_vsmul(samples, 1, &gain, channels[0], 1, vDSP_Length(input.frameLength))
                for k in 1..<9 { channels[k].update(from: samples, count: Int(input.frameLength)) }
                try await Task.sleep(until: start.advanced(by: .seconds(Double(offset) / rate)), clock: .continuous)
                tap(buffer, AVAudioTime(sampleTime: offset, atRate: rate))
                offset += AVAudioFramePosition(input.frameLength)
            }
        }
        try await Task.sleep(for: .milliseconds(250))
        speech.stop()
        precondition(output == ["open safari", "scroll down", "type a quick note for me", "stop listening"],
                     "Unexpected filtered speech \(output)")
        print("Verified residual suppression and four quieter commands")
    }
}
