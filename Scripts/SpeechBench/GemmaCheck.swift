// Replay generated clips only. No microphone, workflow execution, or app control.
import AVFoundation
import Accelerate
import SallyCore

@main struct GemmaCheck {
    @MainActor static func main() async throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1])
        let speech = SpeechEngine()
        let gemma = GemmaSpeech()
        let left = "Open Google Chrome and search for the bastard decision models"
        let right = "Open Google Chrome and search for the best decision models"
        precondition(GemmaSpeech.choose(apple: left, gemma: right) == right)
        for pair in [(left, "Click Send"), ("Stop listening", right), ("Type search for blue shoes", right),
                     (left, right + " then click Send"), ("Search for flights to Perth", "Search for hotels in Japan"),
                     ("Search for 10 laptops in Perth", "Search for 20 laptops in Perth")] {
            precondition(GemmaSpeech.choose(apple: pair.0, gemma: pair.1) == pair.0)
        }
        let warmFile = try AVAudioFile(forReading: URL(fileURLWithPath:"work/asr/phrases/Karen-2.wav"))
        let audio = AVAudioPCMBuffer(pcmFormat: warmFile.processingFormat, frameCapacity: AVAudioFrameCount(warmFile.length))!
        try warmFile.read(into: audio)
        let warm = try await LocalVoice.gemma.transcribe(Array(UnsafeBufferPointer(start: audio.floatChannelData![0], count: Int(audio.frameLength))), resources: base, keepWarm: true)
        print("Local audio model loaded", warm.count)
        gemma.start(resources: base)
        var ready = 0
        for index in [2,4,2,4] {
            let file = try AVAudioFile(forReading: URL(fileURLWithPath:"work/asr/phrases/Karen-\(index).wav"))
            let format = file.processingFormat
            let tap = try await speech.prepare(for: format)
            var partial = ""
            var finals = 0
            var lastSound = ContinuousClock.now
            speech.onPartial = { partial = $0 }
            speech.onAudio = { audio,level,_ in gemma.observe(audio, level:level, partial:partial) }
            speech.onCommand = { apple in
                finals += 1
                let result = gemma.transcript
                if result != nil { ready += 1 }
                let start = ContinuousClock.now
                let decision = gemma.finish(apple)
                print("selection ms", (ContinuousClock.now - start) / .milliseconds(1), "after speech ms", (ContinuousClock.now - lastSound) / .milliseconds(1))
                print(index, apple, "|", result ?? "fallback", "|", decision)
            }
            let start = ContinuousClock.now
            while file.framePosition < file.length {
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 320)!
                try file.read(into: buffer)
                try await Task.sleep(until: start.advanced(by:.seconds(Double(file.framePosition)/format.sampleRate)), clock:.continuous)
                var rms: Float = 0
                vDSP_rmsqv(buffer.floatChannelData![0], 1, &rms, vDSP_Length(buffer.frameLength))
                if rms > 0.0028 { lastSound = .now }
                tap(buffer, AVAudioTime(hostTime: 0))
            }
            speech.stop()
            precondition(finals == 1 && gemma.transcript == nil)
        }
        await LocalVoice.gemma.stop()
        print("Gemma on time",ready,"/ 4")
        if ready == 0 { exit(2) }
    }
}
