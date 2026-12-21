// Synthetic end-to-end check. Run after AXFixture has installed its fake AX transport.
import AVFoundation
import Accelerate
attrs[window]!["AXChildren"] = [address, page]
let decoy = pageNode("AXButton", 350, "Show more", "https://example.org")
let intended = pageNode("AXButton", 250, "Show more", "https://example.org")
let sidebar = add(["AXRole":"AXGroup", "AXSubrole":"AXLandmarkComplementary", "AXChildren":[intended], "AXParent":page])
attrs[intended]!["AXParent"] = sidebar
attrs[page]!["AXParent"] = window
attrs[page]!["AXChildren"] = [siteSearch, userField, email, click, decoy, sidebar]
hitElement = intended
for field in [siteSearch, userField, email] { attrs[field]!["AXValue"] = nil }
attrs[click]!["AXTitle"] = "Preview"
cancelBeforeWrite = false
pressed = []
Task { @MainActor in
let speech = SpeechEngine()
let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
let format = file.processingFormat
var cached: ControlSnapshot?
var lastSound = 0.0
speech.onPartial = { _ in
    if cached == nil { cached = try? controller.snapshot() }
}
speech.onCommand = { text in
    let live = MacControls(pid: 99999999, cached: cached)
    cached = nil
    do {
        guard let actions = Commands.parseSpeech(text) else { print("Unmatched", text); exit(1) }
        for action in actions {
            switch action {
            case .fill(let label, let value): try live.fill(label, with: value)
            case .click(let label): try live.click(label)
            default: print("Unmatched", text); exit(1)
            }
        }
        print(text, "→ verified mock action in", Int((ProcessInfo.processInfo.systemUptime - lastSound) * 1000), "ms")
    } catch { print(error); exit(1) }
}
    do {
        let tap = try await speech.prepare(for: format)
        while file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * 0.04))!
            try file.read(into: buffer)
            try await Task.sleep(for: .milliseconds(40))
            var rms: Float = 0
            vDSP_rmsqv(buffer.floatChannelData![0], 1, &rms, vDSP_Length(buffer.frameLength))
            if rms > 0.0028 { lastSound = ProcessInfo.processInfo.systemUptime }
            tap(buffer, AVAudioTime(sampleTime: file.framePosition, atRate: format.sampleRate))
        }
        speech.stop()
        print("Email", attrs[email]!["AXValue"] ?? "", "Preview and sidebar clicks", pressed.count)
        guard (attrs[siteSearch]!["AXValue"] as? String)?.lowercased() == "blue shoes",
              (attrs[userField]!["AXValue"] as? String)?.lowercased() == "sam_lee",
              attrs[address]!["AXValue"] == nil,
              (attrs[email]!["AXValue"] as? String)?.lowercased() == "sam@example.com", pressed == [click, intended] else { exit(1) }
        exit(0)
    } catch { print(error); exit(1) }
}
RunLoop.main.run()
