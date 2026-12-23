import SallyCore

@main struct ParagraphCheck {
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
              url.hasSuffix("/Sally-Paragraph-Practice.html") else { exit(2) }
        let controls = MacControls(pid: pid)
        try await Task.sleep(for: .seconds(1))
        if !chrome.isActive { _ = chrome.activate() }
        for _ in 0..<50 {
            if (try? controls.windowIdentity().document) == url { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let window = try controls.windowIdentity()
        guard window.document == url else { throw SallyError("Missing isolated fixture.") }
        let target = Target(chrome, identity: window)
        let requested = ContinuousClock.now
        try controls.enablePageAccess()
        let clipboard = NSPasteboard.general.changeCount
        let opening = try await target.paragraph(1)
        guard opening == "The rain stopped." else { throw SallyError("Wrong article opening.") }
        let request = "Can you get rid of that banner and highlight the first paragraph?"
        guard VoiceWorkflow.match(request) == nil, let instruction = Commands.parseSpeech(request),
              Commands.parse(request) == instruction,
              instruction == [.dismissOverlay("banner"), .selectParagraph(1, page: false)] else {
            throw SallyError("Didn’t recognize the combined banner and paragraph command.")
        }
        let session = Session()
        func submit(_ command: String) async throws {
            guard VoiceWorkflow.match(command) == nil, try controls.windowIdentity() == window else { exit(2) }
            session.beginTyping()
            session.handleTyped(command)
            for _ in 0..<160 {
                try await Task.sleep(for: .milliseconds(15))
                guard try controls.windowIdentity() == window else { throw SallyError("Lost the fixture.") }
                if case .message(_, let detail, let error) = session.phase {
                    guard !error else { throw SallyError(detail) }
                    return
                }
            }
            throw SallyError("Command sequence did not complete.")
        }
        try await submit(request)
        // The page's selectionchange handler and Chrome's accessibility tree
        // can update at different times. Poll the fixture, never repeat a click.
        func expect(_ result: String) async throws {
            for _ in 0..<16 {
                guard try controls.windowIdentity() == window else { throw SallyError("Lost the fixture.") }
                let snapshot = try controls.scan(in: window, planning: true, useCache: false)
                if !snapshot.excerpts.contains("Support local reporting"), snapshot.excerpts.contains(result) { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw SallyError("The practice page did not report " + result)
        }
        try await expect("Selected paragraph 1")
        print("Dismissed support banner and selected paragraph 1 via Session")
        try await submit("now the next one")
        try await expect("Selected paragraph 2")
        try await submit("highlight the previous paragraph")
        try await expect("Selected paragraph 1")
        try await submit("show recent commands")
        guard case .message(_, let history, false) = session.phase,
              history.contains("paragraph 2"), history.contains("paragraph 1") else {
            throw SallyError("Missing command context.")
        }
        try await submit("clear recent commands")
        try await submit("show recent commands")
        guard case .message(_, "No recent commands.", false) = session.phase else {
            throw SallyError("Command context was not cleared.")
        }
        print("Verified paragraph follow-ups, memory display and clearing via Session")
        let phrases = ["highlight the second paragraph",
                       "highlight the third paragraph", "select the fourth paragraph",
                       "select the fifth paragraph", "highlight the sixth paragraph"]
        func verify(_ phrase: String, _ result: String) async throws {
            guard let commands = Commands.parseSpeech(phrase), commands.count == 1,
                  try controls.windowIdentity() == window else { exit(2) }
            switch commands[0] {
            case .selectParagraph, .selectText: break
            default: throw SallyError("Unexpected action for " + phrase)
            }
            let start = ContinuousClock.now
            try await target.execute(commands[0])
            let elapsed = ContinuousClock.now - start
            // The fixture independently checks the selected DOM node and
            // all its text, even when two paragraphs read identically.
            try await expect(result)
            print(result, elapsed.formatted(.units(allowed: [.milliseconds])))
        }
        for (index, phrase) in phrases.enumerated() {
            try await verify(phrase, "Selected paragraph \(index + 2)")
        }
        // Simulate the user speaking while Chrome supplies character bounds.
        try await Task.sleep(until: requested.advanced(by: .milliseconds(2450)), clock: .continuous)
        try await verify("highlight the second sentence in the third paragraph", "Selected sentence 2 in paragraph 3")
        try await verify("select from baker to sign in the second sentence of the third paragraph", "Selected baker to sign")
        try await verify("select from old jetty to the swell", "Selected jetty to swell")
        do {
            try await target.execute(.selectText("from bell to water"))
            throw SallyError("Ambiguous range was accepted.")
        } catch let error as ControlError {
            guard error.localizedDescription.contains("several paragraphs") else { throw error }
        }
        do {
            try await target.execute(.selectParagraph(7, page: true))
            throw SallyError("Link-only paragraph was activated.")
        } catch let error as ControlError {
            guard error.localizedDescription.contains("safely highlight") else { throw error }
        }
        guard try controls.windowIdentity() == window, NSPasteboard.general.changeCount == clipboard else {
            throw SallyError("The document or clipboard changed.")
        }
        print("Verified article targeting, all selections, link safety and unchanged clipboard.")
    }
}
