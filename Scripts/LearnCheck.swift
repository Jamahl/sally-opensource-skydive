// Concatenate with LearnSession.swift using Scripts/learn-check.sh.
// No mic, global monitoring, screen capture, model inference or command execution.
@main enum LearnCheck {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let learn = LearnSession()
        try await learn.replay()
    }
}

extension LearnSession {
    func replay() async throws {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
        audio = true
        let tap = try await speech.prepare(for: file.processingFormat)
        let capture = clips.tap()
        let app = NSRunningApplication.current
        speech.onPartial = { [weak self] in self?.preview = $0 }
        speech.onCommand = { [weak self] in self?.record($0) }
        state = .recording
        start = .now
        firstWord = (0, "Practice", app.processIdentifier)
        frame = (0, app.processIdentifier, Data([1,2]))
        while file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 320)!
            try file.read(into: buffer)
            let time = AVAudioTime(sampleTime: file.framePosition, atRate: file.processingFormat.sampleRate)
            capture(buffer, time)
            tap(buffer, time)
            try await Task.sleep(for: .milliseconds(20))
        }
        add("Click", app: app, label: "Preview", point: CGPoint(x: 42,y: 55), command: "Click Preview")
        pause()
        precondition(state == .paused && rows.count == 1)
        let row = rows[0]
        precondition(row.heard.lowercased() == "open google chrome" && row.commands == "Click Preview")
        precondition(asset(row.screenshot) == Data([1,2]))
        let player = try AVAudioPlayer(data: asset(row.microphone)!)
        precondition(player.duration > 0.5 && player.duration <= 20)
        state = .recording
        preview = "private"
        pause(reason: "Protected", dropSpeech: true)
        stop()
        precondition(state == .review && rows.count == 1)
        discard()
        precondition(state == .setup && rows.isEmpty && asset(row.microphone) == nil)
        print("Passed speech replay, audio decoding, snapshot pairing, protected pause, review and discard")
    }
}
