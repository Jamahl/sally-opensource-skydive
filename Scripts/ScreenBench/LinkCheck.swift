import SallyCore

// The sandbox profile blocks external navigation. Never write the system clipboard.
@main struct LinkCheck {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        guard let pid = Int32(CommandLine.arguments[1]), let chrome = NSRunningApplication(processIdentifier: pid),
              chrome.bundleIdentifier == "com.google.Chrome", AXIsProcessTrusted() else { exit(2) }
        let start = CommandLine.arguments[2]
        let destination = start + "story-two"
        let controls = MacControls(pid: pid)
        if !chrome.isActive { _ = chrome.activate() }
        func wait(_ message: String, until ready: () -> Bool) async throws {
            for _ in 0..<80 {
                if ready() { print("PASS", message); return }
                try await Task.sleep(for: .milliseconds(25))
            }
            throw SallyError(message)
        }
        for _ in 0..<100 {
            if (try? controls.windowIdentity().document) == start { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard (try? controls.windowIdentity().document) == start else {
            print("Fixture unavailable", chrome.isActive, AXIsProcessTrusted(), (try? controls.windowIdentity().document) == nil)
            if let doc = try? controls.windowIdentity().document, doc.hasPrefix("file:") { print(doc, start) }
            exit(1)
        }
        try controls.enablePageAccess()
        let app = Target(chrome)
        func perform(_ phrase: String) async throws -> URL? {
            guard case .linkEffect(let effect, let rank, let order, let section) = Commands.parseSpeech(phrase)?.first,
                  try controls.windowIdentity().document == start else { throw SallyError("Unexpected command or tab") }
            return try await app.locked().performLink(effect, position: rank, order: order, section: section)
        }
        do {
            guard let edit = Commands.parseSpeech("replace the second Tuesday with Friday")?.first,
                  let field = asElement(controls.app.read("AXFocusedUIElement")) else { throw SallyError("Missing test field") }
            try await app.locked().execute(edit)
            guard field.read("AXValue") as? String == "🙂 Tuesday and Friday" else { throw SallyError("Incorrect range") }
            print("PASS exact replacement")
            guard try await perform("copy the second link address")?.absoluteString == destination else {
                throw SallyError("Wrong address")
            }
            print("PASS copy target")
            _ = try await perform("hover over the second link")
            try await wait("hover") { (try? controls.windowIdentity().title)?.contains("HoverOK") == true }
            _ = try await perform("right click the second link")
            try await wait("context") { (try? controls.windowIdentity().title)?.contains("ContextOK") == true }
            try await app.locked().execute(.findInPage("price"))
            try await wait("browser Find") {
                asElement(controls.app.read("AXFocusedUIElement"))?.read("AXValue") as? String == "price"
            }
            guard field.read("AXValue") as? String == "🙂 Tuesday and Friday" else { throw SallyError("Find wrote to page") }
            try Keyboard.shortcut("escape", pid: pid)
            try await Task.sleep(for: .milliseconds(200))
            _ = try await perform("open the second link in a background tab")
            try await Task.sleep(for: .milliseconds(300))
            guard try controls.windowIdentity().document == start else { throw SallyError("Lost originating tab") }
            try Keyboard.shortcut("control tab", pid: pid)
            try await wait("background destination") { (try? controls.windowIdentity().document) == destination }
            try Keyboard.shortcut("command w", pid: pid)
            try await wait("return to fixture") { (try? controls.windowIdentity().document) == start }
            let previous = try await app.locked()
            let url = try await perform("open the second link in a new tab")
            try await previous.waitForLink(url)
            try await wait("foreground destination") { (try? controls.windowIdentity().document) == destination }
        } catch {
            print("FAIL",error.localizedDescription)
            exit(1)
        }
    }
}
