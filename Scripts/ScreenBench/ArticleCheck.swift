import SallyCore

// Use an isolated Chrome profile. The fixture checks both the DOM element
// and its exact selected text, separately from Sally's accessibility checks.
@main enum ArticleCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do { try await run() }
        catch { print("Article check stopped", error.localizedDescription); exit(1) }
    }

    @MainActor static func run() async throws {
        let pid = Int32(CommandLine.arguments[1])!
        let url = CommandLine.arguments[2]
        guard url.hasSuffix("/Scripts/ScreenBench/articles.html"),
              let chrome = NSRunningApplication(processIdentifier: pid), chrome.bundleIdentifier == "com.google.Chrome",
              let commands = Commands.parseSpeech("highlight the second paragraph"),
              commands == [.selectParagraph(2, page: false)] else { exit(2) }
        let controls = MacControls(pid: pid)
        try await Task.sleep(for: .seconds(1))
        if !chrome.isActive { _ = chrome.activate() }
        for _ in 0..<50 {
            if (try? controls.windowIdentity().document) == url { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let window = try controls.windowIdentity()
        guard window.document == url else { exit(2) }
        try controls.enablePageAccess()
        let target = Target(chrome, identity: window)
        let clipboard = NSPasteboard.general.changeCount
        func expect(_ status: String) async throws {
            for _ in 0..<16 {
                guard try controls.windowIdentity() == window else { exit(2) }
                let state = try controls.scan(in: window, planning: true, useCache: false)
                if state.excerpts.contains(status) { return }
                try await Task.sleep(for: .milliseconds(40))
            }
            throw SallyError("Missing fixture result " + status)
        }
        for index in 1...4 {
            if index > 1 {
                let state = try controls.scan(in: window, useCache: false)
                guard let next = state.targets.first(where: { $0.label.name == "Next example" }) else { exit(2) }
                try controls.pressPageButton(next.element, label: next.label, in: window)
            }
            try await expect("Example \(index)")
            do {
                try await target.execute(commands[0])
                guard index <= 2 else { throw SallyError("Clicked an unsafe target.") }
                try await expect("Selected \(index)")
                print("Verified paragraph 2 in example", index)
            } catch let error as ControlError {
                guard index > 2, error.localizedDescription.contains("safely highlight") else { throw error }
                try await expect("Example \(index)")
                print("Rejected unsafe target in example", index)
            }
        }
        guard NSPasteboard.general.changeCount == clipboard else { throw SallyError("Clipboard changed.") }
    }
}
