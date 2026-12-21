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
            alert.messageText = "Sally test only"
            alert.informativeText = "Checking Cancel on a temporary local dialog."
            alert.addButton(withTitle: "Continue")
            alert.addButton(withTitle: "Cancel")
            alert.window.level = .floating
            alert.window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            alert.window.orderFrontRegardless()
            exit(alert.runModal() == .alertSecondButtonReturn ? 0 : 1)
        }
        let child = Process()
        child.executableURL = Bundle.main.executableURL
        child.arguments = ["--alert"]
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        try await Task.sleep(for: .seconds(1))
        guard child.isRunning, Commands.parseSpeech("Press Cancel on that notification") == [.cancelPrompt]
        else { throw SallyError("Fixture or parser unavailable.") }
        try await PromptCancel.run(onlyOwner: child.processIdentifier)
        for _ in 0..<20 where child.isRunning { try await Task.sleep(for: .milliseconds(25)) }
        guard !child.isRunning, child.terminationStatus == 0 else { throw SallyError("Wrong alert result.") }
        print("Verified Cancel on the floating native dialog")
    }
}
