import SallyCore
import AVFoundation
import Accelerate

@main struct ChromeCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do { try await run() }
        catch { print("Check stopped", error.localizedDescription); exit(1) }
    }
    @MainActor static func run() async throws {
        let pid = Int32(CommandLine.arguments[1])!
        let url = CommandLine.arguments[2]
        guard let chrome = NSRunningApplication(processIdentifier: pid), chrome.bundleIdentifier == "com.google.Chrome",
              (CGSessionCopyCurrentDictionary() as? [String:Any])?["CGSSessionScreenIsLocked"] as? Bool != true else { exit(2) }
        let controls = MacControls(pid: pid)
        let root = AXUIElementCreateApplication(pid)
        _ = root.read("AXRole")
        AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        func check() throws -> WindowIdentity {
            let w = try controls.windowIdentity()
            guard w.title?.hasPrefix("Sally · Target practice") == true, w.document == url else {
                print("Not on isolated practice page")
                exit(2)
            }
            return w
        }
        let speech = SpeechEngine()
        let voice = try AVAudioFile(forReading: URL(fileURLWithPath: "work/liquid/sidebar.aiff"))
        let format = voice.processingFormat
        let tap = try await speech.prepare(for: format)
        var heard: String?
        var lastSound = ContinuousClock.now
        speech.onCommand = { heard = $0 }
        while voice.framePosition < voice.length && heard == nil {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * 0.04))!
            try voice.read(into: buffer)
            try await Task.sleep(for: .milliseconds(40))
            var rms: Float = 0
            vDSP_rmsqv(buffer.floatChannelData![0], 1, &rms, vDSP_Length(buffer.frameLength))
            if rms > 0.0028 { lastSound = .now }
            tap(buffer, AVAudioTime(sampleTime: voice.framePosition, atRate: format.sampleRate))
        }
        speech.stop()
        guard let heard, heard.lowercased().replacing(" ", with: "").hasPrefix("clickshowmoreinthesidebar") else { exit(3) }
        print("Speech delivered", ContinuousClock.now - lastSound)
        // This test owns a separate profile. Acquire focus once, before binding
        // any action to the fixture. A change after binding cancels the run.
        if !chrome.isActive {
            guard chrome.activate() else { exit(2) }
            try await Task.sleep(for: .milliseconds(100))
            print("Included test browser activation")
        }
        var tests = [(heard,"Sidebar · Show more"),
                     ("click Show more in the main content","Main content · Show more"),
                     ("click Preview next to Invoice","Invoice · Preview"),
                     ("click Open dialog","Opened the practice dialog"),
                     ("cancel that pop-up","Dialog · Cancel"),
                     ("click Show more", "Sidebar · Show more"),
                     ("click Preview", "Invoice · Preview")]
        if ProcessInfo.processInfo.environment["SALLY_DIALOG_BENCH"] == "1" { tests = Array(tests[3...4]) }
        let replies = ["click Show more": "the one in the sidebar", "click Preview": "the one next to Invoice"]
        let passes = Int(CommandLine.arguments.dropFirst(3).first ?? "1") ?? 1
        guard (1...10).contains(passes) else { exit(2) }
        // Exercise Session's actual question lifetime, approval and dispatch between
        // two finalized commands. Run only the known fixture requests, never workflows.
        let session = Session()
        func submit(_ command: String, expecting initial: WindowIdentity) async throws -> String {
            guard VoiceWorkflow.match(command) == nil, try check() == initial,
                  NSWorkspace.shared.frontmostApplication == chrome else { exit(2) }
            session.beginTyping()
            session.handleTyped(command)
            for _ in 0..<200 {
                if case .message(let title, let detail, let error) = session.phase {
                    if error { print(title, detail); exit(3) }
                    return title
                }
                try await Task.sleep(for: .milliseconds(5))
            }
            print("Session did not finish", command)
            exit(3)
        }
        var count = 0
        for (phrase, expected) in Array(repeating: tests, count: passes).joined() {
            let initial = try check()
            // Alternate cold and precomputed clicks on the same local button.
            let preview = SpeechPreview()
            let target = Target(chrome)
            let prepared = phrase == "click Open dialog" && (count / tests.count).isMultiple(of: 2)
            if prepared {
                let preparation = ContinuousClock.now
                preview.prime(target, revision: ScreenRevision(), model: session.model)
                preview.update("click Preview", target: target, model: session.model)
                try await Task.sleep(for: .milliseconds(100))
                preview.update(phrase, target: target, model: session.model)
                for _ in 0..<80 {
                    if preview.snapshot(for: target)?.complete == true, preview.actions(for: phrase) != nil { break }
                    try await Task.sleep(for: .milliseconds(10))
                }
                guard preview.actions(for: "click Preview") == nil, preview.actions(for: phrase) == [.click("Open dialog")],
                      preview.snapshot(for: target)?.window == initial, try check() == initial else { exit(4) }
                print("Prepared corrected partial without dispatch", ContinuousClock.now - preparation)
            }
            let scoped = MacControls(pid:pid, expected:initial, cached:preview.snapshot(for: target))
            preview.clear()
            guard preview.snapshot(for: target) == nil else { exit(4) }
            guard let actions = Commands.parseSpeech(phrase), actions.count == 1, case .click(let name) = actions[0] else {exit(3)}
            let start = ContinuousClock.now
            if let answer = replies[phrase] {
                let question = try await submit(phrase, expecting: initial)
                guard question.hasPrefix("Which"), try check() == initial else { exit(1) }
                print("Clarified", question, "→", answer)
                _ = try await submit(answer, expecting: initial)
            } else {
                try scoped.click(name)
            }
            let sent = ContinuousClock.now
            for _ in 0..<35 {
                let title = try check().title ?? ""
                if title.contains(expected) && title.contains("\(count + 1) total") {
                    if count == 0 { print("Last audible block to verified response", ContinuousClock.now - lastSound) }
                    count += 1
                    print(prepared ? "prepared" : "cold", phrase, "sent",sent-start,"verified", ContinuousClock.now-start)
                    break
                }
                try await Task.sleep(for:.milliseconds(10))
            }
            let title = try check().title ?? ""
            guard title.contains(expected) && title.contains("\(count) total") else {exit(3)}
        }
        if count != tests.count * passes {exit(1)}
        print("Verified", count, "individual clicks")
        let original = try check()
        do {
            try MacControls(pid: pid, expected: original).click("Show more in the footer")
            exit(1)
        } catch is ControlError {
            try await Task.sleep(for: .milliseconds(100))
            guard try check() == original else { exit(1) }
            print("Missing footer left both Show more controls untouched")
        }
    }
}
