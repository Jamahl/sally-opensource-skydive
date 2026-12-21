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

    init(_ app: NSRunningApplication, identity: WindowIdentity? = nil) {
        pid = app.processIdentifier
        name = app.localizedName ?? "App"
        self.identity = identity
    }

    private var controls: MacControls { MacControls(pid: pid, expected: identity, cached: cached) }
    var isBrowser: Bool { controls.browser }

    func locked() async throws -> Target {
        guard let app = NSRunningApplication(processIdentifier: pid) else { throw SallyError("App closed.") }
        var target = Target(app, identity: try controls.windowIdentity())
        target.cached = cached
        target.clickReply = clickReply
        return target
    }

    func waitForPage(_ link: String) async throws {
        guard let url = Commands.webURL(link) else { throw SallyError("Invalid website address.") }
        try await waitForBrowser { try $0.pageReady(url) }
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
        try await Keyboard.type(text, pid: pid) { try controls.verifyInput(destination) }
    }

    func paragraph(_ index: Int) async throws -> String { try controls.pageParagraph(index) }

    func cursorContext() async throws -> String? { try controls.cursorContext() }

    func frame() async throws -> CGRect { try controls.windowFrame() }

    static func validateClick(_ control: ControlLabel, requested name: String) throws {
        if SpatialClick(name) == nil, ActionPolicy.needsReview([.click(name)], planned: false) { return }
        for label in [control.name] + control.aliases where ActionPolicy.needsReview([.click(label)], planned: false) {
            throw SallyError("Say “click " + label + "” to review this action.")
        }
    }

    func click(_ name: String, after previous: ClickAnchor?) async throws -> ClickAnchor {
        try controls.click(name, reply: clickReply, after: previous) { try Self.validateClick($0, requested: name) }
    }

    func execute(_ action: Action) async throws {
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
        case .search(let query):
            try controls.search(query) { try Keyboard.shortcut($0, pid: pid) }
        case .focus(let name): try controls.focus(name)
        case .fill(let name, let text): try controls.fill(name, with: text)
        case .closeTab:
            if try controls.closeTabUsingMenu() { return }
            try Keyboard.shortcut("command w", pid: pid)
        case .closeWindow: try controls.closeWindow()
        case .dismissOverlay(let name):
            if controls.browser {
                try controls.dismissOverlay(name)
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
        case .webLink(let index, let order): try controls.clickLink(index, all: order == .page, visible: order == .visible)
        case .sectionLink(let index, let name): try controls.clickLink(index, all: false, section: name)
        case .click(let name): _ = try await click(name, after: nil)
        case .type(let text):
            try controls.checkTypingTarget()
            try await Keyboard.type(text, pid: pid)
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

@MainActor enum Launcher {
    static func open(_ name: String) async throws -> Target {
        let aliases = ["chrome": "Google Chrome", "edge": "Microsoft Edge", "safari browser": "Safari",
                       "word": "Microsoft Word", "excel": "Microsoft Excel", "powerpoint": "Microsoft PowerPoint",
                       "settings": "System Settings", "vs code": "Visual Studio Code"]
        let wanted = aliases[name.lowercased()] ?? name
        let workspace = NSWorkspace.shared
        if let running = workspace.runningApplications.first(where: {
            $0.activationPolicy == .regular && $0.localizedName?.caseInsensitiveCompare(wanted) == .orderedSame
        }) {
            running.activate()
            return try await waitForFocus(running)
        }
        let fm = FileManager.default
        let paths = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                     fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        let entries: [URL] = paths.flatMap { path -> [URL] in
            (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)) ?? []
        }
        let matches = entries.filter { $0.lastPathComponent.caseInsensitiveCompare(wanted + ".app") == .orderedSame }
        guard matches.count == 1, let url = matches.first else {
            throw SallyError(matches.isEmpty ? "Couldn’t find an app named “\(wanted)”." : "Several apps match “\(wanted)”.")
        }
        try Task.checkCancellation()
        let app = try await workspace.openApplication(at: url, configuration: .init())
        return try await waitForFocus(app)
    }

    static func visit(_ link: String, browser: String? = nil) async throws -> Target {
        guard let url = Commands.webURL(link) else { throw SallyError("Only web addresses are supported.") }
        if let browser {
            let identifiers = ["chrome":"com.google.Chrome", "google chrome":"com.google.Chrome", "safari":"com.apple.Safari",
                               "edge":"com.microsoft.edgemac", "brave":"com.brave.Browser"]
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

    private static func waitForFocus(_ app: NSRunningApplication) async throws -> Target {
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
