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

    /// Window Server lists windows front to back.
    static func frontmost(of ids: [CGWindowID]) -> CGWindowID? {
        guard ids.count > 1 else { return ids.first }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        return list?.lazy.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }.first(where: ids.contains)
    }

    /// Windows of one app can share a frame. The one under a point, then the title, tells them apart.
    private func element(at point: CGPoint? = nil) throws -> AXUIElement {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        let matches = (root.read("AXWindows") as? [AXUIElement] ?? []).filter {
            guard let box = Node($0)?.frame, $0.read("AXMinimized") as? Bool != true else { return false }
            return abs(box.midX - frame.midX) < 3 && abs(box.midY - frame.midY) < 3 &&
                abs(box.width - frame.width) < 6 && abs(box.height - frame.height) < 6
        }
        if matches.count == 1 { return matches[0] }
        if let point {
            var hit: AXUIElement?
            AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit)
            if let hit, let window = matches.first(where: { $0 == hit || $0 == asElement(hit.read("AXWindow")) }) { return window }
        }
        // Window Server shortens the middle of a long title.
        let start = title.prefix { $0 != "…" }
        let titled = matches.filter { !start.isEmpty && ($0.read("AXTitle") as? String)?.hasPrefix(start) == true }
        guard titled.count == 1 else { throw SallyError("I can’t distinguish that window. Bring it forward first.") }
        return titled[0]
    }

    @MainActor static func browser(_ name: String, from source: Target) async throws -> Target {
        func matches(_ target: Target) -> Bool {
            target.isBrowser && (name == "browser" || words(target.name).split(separator: " ").contains(Substring(name)))
        }
        if matches(source) { return source }
        let candidates = try visible().filter { item in
            guard let app = NSRunningApplication(processIdentifier: item.pid) else { return false }
            return matches(Target(app))
        }
        guard let item = candidates.first else { throw SallyError("I don’t see that browser window.") }
        guard candidates.count == 1 else { throw SallyError("Several browser windows are open. Focus the one you mean.") }
        return try await activate(item.app, from: source.pid)
    }

    /// `point` is where the pointer was when a window was pointed out. The default is where it is now.
    @MainActor static func activate(_ phrase: String, from source: pid_t, at point: CGPoint? = nil) async throws -> Target {
        let scope = DisplayReference(phrase)
        let phrase = scope?.subject ?? phrase
        var windows = try visible()
        if let scope {
            guard let app = NSRunningApplication(processIdentifier: source),
                  let origin = Target(app).focusedDisplay else { throw SallyError("Focus a window first.") }
            let screen = try origin.destination(scope.display)
            windows = windows.filter { $0.screen == screen }
            guard !windows.isEmpty else { throw SallyError("No app window is visible on that display.") }
        }
        let cursor = point ?? CGEvent(source: nil)?.location
        // Window Server may redact titles. Read only window titles via
        // Accessibility when the cheap app/position lookup cannot answer.
        if !phrase.isEmpty, !CGPreflightScreenCaptureAccess(), (try? select(phrase, from: windows, cursor: cursor)) == nil {
            for index in windows.indices where windows[index].title.isEmpty {
                try Task.checkCancellation()
                let item = windows[index]
                if let element = try? item.element(), let title = element.read("AXTitle") as? String {
                    windows[index] = Self(pid: item.pid, app: item.app, title: title, frame: item.frame)
                }
            }
        }
        // Window Server returns front to back. A display alone means its top window.
        let index = try scope != nil && phrase.isEmpty ? 0 : select(phrase, from: windows, cursor: cursor)
        let item = windows[index]
        let pointed = phrase == "under the cursor" ? cursor : nil
        let element = try item.element(at: pointed)
        let title = element.read("AXTitle") as? String
        let changed = SallyError("Window changed. Name the window again.")
        guard let owner = NSRunningApplication(processIdentifier: item.pid),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == source else { throw changed }
        if let cursor = pointed {
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(cursor.x), Float(cursor.y), &hit) == .success,
                  let hit, hit == element || asElement(hit.read("AXWindow")) == element else { throw changed }
        }
        if ActionPolicy.needsReview([.launch(item.app)], planned: false),
           !ActionPolicy.needsReview([.focusWindow(phrase)], planned: false) {
            throw SallyError("Name the app directly to switch to this window.")
        }
        try Task.checkCancellation()
        let target = try await item.raise(element, of: owner)
        guard target.identity?.title == title, try item.element(at: pointed) == element else { throw changed }
        return target
    }

    /// Bring one verified window to the front and wait until it has focus.
    @MainActor private func raise(_ element: AXUIElement, of owner: NSRunningApplication) async throws -> Target {
        let changed = SallyError("Window changed. Name the window again.")
        if !owner.isActive { guard owner.activate() else { throw changed } }
        AXUIElementPerformAction(element, "AXRaise" as CFString)
        let controls = MacControls(pid: pid)
        for _ in 0..<30 {
            try Task.checkCancellation()
            if owner.isActive, let id = try? controls.windowIdentity(), id.element == element { return Target(owner, identity: id) }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw changed
    }

    /// A click in a window behind others may only bring it forward, so do that first.
    /// The menu bar, Dock and notifications have no app window and need nothing.
    @MainActor static func raise(at point: CGPoint, from source: Target) async throws -> Target {
        let windows = try visible()
        guard let index = windows.firstIndex(where: { $0.frame.contains(point) }),
              windows.firstIndex(where: { $0.pid == source.pid }) != index else { return source }
        var hit: AXUIElement?
        var owner: pid_t = 0
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
              let hit, AXUIElementGetPid(hit, &owner) == .success, owner == windows[index].pid else { return source }
        return try await activate("under the cursor", from: source.pid, at: point)
    }

    @MainActor func raise() async throws -> Target {
        guard let owner = NSRunningApplication(processIdentifier: pid) else { throw SallyError("That app closed.") }
        return try await raise(element(), of: owner)
    }

    /// Read a window that isn't in front. The caller must raise it before acting.
    func map() throws -> ScreenMap {
        let element = try element()
        try MacControls(pid: pid).enablePageAccess()
        return try ScreenMap(WindowIdentity(element: element, title: element.read("AXTitle") as? String,
                                            document: element.read("AXDocument") as? String), budget: 0.6)
    }

    /// Nothing covers this window at the point.
    func isVisible(at point: CGPoint, among windows: [Self]) -> Bool {
        windows.first { $0.frame.contains(point) }.map { $0.pid == pid && $0.frame == frame && $0.title == title } == true
    }
}

/// Chrome's Accessibility tab strip exposes titles but often omits the URL.
/// Read regular windows locally. Only integer identifiers enter the selection script.
enum ChromeTabs {
    struct Choices: Error {
        let query: String
        let tabs: [Tab]
        let pid: pid_t
        let expires = ContinuousClock.now + .seconds(12)

        var message: String {
            let names = tabs.prefix(3).enumerated().map { "\($0.offset+1). " + $0.element.title.prefix(38) }
            return names.joined(separator: " · ") + ". Say “first”, “second” or “last”."
        }
    }

    struct Tab: Equatable, Sendable {
        let window: Int
        let id: Int
        let address: String
        let title: String
    }

    static let inventory = """
    tell application id "com.google.Chrome"
        set foundWindows to {}
        repeat with w in windows
            if mode of w is "normal" then
                set end of foundWindows to {id of w, id of every tab of w, URL of every tab of w, title of every tab of w}
            end if
        end repeat
        return foundWindows
    end tell
    """

    static func selection(_ tab: Tab) -> String {
        """
        tell application id "com.google.Chrome"
            set w to window id \(tab.window)
            if mode of w is not "normal" then return false
            set tabIDs to id of every tab of w
            repeat with i from 1 to count tabIDs
                if (item i of tabIDs as text) is "\(tab.id)" then
                    set active tab index of w to i
                    if (id of active tab of w as text) is not "\(tab.id)" then return false
                    if minimized of w then set minimized of w to false
                    set index of w to 1
                    activate
                    return ((id of active tab of front window as text) is "\(tab.id)")
                end if
            end repeat
            return false
        end tell
        """
    }

    @MainActor private static func send(_ source: String) throws -> NSAppleEventDescriptor {
        try Task.checkCancellation()
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { throw SallyError("Chrome tab lookup is unavailable.") }
        let result = script.executeAndReturnError(&error)
        if let error {
            if error[NSAppleScript.errorNumber] as? Int == -1743 {
                throw SallyError("Allow Sally to control Google Chrome in System Settings → Privacy & Security → Automation.")
            }
            throw SallyError("Chrome couldn’t verify its tabs. Please try again.")
        }
        return result
    }

    static func matches(_ query: String, in data: NSAppleEventDescriptor) throws -> [Tab] {
        let changed = SallyError("Chrome’s tabs changed. Please ask again.")
        var result = [Tab]()
        for i in 0..<data.numberOfItems {
            guard let w = data.atIndex(i+1), let window = w.atIndex(1)?.stringValue.flatMap(Int.init),
                  let ids = w.atIndex(2), let urls = w.atIndex(3), let titles = w.atIndex(4),
                  ids.numberOfItems == urls.numberOfItems, ids.numberOfItems == titles.numberOfItems else { throw changed }
            for j in 0..<ids.numberOfItems {
                guard let address = urls.atIndex(j+1)?.stringValue, let title = titles.atIndex(j+1)?.stringValue,
                      Commands.tabMatches(query, address: address, title: title) else { continue }
                guard let id = ids.atIndex(j+1)?.stringValue.flatMap(Int.init) else { throw changed }
                result.append(Tab(window: window, id: id, address: address, title: title))
            }
        }
        return result
    }

    @MainActor static func activate(_ query: String, number: Int?, expected: Tab?, from pid: pid_t) async throws -> Target {
        let browsers = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome")
        guard browsers.count == 1, let chrome = browsers.first else {
            throw SallyError("I need one running copy of Google Chrome to find an open tab.")
        }
        let tabs = try matches(query, in: send(inventory))
        guard !tabs.isEmpty else { throw SallyError("No open \(query) tab in regular Chrome windows.") }
        let tab: Tab
        if let expected {
            guard tabs.contains(expected) else { throw SallyError("That tab changed. Find it again.") }
            tab = expected
        } else {
            guard tabs.count == 1 || number != nil else { throw Choices(query: query, tabs: tabs, pid: pid) }
            let index = (number ?? 1) - 1
            guard tabs.indices.contains(index) else { throw SallyError("Only \(tabs.count) matching Chrome tabs.") }
            tab = tabs[index]
        }
        guard !chrome.isTerminated, Target.foreground?.processIdentifier == pid,
              try send(selection(tab)).booleanValue else { throw SallyError("The window or tab changed. Ask again.") }
        for _ in 0..<25 {
            try Task.checkCancellation()
            if chrome.isActive, let locked = try? await Target(chrome).locked(),
               locked.identity?.document == tab.address { return locked }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw SallyError("Chrome switched tabs, but I couldn’t verify the page. Check Chrome.")
    }
}


extension WindowFocus {
    @MainActor var screen: NSScreen? {
        guard let top = NSScreen.screens.first?.frame.maxY else { return nil }
        return NSScreen.screens.filter { $0.overlap(frame, top: top) > 0 }.max {
            $0.overlap(frame, top: top) < $1.overlap(frame, top: top)
        }
    }

    @MainActor static func inventory() throws -> [String] {
        let windows = try visible()
        let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let focus = windows.first(where: { $0.pid == active })?.screen ?? NSScreen.main
        return NSScreen.screens.flatMap { screen -> [String] in
            let place = screen.sallyName + (screen == focus ? " (focused display)" : " (other display)")
            return windows.filter { $0.screen == screen }.prefix(8).enumerated().map { index, item in
                let order = index == 0 ? "front" : "behind"
                return "\(place) · \(order) · \(item.app) at \(Int(item.frame.minX)),\(Int(item.frame.minY)) size \(Int(item.frame.width))x\(Int(item.frame.height))"
            }
        }
    }

    @MainActor static func answer(_ question: String, target: Target) throws -> String? {
        let scope = DisplayReference(question)
        let text = scope?.subject ?? question
        if let m = text.wholeMatch(of: #/(?i)(?:where is |where['’]s |which (?:screen|display|monitor) is |is )(.+?)(?: open| on)?[?.!]?/#) {
            let name = String(m.1)
            let matches = try visible().filter { words($0.app) == words(name) || (words(name) == "chrome" && words($0.app) == "google chrome") }
            let screens = matches.compactMap { $0.screen }
            if let scope {
                guard let origin = target.focusedDisplay else { throw SallyError("Focus a window first.") }
                let requested = try origin.destination(scope.display)
                return screens.contains(requested) ? "\(name) is on \(requested.sallyName)." : "I don’t see a \(name) window on \(requested.sallyName)."
            }
            let names = NSScreen.screens.filter { screens.contains($0) }.map(\.sallyName)
            return names.isEmpty ? "I don’t see a \(name) window on this desktop." : name + " · " + names.joined(separator: ", ")
        }
        guard let scope, text.contains(#/(?i)\b(open|apps|windows|running)\b/#) else { return nil }
        guard let origin = target.focusedDisplay else { throw SallyError("Focus a window first.") }
        let screen = try origin.destination(scope.display)
        let apps = try visible().filter { $0.screen == screen }.map(\.app)
        var seen = Set<String>()
        let list = apps.filter { seen.insert($0).inserted }.joined(separator: ", ")
        return screen.sallyName + " · " + (list.isEmpty ? "No visible app windows" : list)
    }
}

extension NSScreen {
    @MainActor var sallyID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
    @MainActor var sallyName: String {
        let kind = sallyID.map { CGDisplayIsBuiltin($0) != 0 ? "built-in" : "external" } ?? "display"
        return localizedName + " (" + kind + ")"
    }
}
