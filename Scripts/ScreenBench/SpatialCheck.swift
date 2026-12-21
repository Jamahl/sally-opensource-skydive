import SallyCore

@main struct SpatialCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do { try checkWindows(); try await run(); symbolCheck() }
        catch { print("Check stopped", error.localizedDescription); exit(1) }
    }

    static func checkWindows() throws {
        let left = WindowFocus(pid: 1, app: "Notes", title: "Receipts", frame: CGRect(x: -400, y: 20, width: 400, height: 300))
        let right = WindowFocus(pid: 2, app: "Finder", title: "Notes", frame: CGRect(x: 0, y: 20, width: 400, height: 300))
        let duplicate = WindowFocus(pid: 1, app: "Notes", title: "Recipes", frame: right.frame)
        for (phrase, expected) in [("Notes", 1), ("Receipts", 1), ("left", 1), ("right", 0), ("under the cursor", 1)] {
            let match = try WindowFocus.select(phrase, from: [right, left], cursor: CGPoint(x: -140, y: 100))
            precondition(match == expected)
        }
        for phrase in ["Notes", "right", "missing", "under the cursor"] {
            guard (try? WindowFocus.select(phrase, from: [left, right, duplicate], cursor: nil)) == nil else {
                throw SallyError("Ambiguous or missing window was selected.")
            }
        }
        print("Verified window names, title collisions, negative display origins, sides and ambiguity.")
    }

    @MainActor static func run() async throws {
        let pid = Int32(CommandLine.arguments[1])!
        let fixture = CommandLine.arguments[2]
        guard let chrome = NSRunningApplication(processIdentifier: pid), chrome.bundleIdentifier == "com.google.Chrome" else { exit(2) }
        let controls = MacControls(pid: pid)
        let session = Session()
        try await Task.sleep(for: .seconds(1))
        if !chrome.isActive { _ = chrome.activate() }
        for _ in 0..<50 {
            if (try? controls.windowIdentity().document) == fixture { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let original = try controls.windowIdentity()
        guard original.document == fixture else { throw SallyError("Missing isolated fixture.") }
        func submit(_ phrase: String, from window: WindowIdentity, expected: String? = nil) async throws {
            guard VoiceWorkflow.match(phrase) == nil, try controls.windowIdentity() == window,
                  NSWorkspace.shared.frontmostApplication == chrome else { throw SallyError("Fixture lost focus.") }
            session.beginTyping()
            session.handleTyped(phrase)
            for _ in 0..<200 {
                try await Task.sleep(for: .milliseconds(12))
                if case .message(let title, let detail, let error) = session.phase {
                    guard !error else { throw SallyError(detail) }
                    if let expected {
                        guard try controls.windowIdentity() == original else { throw SallyError("Window changed.") }
                        let state = try controls.scan(in: original, planning: true)
                        if !state.excerpts.contains(expected) { continue }
                    }
                    print(phrase, title, expected ?? "")
                    return
                }
            }
            throw SallyError("Missing expected result for " + phrase)
        }
        try await submit("open a new window", from: original)
        try await Task.sleep(for: .milliseconds(300))
        let other = try controls.windowIdentity()
        guard other.element != original.element, other.document == "chrome://newtab/" else { exit(2) }
        let windows = try WindowFocus.visible()
        let picked = try WindowFocus.select("Sally Spatial Lab", from: windows, cursor: nil)
        guard windows[picked].pid == pid else { exit(2) }
        try await submit("click Alpha in the Sally Spatial Lab window", from: other, expected: "Alpha 1")
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(200))
            guard try controls.windowIdentity() == original else { throw SallyError("Lost focus while waiting for the HUD.") }
        }
        try await submit("the one underneath that", from: original, expected: "Charlie 2")
        try await submit("click the one to the right of that", from: original, expected: "Delta 3")
        try await submit("click the button above Delta", from: original, expected: "Bravo 4")
        try await submit("click the plus icon in the main content", from: original, expected: "Plus 5")
        try await submit("click the magnifying glass in the main content", from: original, expected: "Search 6")
    }
}

@MainActor private func symbolCheck() {
    let icons = ["magnifyingglass", "gearshape", "plus", "ellipsis", "line.3.horizontal", "play.fill", "pause.fill", "chevron.left", "chevron.right", "bell", "star", "line.3.horizontal.decrease"]
    let negatives = ["xmark", "checkmark", "trash", "minus", "heart", "paperplane", "pencil", "envelope", "lock", "square.and.arrow.up", "doc", "circle", "square", "rectangle", "folder", "arrow.up", "arrow.down", "info.circle"]
    var correct = 0, errors = 0
    for name in icons + negatives {
        for dark in [true, false] {
            let config = NSImage.SymbolConfiguration(pointSize: 21, weight: .medium)
                .applying(.init(paletteColors: [dark ? .white : .black]))
            let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)!.withSymbolConfiguration(config)!
            let canvas = NSImage(size: NSSize(width: 42, height: 42))
            canvas.lockFocus()
            (dark ? NSColor.black : NSColor.white).setFill()
            NSRect(origin: .zero, size: canvas.size).fill()
            icon.draw(at: NSPoint(x: (42 - icon.size.width) / 2, y: (42 - icon.size.height) / 2),
                      from: .zero, operation: .sourceOver, fraction: 1)
            canvas.unlockFocus()
            let result = IconMask(canvas.cgImage(forProposedRect: nil, context: nil, hints: nil)!)?.classify()
            let expected = IconGlyph.named(name)
            if result == expected { correct += 1 }
            else if result != nil { errors += 1; print("wrong", name, result!.rawValue) }
            else { print("miss", name, dark) }
        }
    }
    precondition(errors == 0 && correct == 2 * (icons.count + negatives.count))
    print("Symbol checks", correct, "of", 2 * (icons.count + negatives.count), "incorrect identifications", errors)
}
