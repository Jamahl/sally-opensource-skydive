import SallyCore

// Runs only in the isolated, offline Chrome process started by search.sh.
@main struct SearchCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do { try await run() }
        catch { print("Search check stopped", error.localizedDescription); exit(1) }
    }

    @MainActor static func run() async throws {
        guard let pid = Int32(CommandLine.arguments[1]),
              let chrome = NSRunningApplication(processIdentifier: pid),
              chrome.bundleIdentifier == "com.google.Chrome", AXIsProcessTrusted() else { exit(2) }
        let controls = MacControls(pid: pid)
        let session = Session()
        if !chrome.isActive { _ = chrome.activate() }
        for _ in 0..<60 {
            if chrome.isActive, (try? controls.windowIdentity().document) == CommandLine.arguments[2] { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        func submit(_ phrase: String, from document: String) async throws {
            guard VoiceWorkflow.match(phrase) == nil, try controls.windowIdentity().document == document,
                  NSWorkspace.shared.frontmostApplication == chrome else { throw SallyError("Fixture lost focus.") }
            session.beginTyping()
            session.handleTyped(phrase)
            for _ in 0..<200 {
                if case .message(let title, let detail, let error) = session.phase {
                    guard !error else { throw SallyError(detail) }
                    print(phrase, title)
                    return
                }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw SallyError("Command did not finish automatically.")
        }
        func verify(_ terms: String) async throws -> String {
            for _ in 0..<100 {
                if let doc = try controls.windowIdentity().document,
                   let url = URLComponents(string: doc.replacingOccurrences(of: "+", with: "%20")),
                   url.host == "www.google.com", url.path == "/search",
                   url.queryItems?.filter({ $0.name == "q" }).map(\.value) == [terms] {
                    print("Verified Google query", terms)
                    return doc
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw SallyError("No matching Google query in the active tab.")
        }
        let fixture = CommandLine.arguments[2]
        guard let focused = asElement(controls.app.read("AXFocusedUIElement")),
              Node(focused)?.label?.isAddressBar == true,
              focused.read("AXValue") as? String == "untouched" else { throw SallyError("Page field missing.") }
        try await submit("search for cafés and tea", from: fixture)
        let first = try await verify("cafés and tea")
        try await submit("open a new tab", from: first)
        for _ in 0..<50 {
            if try controls.windowIdentity().document == "chrome://newtab/" { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await submit("search for the best decision models", from: "chrome://newtab/")
        let second = try await verify("the best decision models")
        try await submit("open a new tab and search for example.com", from: second)
        _ = try await verify("example.com")
    }
}
