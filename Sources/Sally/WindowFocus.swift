import AppKit
import SallyCore

/// Resolve a spoken window against the current Space. Never launch an app or
/// type into a background window if the requested window cannot be verified.
struct WindowFocus {
    let pid: pid_t
    let app: String
    let title: String
    let frame: CGRect

    private static func words(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    static func select(_ phrase: String, from windows: [Self], cursor: CGPoint?) throws -> Int {
        let key = words(phrase)
        let missing = SallyError("I can’t find that window on this desktop. Say its app or title.")
        let ambiguous = SallyError("Several windows match. Use a distinct title or say “the window under the cursor”.")
        guard !key.isEmpty, !windows.isEmpty else { throw missing }
        if key == "under the cursor" {
            guard let cursor, let index = windows.firstIndex(where: { $0.frame.contains(cursor) }) else { throw missing }
            return index
        }
        if ["left", "left hand", "leftmost", "right", "right hand", "rightmost"].contains(key) {
            let sign: CGFloat = key.hasPrefix("left") ? 1 : -1
            let sorted = windows.indices.sorted { sign * windows[$0].frame.midX < sign * windows[$1].frame.midX }
            guard sorted.count > 1 else { throw missing }
            let first = windows[sorted[0]].frame, next = windows[sorted[1]].frame
            guard abs(first.midX - next.midX) > max(40, min(first.width, next.width) * 0.25) else { throw ambiguous }
            return sorted[0]
        }
        let names = windows.indices.filter {
            let app = words(windows[$0].app)
            return app == key || (key == "chrome" && app == "google chrome")
        }
        // An app name takes priority over a web page that happens to mention it.
        let exact = windows.indices.filter { words(windows[$0].title) == key }
        let matches = !names.isEmpty ? names : !exact.isEmpty ? exact : windows.indices.filter {
            (" " + words(windows[$0].title) + " ").contains(" " + key + " ")
        }
        guard let index = matches.first else { throw missing }
        guard matches.count == 1 else { throw ambiguous }
        return index
    }

    static func visible() throws -> [Self] {
        guard AXIsProcessTrusted(), let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]] else { throw SallyError("Allow Accessibility to select a window.") }
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let owner = NSRunningApplication(processIdentifier: pid), owner.activationPolicy == .regular,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width >= 100, frame.height >= 64,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return Self(pid: pid, app: owner.localizedName ?? "", title: info[kCGWindowName as String] as? String ?? "", frame: frame)
        }
    }

    private func element() throws -> AXUIElement {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        let matches = (root.read("AXWindows") as? [AXUIElement] ?? []).filter {
            guard let box = Node($0)?.frame, $0.read("AXMinimized") as? Bool != true else { return false }
            return abs(box.midX - frame.midX) < 3 && abs(box.midY - frame.midY) < 3 &&
                abs(box.width - frame.width) < 6 && abs(box.height - frame.height) < 6
        }
        guard matches.count == 1 else { throw SallyError("I can’t distinguish that window. Bring it forward first.") }
        return matches[0]
    }

    static func activate(_ phrase: String, from source: pid_t) async throws -> Target {
        var windows = try visible()
        let cursor = CGEvent(source: nil)?.location
        // Window Server may redact titles. Read only window titles via
        // Accessibility when the cheap app/position lookup cannot answer.
        if !CGPreflightScreenCaptureAccess(), (try? select(phrase, from: windows, cursor: cursor)) == nil {
            for index in windows.indices where windows[index].title.isEmpty {
                try Task.checkCancellation()
                let item = windows[index]
                if let element = try? item.element(), let title = element.read("AXTitle") as? String {
                    windows[index] = Self(pid: item.pid, app: item.app, title: title, frame: item.frame)
                }
            }
        }
        let item = windows[try select(phrase, from: windows, cursor: cursor)]
        let element = try item.element()
        let title = element.read("AXTitle") as? String
        let changed = SallyError("Window changed. Name the window again.")
        guard let owner = NSRunningApplication(processIdentifier: item.pid),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == source else { throw changed }
        if phrase == "under the cursor" {
            var hit: AXUIElement?
            guard let cursor, cursor == CGEvent(source: nil)?.location,
                  AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(cursor.x), Float(cursor.y), &hit) == .success,
                  let hit, hit == element || asElement(hit.read("AXWindow")) == element else { throw changed }
        }
        if ActionPolicy.needsReview([.launch(item.app)], planned: false),
           !ActionPolicy.needsReview([.focusWindow(phrase)], planned: false) {
            throw SallyError("Name the app directly to switch to this window.")
        }
        try Task.checkCancellation()
        if !owner.isActive { guard owner.activate() else { throw changed } }
        AXUIElementPerformAction(element, "AXRaise" as CFString)
        let controls = MacControls(pid: item.pid)
        for _ in 0..<30 {
            try Task.checkCancellation()
            if owner.isActive, let id = try? controls.windowIdentity(), id.element == element {
                guard id.title == title, try item.element() == element else { throw changed }
                return Target(owner, identity: id)
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw changed
    }
}
