import AppKit
import SallyCore

/// Use a separate process so macOS performs the real cross-app Accessibility hit test.
/// Restrict every press to this fixture's PID, even if another prompt is on screen.
@main struct PromptCheck {
    @MainActor static func main() async throws {
        if CommandLine.arguments.last == "--alert" {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()
            let alert = NSAlert()
            alert.messageText = CommandLine.arguments[1]
            alert.informativeText = "Checking Cancel on a temporary local dialog."
            alert.addButton(withTitle: "Continue")
            alert.addButton(withTitle: "Cancel")
            alert.window.level = .floating
            alert.window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            alert.window.orderFrontRegardless()
            exit(alert.runModal() == .alertSecondButtonReturn ? 0 : 1)
        }
        for phrase in ["close devon notification", "close that Antigravity notification", "close that anti gravity notification",
                       "press cancel on the screen", "clear that notification", "clear the Devin notification",
                       "press cancel on that notification", "press cancel on that notifcation",
                       "press cancel on the notification for the app update", "press cancel on the Devin update notification"] {
            print("Testing", phrase)
            try await check(phrase)
        }
    }

    @MainActor static func check(_ phrase: String) async throws {
        let child = Process()
        child.executableURL = Bundle.main.executableURL
        child.arguments = [phrase.contains("gravity") ? "Antigravity" : "Devin", "--alert"]
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        try await Task.sleep(for: .seconds(1))
        guard child.isRunning, let actions = Commands.parseSpeech(phrase), actions.count == 1,
              let action = actions.first, PromptPress.handles(action)
        else { throw SallyError("Fixture or parser unavailable.") }
        if phrase.contains("Devin") {
            do {
                _ = try await PromptPress.resolve(.dismissNotification("unrelated"), onlyOwner: child.processIdentifier)
                throw SallyError("Dismissed the wrong app.")
            } catch let error as SallyError where error.localizedDescription.hasPrefix("No matching") {}
            do {
                _ = try await PromptPress.resolve(.pressPrompt("cancel", in: "unrelated"), onlyOwner: child.processIdentifier)
                throw SallyError("Pressed Cancel for the wrong app.")
            } catch is PromptMissing {}
        }
        _ = try await PromptPress.resolve(action, onlyOwner: child.processIdentifier, appNames: { ["Devin", "Antigravity"] })
        for _ in 0..<20 where child.isRunning { try await Task.sleep(for: .milliseconds(25)) }
        guard !child.isRunning, child.terminationStatus == 0 else { throw SallyError("Wrong alert result.") }
        print("Verified Cancel on the floating native dialog", phrase)
    }
}
