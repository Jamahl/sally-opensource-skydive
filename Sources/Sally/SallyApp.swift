import AppKit
import SwiftUI

@main @MainActor
final class SallyApp: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = SallyApp()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private let session = Session()
    private lazy var hud = HUD(session)
    private lazy var keys = HotKeys { [weak self] id in
        if id == 1 { self?.handleVoice() } else { self?.handleType() }
    }
    private var status: NSStatusItem!
    private var window: NSWindow?
    private var previousApp: NSRunningApplication?
    private var activation: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        session.onPhase = { [weak self] phase in
            guard let self else { return }
            self.hud.update(phase)
            self.updateMenu()
            if phase != .hidden { self.keys.observeInterruptions(self.session) }
        }
        session.onHelp = { [weak self] in self?.showSetup(.commands) }
        let edit = NSMenu(title: "Edit")
        for (title, key, action) in [("Cut", "x", #selector(NSText.cut(_:))), ("Copy", "c", #selector(NSText.copy(_:))),
                                     ("Paste", "v", #selector(NSText.paste(_:))), ("Select All", "a", #selector(NSText.selectAll(_:)))] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Sally", action: #selector(handleQuit), keyEquivalent: "q")
        for menu in [appMenu, edit] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.mainMenu = main
        updateMenu()
        showSetup(activate: !CommandLine.arguments.contains("--background"))
        session.model.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSetup()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        session.stop()
        session.model.shutdown()
    }

    private func updateMenu() {
        let active = session.listening || session.phase == .starting
        let icon = active ? "mic.fill" : "waveform"
        status.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: "Sally")
        status.button?.toolTip = active ? "Sally is listening" : "Sally"
        let menu = NSMenu()
        @discardableResult func item(_ title: String, _ selector: Selector, _ symbol: String, in parent: NSMenu) -> NSMenuItem {
            let entry = parent.addItem(withTitle: title, action: selector, keyEquivalent: "")
            entry.target = self
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return entry
        }
        item("Open Sally", #selector(handleSetup), "macwindow", in: menu)
        item(active ? "Stop listening" : "Start listening", #selector(handleVoice), active ? "mic.slash" : "mic", in: menu)
        item("Type a command", #selector(handleType), "keyboard", in: menu)
        item("Stop all actions", #selector(handleStop), "stop.circle", in: menu)
        menu.addItem(.separator())
        item("Voice workflows", #selector(handleWorkflows), "list.number", in: menu)
        item("My context", #selector(handleContext), "person.crop.circle", in: menu)
        item("Commands & preview", #selector(handleCommands), "text.bubble", in: menu)
        item("Approval rules", #selector(handleRules), "hand.raised", in: menu)
        item("Practice form", #selector(handlePractice), "doc.text", in: menu)
        menu.addItem(.separator())
        let bar = NSMenu()
        let layout = menu.addItem(withTitle: "Listening bar", action: nil, keyEquivalent: "")
        layout.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: nil)
        layout.submenu = bar
        for (i, title) in ["Top · below notch", "Bottom"].enumerated() {
            let option = bar.addItem(withTitle: title, action: #selector(handlePosition(_:)), keyEquivalent: "")
            option.target = self
            option.tag = i
            option.state = BarLayout.top == (i == 0) ? .on : .off
        }
        bar.addItem(.separator())
        for (width, title) in zip(BarLayout.widths, ["Compact", "Standard", "Wide", "Extra wide"]) {
            let option = bar.addItem(withTitle: title, action: #selector(handleWidth(_:)), keyEquivalent: "")
            option.target = self
            option.tag = width
            option.state = BarLayout.width == width ? .on : .off
        }
        let echo = item("Filter Mac playback", #selector(handleEcho), "waveform", in: menu)
        echo.state = SpeechEngine.filterPlayback ? .on : .off
        echo.toolTip = "Reduce audio from videos and speakers before transcription. Changes restart listening."
        menu.addItem(.separator())
        item("Quit Sally", #selector(handleQuit), "power", in: menu)
        status.menu = menu
    }

    @objc private func handleWorkflows() { showSetup(.workflows) }
    @objc private func handleContext() { showSetup(.profile) }
    @objc private func handleCommands() { showSetup(.commands) }
    @objc private func handleRules() { showSetup(.rules) }
    @objc private func handleEcho() {
        SpeechEngine.filterPlayback.toggle()
        if session.listening || session.phase == .starting {
            session.stop()
            handleVoice()
        }
        updateMenu()
    }
    @objc private func handlePosition(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag == 0, forKey: "barTop")
        refreshLayout()
    }
    @objc private func handleWidth(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag, forKey: "barWidth")
        refreshLayout()
    }
    private func refreshLayout() {
        if session.phase != .typing { hud.update(session.phase) }
        updateMenu()
    }

    @objc private func handleVoice() {
        if session.listening || session.phase == .starting { handleStop(); return }
        inTargetApp { self.session.toggleVoice() }
    }

    @objc private func handleType() { inTargetApp { self.session.beginTyping() } }
    @objc private func handleStop() { activation?.cancel(); session.stop() }
    @objc private func handleSetup() { showSetup() }
    @objc private func handleQuit() { NSApp.terminate(nil) }

    @objc private func handlePractice() {
        // LaunchServices can block when handing a File Provider bundle resource
        // directly to a browser. Stage the self-contained page outside Documents.
        Task {
            do {
                let page = try await Task.detached {
                    let data = try Data(contentsOf: Self.practiceResource())
                    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Sally-Practice", isDirectory: true)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let page = directory.appendingPathComponent("Practice.html")
                    try data.write(to: page, options: .atomic)
                    return page
                }.value
                _ = try await NSWorkspace.shared.open(page, configuration: .init())
                window?.orderOut(nil)
            } catch {
                let alert = NSAlert()
                alert.messageText = "Couldn’t open the practice form in your default browser."
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    private nonisolated static func practiceResource() throws -> URL {
        guard let resource = Bundle.main.url(forResource: "Practice", withExtension: "html") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return resource
    }

    private func inTargetApp(_ run: @escaping @MainActor () -> Void) {
        activation?.cancel()
        window?.orderOut(nil)
        guard NSApp.isActive else { run(); return }
        let previous = previousApp
        if let previous, !previous.isTerminated { previous.activate() }
        else { NSApp.hide(nil) }
        activation = Task {
            for _ in 0..<24 where NSApp.isActive {
                do { try await Task.sleep(for: .milliseconds(25)) } catch { return }
            }
            if !Task.isCancelled { run() }
        }
    }

    private func showSetup(_ page: SetupPage = .setup, activate: Bool = true) {
        handleStop()
        if let app = NSWorkspace.shared.frontmostApplication, app != .current { previousApp = app }
        let view = SetupView(model: session.model, page: page, keysReady: keys.registered,
                             voice: { [weak self] in self?.handleVoice() },
                             type: { [weak self] in self?.handleType() },
                             practice: { [weak self] in self?.handlePractice() })
        let host = NSHostingView(rootView: view)
        let panel = window ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                                        backing: .buffered, defer: false)
        panel.title = "Sally"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        panel.appearance = NSAppearance(named: .aqua)
        if window == nil { panel.center() }
        window = panel
        if !activate { panel.orderBack(nil); return }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }
}
