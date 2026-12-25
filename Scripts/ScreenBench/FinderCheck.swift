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
        if CommandLine.arguments.contains("--planner") {
            // Synthetic, text-only input. Only the expected folder may reach the executor.
            model.start()
            defer { model.shutdown() }
            for _ in 0..<300 where !model.ready { try await Task.sleep(for: .milliseconds(100)) }
            let phrase = "Let me see the files I downloaded"
            let screen = GoalScene(app: "Finder", title: "", controls: [])
            var conversation = Conversation(screen: screen)
            conversation.ask(phrase, screen: screen)
            guard model.ready, Commands.parseSpeech(phrase) == nil,
                  case let step = try await model.decide(conversation),
                  case let action = try GoalRequest(goal: phrase, screen: screen).move(for: step).action,
                  action == .folder(.downloads), !ActionPolicy.needsReview([action])
            else { throw SallyError("Planner did not select Downloads.") }
            try await execute([action], from: Target(.current))
            guard let finder = Target.foreground, finder.bundleIdentifier == "com.apple.finder",
                  try await Target(finder).locked().identity?.title == FileManager.default.displayName(atPath: NSHomeDirectory() + "/Downloads")
            else { throw SallyError("Could not verify planner result.") }
            print("PASS Glimmer → verified Downloads")
        }
        listening = true
        for phrase in ["open my downloads folder", "open Finder", "open downloads", "open Finder then open downloads", "open Downloads in Finder"] {
            guard VoiceWorkflow.match(phrase) == nil, Commands.parseSpeech(phrase) != nil else {
                throw SallyError("Unexpected route for " + phrase)
            }
            phase = .listening
            handlePartial(phrase)
            // Simulate the app changing while the recognizer finalizes the second Downloads request.
            if phrase == "open downloads" { spokenTarget = Target(.current) }
            handleSpeech(Heard(text: phrase, pointed: []), lastVoice: nil)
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
