import AppKit
import Carbon
import SallyCore

/// Synchronous AX calls run off the main actor in the calling task, preserving cancellation.
struct Target {
    let pid: pid_t
    let name: String
    let identity: WindowIdentity?
    var cached: ControlSnapshot?
    var clickReply: ClickChoices.Reply?
    private var inferred: ClickAnchor?

    init(_ app: NSRunningApplication, identity: WindowIdentity? = nil) {
        pid = app.processIdentifier
        name = app.localizedName ?? "App"
        self.identity = identity
    }

    private var controls: MacControls { MacControls(pid: pid, expected: identity, cached: cached) }
    var isBrowser: Bool { controls.browser }
    /// The display name can be translated. The bundle identifier still names a terminal.
    var policyName: String { name + " " + controls.bundleID }

    // Apps is a short-lived launcher. Spotlight owns the nonactivating
    // panel even while NSWorkspace reports the window underneath it.
    static var spotlight: NSRunningApplication? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Spotlight").first,
              app.bundleURL?.path == "/System/Library/CoreServices/Spotlight.app" else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.15)
        guard root.read("AXFrontmost") as? Bool == true,
              asElement(root.read("AXFocusedWindow")) != nil else { return nil }
        return app
    }

    static var screenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    /// Nothing is in front of a locked screen, so a running task stops there.
    static var foreground: NSRunningApplication? {
        screenLocked ? nil : spotlight ?? NSWorkspace.shared.frontmostApplication
    }

    private func searchText(_ text: String) -> String {
        guard controls.bundleID == "com.apple.Spotlight",
              text.wholeMatch(of: #/[A-Za-z](?:[ .-]+[A-Za-z]){2,}\.?/#) != nil else { return text }
        return text.filter(\.isLetter)
    }

    func locked() async throws -> Target {
        guard let app = NSRunningApplication(processIdentifier: pid) else { throw SallyError("App closed.") }
        var target = Target(app, identity: try controls.windowIdentity())
        target.cached = cached
        target.clickReply = clickReply
        target.inferred = inferred
        return target
    }

    /// Keep navigation in this Chrome process and window, even when a
    /// different browser or a different Chrome profile is the system default.
    func openChromeSite(_ link: String, additional: Bool, tabAlreadyRequested: Bool) async throws -> Target {
        guard let url = Commands.webURL(link), let app = NSRunningApplication(processIdentifier: pid),
              app.bundleIdentifier == "com.google.Chrome" else { throw SallyError("Check the website and active browser.") }
        guard app.isActive else { throw SallyError("Chrome lost focus before navigation.") }
        let original = try controls.windowIdentity()
        let live = MacControls(pid: pid)
        let blank = ["chrome://newtab/", "chrome://new-tab-page/", "about:blank"]
        if !tabAlreadyRequested && (additional || !blank.contains(original.document ?? "")) {
            try Task.checkCancellation()
            try Keyboard.shortcut("command t", pid: pid)
        }
        let deadline = ContinuousClock.now + .seconds(1.5)
        repeat {
            try Task.checkCancellation()
            guard app.isActive else { throw SallyError("Chrome lost focus before navigation.") }
            if let current = try? live.windowIdentity() {
                guard original.element == current.element else { throw SallyError("The Chrome window changed.") }
                if blank.contains(current.document ?? "") {
                    let bound = MacControls(pid: pid, expected: current)
                    try bound.updateAddress(submit: true, sendKey: { try Keyboard.shortcut($0, pid: pid) }) { _ in url.absoluteString }
                    let submitted = ContinuousClock.now + .seconds(2)
                    repeat {
                        try await Task.sleep(for: .milliseconds(25))
                        guard app.isActive else { throw SallyError("Chrome lost focus during navigation.") }
                        if let next = try? live.windowIdentity(), next.element == original.element,
                           let address = next.document, Commands.addressMatches(address, requested: url) {
                            return Target(app)
                        }
                    } while .now < submitted
                    throw SallyError("Address submitted. I couldn’t verify the destination in Chrome.")
                }
            }
            try await Task.sleep(for: .milliseconds(20))
        } while .now < deadline
        throw SallyError("I couldn’t confirm a new Chrome tab. No address was entered.")
    }

    func waitForPage(_ link: String) async throws {
        guard let url = Commands.webURL(link) else { throw SallyError("Invalid website address.") }
        try await waitForBrowser { try $0.pageReady(url) }
    }

    func waitForLink(_ destination: URL?) async throws {
        guard let destination, ["http","https"].contains(destination.scheme),
              let original = identity, original.document != destination.absoluteString else {
            throw SallyError("I couldn’t verify a new destination. Stopped before the next step.")
        }
        try await waitForBrowser { current in
            let window = try current.windowIdentity()
            guard window.element == original.element else { throw SallyError("The browser window changed.") }
            guard window.document != original.document else { return false }
            return try current.pageReady(destination)
        }
    }

    func waitForSearch(_ query: String) async throws {
        try await waitForBrowser { try $0.searchReady(query) }
    }

    private func waitForBrowser(_ ready: (MacControls) throws -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        let browser = MacControls(pid: pid)
        repeat {
            if try ready(browser) { return }
            try await Task.sleep(for: .milliseconds(90))
        } while ContinuousClock.now < deadline
        throw SallyError("The requested page hasn’t finished opening. Stopped before the next step.")
    }

    func prepareInput(named name: String?) async throws -> InputDestination {
        try controls.prepareInput(named: name, point: CGEvent(source: nil)?.location)
    }

    func insert(_ text: String, into destination: InputDestination) async throws {
        guard !text.isEmpty, text.utf8.count <= 4096, text.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw SallyError("Use one short line of text.") }
        try await Keyboard.type(searchText(text), pid: pid) { try controls.verifyInput(destination) }
    }

    func paragraph(_ index: Int) async throws -> String { try controls.pageParagraph(index) }

    func cursorContext() async throws -> String? { try controls.cursorContext() }

    func frame() async throws -> CGRect { try controls.windowFrame() }

    static func validateClick(_ control: ControlLabel, requested name: String) throws {
        if SpatialClick(name) == nil, ActionPolicy.needsReview([.click(name)]) { return }
        for label in [control.name] + control.aliases where ActionPolicy.needsReview([.click(label)]) {
            throw SallyError("Say “click " + label + "” to review this action.")
        }
    }

    func draftTelegram(_ text: String) async throws {
        // On cold launch the app can become active before its window exists.
        // Retry discovery only. Never retry a write or switch to a different window.
        let deadline = ContinuousClock.now + .seconds(2)
        var bound = identity
        var composer: AXUIElement?
        repeat {
            try Task.checkCancellation()
            guard Target.foreground?.processIdentifier == pid else { throw SallyError("Telegram lost focus.") }
            if bound == nil { bound = try? controls.windowIdentity() }
            if let bound {
                let scoped = MacControls(pid: pid, expected: bound)
                _ = try scoped.windowIdentity()
                composer = try? scoped.telegramComposer()
                if composer != nil { break }
            }
            try await Task.sleep(for: .milliseconds(100))
        } while .now < deadline
        guard let bound, let field = composer else { throw SallyError("Open a Telegram chat with a visible message box.") }
        let controls = MacControls(pid: pid, expected: bound)
        guard field.read("AXValue") as? String == "" else {
            throw SallyError("Telegram already has a draft. Clear it or choose a different chat.")
        }
        try Task.checkCancellation()
        if asElement(controls.app.read("AXFocusedUIElement")) != field {
            guard AXUIElementSetAttributeValue(field, "AXFocused" as CFString, kCFBooleanTrue) == .success else {
                throw SallyError("Click Telegram’s message box and try again.")
            }
            try await Task.sleep(for: .milliseconds(40))
        }
        guard try controls.checkTypingTarget() == field, field.read("AXValue") as? String == "" else {
            throw SallyError("The Telegram message box changed.")
        }
        // One accessibility write, never a Return key or a click on Send.
        try Task.checkCancellation()
        guard AXUIElementSetAttributeValue(field, "AXValue" as CFString, text as CFString) == .success else {
            throw SallyError("Telegram didn’t accept the draft.")
        }
        for _ in 0..<8 {
            try await Task.sleep(for: .milliseconds(30))
            guard try controls.checkTypingTarget() == field else { break }
            if field.read("AXValue") as? String == text { return }
        }
        throw SallyError("Check the draft in Telegram. I couldn’t verify the text.")
    }

    func clickInside(_ cell: CGRect, role: String) async throws {
        try controls.clickInside(cell, role: role) { try Self.validateClick($0, requested: role) }
    }

    // Route vertical paging to the active document even when the pointer is over
    // a fixed sidebar. Keep wheel scrolling for editors, pickers and native apps.
    func pageBrowser(_ direction: String) async throws -> Bool {
        guard direction == "up" || direction == "down", isBrowser else { return false }
        let ax = controls
        guard let focus = asElement(ax.app.read("AXFocusedUIElement")),
              let role = focus.read("AXRole") as? String,
              ["AXWebArea", "AXGroup", "AXLink", "AXButton", "AXStaticText", "AXHeading", "AXCheckBox"].contains(role),
              (focus.read("AXEditable") as? Bool) != true,
              role == "AXWebArea" || ax.isWebElement(focus) else { return false }
        let window = try ax.windowIdentity()
        guard asElement(focus.read("AXWindow")) == window.element,
              asElement(ax.app.read("AXFocusedUIElement")) == focus else {
            throw SallyError("Browser focus changed before scrolling.")
        }
        try Keyboard.shortcut(direction == "down" ? "pagedown" : "pageup", pid: pid)
        return true
    }

    func click(_ name: String, after previous: ClickAnchor?) async throws -> ClickAnchor {
        if let inferred {
            guard inferred.window == identity, inferred.label.name == name,
                  inferred.expires > .now, Target.foreground?.processIdentifier == pid else {
                throw SallyError("The window changed. Name the control again.")
            }
            var label = inferred.label
            label.web?.url = inferred.link
            try controls.clickVisible((label, inferred.element), inside: .infinite, window: inferred.window) {
                try Self.validateClick($0, requested: name)
            }
            return inferred
        }
        return try controls.click(name, reply: clickReply, after: previous) { try Self.validateClick($0, requested: name) }
    }

    func performLink(_ effect: LinkEffect, position: Int, order: LinkOrder, section: String?) async throws -> URL {
        let (point, url) = try controls.linkLocation(position, all: order == .page, visible: order == .visible, section: section)
        try Task.checkCancellation()
        switch effect {
        case .copy: break
        case .context: try controls.postClick(at: point, right: true)
        case .background: try controls.postClick(at: point, flags: .maskCommand)
        case .newTab: try controls.postClick(at: point, flags: [.maskCommand, .maskShift])
        case .hover:
            guard !IsSecureEventInputEnabled(),
                  let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
            else { throw SallyError("Couldn’t move the pointer.") }
            move.setIntegerValueField(.eventSourceUserData, value: 0x53414C59)
            move.post(tap: .cghidEventTap)
        }
        return url
    }

    @MainActor func copyParagraph(_ index: Int) async throws -> String {
        let text = try await paragraph(index)
        try Task.checkCancellation()
        guard Target.foreground?.processIdentifier == pid, try await locked().identity == identity else {
            throw SallyError("The window changed before copying.")
        }
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        guard clipboard.setString(text, forType: .string), clipboard.string(forType: .string) == text else {
            throw SallyError("Couldn’t verify the copied paragraph.")
        }
        return text
    }

    func execute(_ action: Action, waitForNavigation: Bool = false) async throws {
        try Task.checkCancellation()
        guard AXIsProcessTrusted() else { throw SallyError("Allow Accessibility in Sally’s setup first.") }
        switch action {
        case .fieldReturn:
            try controls.checkTypingTarget()
            try Keyboard.shortcut("return", pid: pid)
        case .personal(let key, let name):
            let text = try key.value()
            let field = try controls.prepareInput(named: name, point: CGEvent(source: nil)?.location, preferred: key.rawValue)
            try await insert(text, into: field)
        case .playback(let playing):
            try controls.run(.playback(playing: playing)) { try Keyboard.shortcut($0, pid: pid) }
        case .history(let forward):
            try controls.run(.history(forward: forward)) { try Keyboard.shortcut($0, pid: pid) }
        case .replaceText(let edit):
            let (field, original, range) = try controls.editorSelection("", locate: edit.range)
            let expected = (original as NSString).replacingCharacters(in: range, with: edit.replacement)
            try await Keyboard.type(edit.replacement, pid: pid) {
                guard try controls.checkTypingTarget() == field else { throw SallyError("The editing field changed.") }
            }
            guard try controls.awaitChange(timeout: 0.4, { field.read("AXValue") as? String == expected }) else {
                throw SallyError("Couldn’t verify the edit. Check the field before trying again.")
            }
        case .findInPage(let text):
            try controls.findInPage(text) { try Keyboard.shortcut($0, pid: pid) }
        case .editAddress(let edit):
            try controls.updateAddress(submit: edit.submit, sendKey: { try Keyboard.shortcut($0, pid: pid) },
                                       transform: edit.applying)
        case .search(let query):
            try controls.search(query) { try Keyboard.shortcut($0, pid: pid) }
        case .focus(let name): try controls.focus(name)
        case .fill(let name, let text): try controls.fill(name, with: searchText(text))
        case .closeTab:
            if try controls.closeTabUsingMenu() { return }
            try Keyboard.shortcut("command w", pid: pid)
        case .closeWindow: try controls.closeWindow()
        case .dismissOverlay(let name):
            if controls.browser {
                try await controls.dismissOverlay(name)
            } else if name == "banner" {
                _ = try await NotificationControls().dismiss("")
            } else if ["popup", "modal", "dialog", "dialog box"].contains(name) {
                _ = try await click("close in the dialog", after: nil)
            } else {
                throw SallyError("Bring the page with the banner to the front.")
            }
        case .cursorLink: try controls.clickCursorLink()
        case .selectParagraph(let index, let page):
            try controls.selectParagraph(index, pageOnly: page) {
                try Keyboard.shortcut("option shift down", pid: pid)
            }
        case .selectText(let text): try controls.selectText(text)
        case .menu(let menu, let title):
            guard try controls.pressMenu(menu, title: title) else { throw SallyError("No matching command in the " + menu + " menu.") }
        case .webLink(let index, let order):
            let destination = try controls.clickLink(index, all: order == .page, visible: order == .visible)
            if waitForNavigation { try await waitForLink(destination) }
        case .sectionLink(let index, let name):
            let destination = try controls.clickLink(index, all: false, section: name)
            if waitForNavigation { try await waitForLink(destination) }
        case .click(let name): _ = try await click(name, after: nil)
        case .type(let text):
            let field = try controls.checkTypingTarget()
            try await Keyboard.type(searchText(text), pid: pid) {
                guard try controls.checkTypingTarget() == field else { throw SallyError("The typing field changed.") }
            }
        case .shortcut(let keys):
            guard !IsSecureEventInputEnabled() else { throw SallyError("Secure keyboard input is on.") }
            if ["command t", "command n", "command w"].contains(keys),
               let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
               ["com.google.Chrome", "com.apple.Safari", "com.microsoft.edgemac", "com.brave.Browser"].contains(id),
               try controls.pressFileCommand(keys) { return }
            if identity != nil { _ = try controls.windowIdentity() }
            try Keyboard.shortcut(keys, pid: pid)
        default: throw SallyError("Unsupported action for this window.")
        }
    }
}

// Only a missing application is safe to reinterpret. Once a launch was
// dispatched a timeout or focus failure must never start a second action.
struct AppNotFound: LocalizedError {
    let name: String
    var errorDescription: String? { "Couldn’t find an app named “\(name)”." }
}

@MainActor enum Launcher {
    static func openFolder(_ folder: UserFolder) async throws -> Target {
        guard let location = FileManager.default.urls(for: folder.directory, in: .userDomainMask).first else {
            throw SallyError("That folder isn’t available.")
        }
        return try await openFinder(at: location)
    }

    private static func openFinder(at location: URL? = nil) async throws -> Target {
        let workspace = NSWorkspace.shared
        guard let finder = workspace.urlForApplication(withBundleIdentifier: "com.apple.finder") else {
            throw SallyError("Couldn’t locate Finder.")
        }
        try Task.checkCancellation()
        let app: NSRunningApplication
        if let location {
            app = try await workspace.open([location], withApplicationAt: finder, configuration: .init())
        } else {
            app = try await workspace.openApplication(at: finder, configuration: .init())
        }
        let target = try await waitForFocus(app)
        guard AXIsProcessTrusted() else { return target }
        let deadline = ContinuousClock.now + .seconds(1.5)
        let title = location.map { FileManager.default.displayName(atPath: $0.path) }
        repeat {
            try Task.checkCancellation()
            guard app.isActive else { throw SallyError("Finder lost focus before the window opened.") }
            if let window = try? await target.locked().identity {
                guard let location else { return target }
                // Finder often omits AXDocument. Prefer a file URL whenever it is available.
                if let document = window.document.flatMap(URL.init(string:)), document.isFileURL {
                    if document.standardizedFileURL.path == location.standardizedFileURL.path { return target }
                } else if window.title == title {
                    return target
                }
            }
            try await Task.sleep(for: .milliseconds(40))
        } while .now < deadline
        throw SallyError("Couldn’t verify that Finder opened " + (title ?? "a window") + ".")
    }

    static func appNames() -> [String] {
        let running = NSWorkspace.shared.runningApplications.compactMap {
            $0.activationPolicy == .regular ? $0.localizedName : nil
        }
        return running + SpokenApp.installed.map { $0.deletingPathExtension().lastPathComponent } + ["Finder"]
    }

    static func open(_ name: String, from source: Target? = nil) async throws -> Target {
        if name.lowercased() == "finder" { return try await openFinder() }
        let workspace = NSWorkspace.shared
        let entries = SpokenApp.installed
        let running = workspace.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        let exact = running.contains { $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame }
            || entries.contains { $0.lastPathComponent.caseInsensitiveCompare(name + ".app") == .orderedSame }
        let wanted = exact ? name : SpokenApp.alias(name) ?? name
        if wanted.lowercased() == "apps" {
            try Task.checkCancellation()
            _ = try await workspace.openApplication(at: URL(fileURLWithPath: "/System/Applications/Apps.app"),
                                                    configuration: .init())
            for _ in 0..<50 {
                try Task.checkCancellation()
                if let owner = Target.spotlight,
                   (try? MacControls(pid: owner.processIdentifier).checkTypingTarget()) != nil {
                    return Target(owner)
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw SallyError("Apps opened, but its search box isn’t ready. Click the search box and try again.")
        }
        let active = running.filter { $0.localizedName?.caseInsensitiveCompare(wanted) == .orderedSame }
        guard active.count <= 1 else { throw SallyError("Several running apps match “\(wanted)”.") }
        if let app = active.first {
            try Task.checkCancellation()
            if app.isHidden { app.unhide() }
            if !app.isActive { app.activate() }
            let target = try await waitForFocus(app)
            if AXIsProcessTrusted() {
                let root = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(root, 0.12)
                if let windows = root.read("AXWindows") as? [AXUIElement], windows.count == 1,
                   let window = windows.first, window.read("AXMinimized") as? Bool == true {
                    try Task.checkCancellation()
                    guard app.isActive else { throw SallyError("Focus changed before restoring " + wanted + ".") }
                    // The Dock animation can outlast the AX write. Never send it twice.
                    AXUIElementSetAttributeValue(window, "AXMinimized" as CFString, kCFBooleanFalse)
                    for _ in 0..<25 {
                        try Task.checkCancellation()
                        guard app.isActive else { throw SallyError("Focus changed while restoring " + wanted + ".") }
                        if window.read("AXMinimized") as? Bool == false { return target }
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    throw SallyError("Opened " + wanted + " but couldn’t restore its window.")
                }
            }
            return target
        }
        let matches = entries.filter { $0.lastPathComponent.caseInsensitiveCompare(wanted + ".app") == .orderedSame }
        guard matches.count == 1, let url = matches.first else {
            if matches.isEmpty { throw AppNotFound(name: wanted) }
            throw SallyError("Several apps match “\(wanted)”.")
        }
        try Task.checkCancellation()
        let display = NSScreen.screens.count > 1 && AXIsProcessTrusted() ? source?.focusedDisplay : nil
        let app = try await workspace.openApplication(at: url, configuration: .init())
        let target = try await waitForFocus(app)
        guard let display else { return target }
        return try await target.openWindow(on: display, launching: true, optional: true)
    }

    static func visit(_ link: String, browser: String? = nil) async throws -> Target {
        guard let url = Commands.webURL(link) else { throw SallyError("Only web addresses are supported.") }
        if let browser {
            let identifiers = ["chrome":"com.google.Chrome", "google chrome":"com.google.Chrome", "safari":"com.apple.Safari",
                               "edge":"com.microsoft.edgemac", "microsoft edge":"com.microsoft.edgemac",
                               "brave":"com.brave.Browser", "brave browser":"com.brave.Browser"]
            guard let id = identifiers[browser], let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            else { throw SallyError("The requested browser is unavailable.") }
            let app = try await NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: .init())
            return try await waitForFocus(app)
        }
        let app = try await NSWorkspace.shared.open(url, configuration: .init())
        return try await waitForFocus(app)
    }

    static func settings(_ pane: SettingsPane) async throws -> Target {
        guard let url = URL(string: "x-apple.systempreferences:" + pane.identifier) else { throw SallyError("Invalid Settings pane.") }
        let app = try await NSWorkspace.shared.open(url, configuration: .init())
        guard app.bundleIdentifier == "com.apple.systempreferences" else { throw SallyError("Couldn’t verify System Settings.") }
        return try await waitForFocus(app)
    }

    static func waitForFocus(_ app: NSRunningApplication) async throws -> Target {
        for _ in 0..<60 {
            if app.isActive { return Target(app) }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw SallyError("The app opened but didn’t take focus. Switch to it first.")
    }
}

extension Target {
    func editingField() async -> Bool {
        do { try controls.checkTypingTarget(); return true }
        catch { return false }
    }
}

extension Target {
    /// Resolve off the UI thread. A cold miss should cost only a short AX probe.
    func resolve(_ intent: ScreenIntent, prepared: ControlSnapshot?) async throws -> (Target, Action)? {
        if intent.explicitClick && prepared == nil { return nil }
        guard AXIsProcessTrusted(), let locked = try? await locked(), let window = locked.identity else { return nil }
        if let prepared, prepared.window != window { throw SallyError("The active window changed. Name the control again.") }
        let state: ControlSnapshot
        if let prepared, !prepared.forPlanning, prepared.complete,
           ContinuousClock.now - prepared.created < .milliseconds(900) {
            state = prepared
        } else {
            guard !intent.explicitClick, let fresh = try? locked.controls.scan(in: window, useCache: false, budget: 0.09),
                  fresh.complete else { return nil }
            state = fresh
        }
        try Task.checkCancellation()
        guard state.panels.isEmpty else { return nil }
        let labels = state.targets.map(\.label)
        let items = labels.compactMap { label -> ScreenIntent.Item? in
            guard let frame = label.frame, !frame.isEmpty else { return nil }
            return .init(label.name, role: label.role, aliases: label.aliases)
        }
        guard let name = try intent.match(items), SpatialClick(name) == nil, AuthorLookup(name) == nil,
              !ClickRequest(name).scoped,
              let i = try? ControlLabel.index(of: name, among: labels, fieldOnly: false),
              labels[i].name == name else { return nil }
        var target = locked
        target.inferred = ClickAnchor(labels[i], state.targets[i].element, in: state)
        return (target, .click(name))
    }
}
