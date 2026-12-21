import AppKit
import SallyCore

@main enum FinderCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        let previous = NSWorkspace.shared.frontmostApplication
        defer {
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" { previous?.activate() }
        }
        do { try await Session().checkFinder() }
        catch { print("FAIL", error.localizedDescription); exit(1) }
    }
}

extension Session {
    func checkFinder() async throws {
        listening = true
        for phrase in ["open my downloads folder", "open Finder", "open downloads", "open Finder then open downloads", "open Downloads in Finder"] {
            guard VoiceWorkflow.match(phrase) == nil, Commands.parseSpeech(phrase) != nil else {
                throw SallyError("Unexpected route for " + phrase)
            }
            phase = .listening
            handleSpeech(phrase, final: false)
            // Simulate the app changing while the recognizer finalizes the second Downloads request.
            if phrase == "open downloads" { spokenTarget = Target(.current) }
            handleSpeech(phrase, final: true)
            for _ in 0..<150 {
                if case .message(_, let detail, let error) = phase {
                    if error { throw SallyError(phrase + " — " + detail) }
                    break
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            guard case .message(_, _, false) = phase,
                  let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.apple.finder",
                  let window = try await Target(app).locked().identity,
                  phrase == "open Finder" || window.title == FileManager.default.displayName(atPath: NSHomeDirectory() + "/Downloads")
            else { throw SallyError("Unverified Finder result for " + phrase) }
            print("PASS", phrase)
        }
    }
}
