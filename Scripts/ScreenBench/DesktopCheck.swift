import AppKit
import SallyCore

// Require exact dispatch without inference by default. With --planner only
// the expected Glimmer gesture and the two known test targets can execute.
@MainActor final class LocalModel {
    let screen = LiveWindow()
    let client = Glimmer()
    var tool = GoalStep.Tool.hover
    func decide(_ request: GoalRequest, in target: Target, visual: Bool) async throws -> GoalStep {
        if !request.history.isEmpty { return .init(.done, value: "checked") }
        guard request.screen.title.hasPrefix("Sally "),
              let source = request.screen.controls.first(where: { $0.name == "Card" }),
              let end = request.screen.controls.first(where: { $0.name == "Tray" }) else {
            throw SallyError("Expected fixture controls. " + request.feedback)
        }
        guard CommandLine.arguments.contains("--planner") else { throw SallyError("Unexpected inference.") }
        let step = try await client.next(request)
        guard step.tool == tool, step.id == source.id, tool != .drag || step.value == String(end.id) else {
            throw SallyError("Model did not select the intended fixture gesture.")
        }
        return step
    }
}

@main enum DesktopCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do { try await run() } catch { print("FAIL", error.localizedDescription); exit(1) }
    }
    @MainActor static func run() async throws {
        guard let pid = Int32(CommandLine.arguments[1]), let app = NSRunningApplication(processIdentifier: pid),
              app.bundleIdentifier == "com.google.Chrome" else { throw SallyError("No test browser.") }
        let url = CommandLine.arguments[2]
        guard url.hasSuffix("/Scripts/ScreenBench/desktop.html") else { throw SallyError("Wrong URL") }
        let model = LocalModel()
        let planner = CommandLine.arguments.contains("--planner")
        if planner { try await model.client.warm() }
        let grid = MouseGrid()
        let controls = MacControls(pid: pid)
        _ = app.activate()
        for _ in 0..<80 {
            if (try? controls.windowIdentity().document) == url { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        func fixture() throws -> WindowIdentity {
            let window = try controls.windowIdentity()
            guard window.document == url, window.title?.hasPrefix("Sally ") == true else { throw SallyError("Wrong page.") }
            return window
        }
        _ = try fixture()
        try controls.enablePageAccess()
        let target = try await Target(app).locked()
        if CommandLine.arguments.contains("--fullscreen-resize") {
            let original = try fixture().element
            guard let display = target.focusedDisplay, original.read("AXFullScreen") as? Bool == false else {
                throw SallyError("Expected a regular window on a connected display.")
            }
            let area = display.visibleFrame
            for phrase in ["make that Chrome browser full screen", "resize the Chrome browser to 50%"] {
                guard case .desktop(let task) = Commands.parseSpeech(phrase)?.first else {
                    throw SallyError("Could not parse " + phrase)
                }
                _ = try await target.desktop(task)
                print("Ran", phrase)
                if CommandLine.arguments.contains("--settled"), case .fullScreen = task {
                    try await Task.sleep(for: .milliseconds(1200))
                }
            }
            try await Task.sleep(for: .milliseconds(800))
            guard original.read("AXFullScreen") as? Bool == false, let frame = Node(original)?.frame,
                  target.focusedDisplay == display, try fixture().element == original,
                  abs(frame.width - area.width / 2) < 4, abs(frame.height - area.height / 2) < 4 else {
                throw SallyError("Wrong window, display or size after leaving full screen.")
            }
            print("PASS same Chrome window and display", area.size, "to", frame.size)
            return
        }
        if CommandLine.arguments.contains("--fullscreen") {
            let original = try fixture().element
            guard original.read("AXFullScreen") as? Bool == false else { throw SallyError("Expected a regular window.") }
            for (phrase, expected) in [("exit full screen", false), ("make that chrome browser full screen", true),
                                       ("make that Chrome browser full screen", true), ("exit full screen", false)] {
                guard app.isActive else { throw SallyError("Fixture lost focus before " + phrase) }
                guard case .desktop(let task) = Commands.parseSpeech(phrase)?.first, try fixture().element == original else {
                    throw SallyError("Wrong command or window.")
                }
                let changes = original.read("AXFullScreen") as? Bool != expected
                _ = try await target.desktop(task)
                // Only state changes start a macOS Space transition.
                if changes { try await Task.sleep(for: .milliseconds(800)) }
                guard original.read("AXFullScreen") as? Bool == expected else {
                    throw SallyError("Full-screen state did not stick.")
                }
                print("PASS", phrase, expected)
            }
            return
        }
        if CommandLine.arguments.contains("--display") {
            let before = try fixture()
            guard target.focusedDisplay != nil else { throw SallyError("Missing focused display.") }
            guard let rect = Node(before.element)?.frame, let top = NSScreen.screens.first?.frame.maxY,
                  let other = NSScreen.screens.first(where: { !$0.frame.contains(CGPoint(x: rect.midX, y: top - rect.midY)) })
            else { throw SallyError("Connect two displays for this test.") }
            _ = try await target.openWindow(on: other, launching: false)
            let after = try controls.windowIdentity()
            guard after.element != before.element, Node(before.element)?.frame == rect,
                  let moved = Node(after.element)?.frame,
                  other.frame.contains(CGPoint(x: moved.midX, y: top - moved.midY)) else {
                throw SallyError("Wrong display or moved the wrong window.")
            }
            print("PASS moved only the new window across displays")
            if CommandLine.arguments.contains("--awareness") {
                let source = try await Target(app).locked()
                let answer = try WindowFocus.answer("what’s open on the other screen?", target: source)
                guard answer?.contains("Chrome") == true, try WindowFocus.inventory().contains(where: {
                    $0.contains("other display") && $0.contains("Chrome")
                }) else { throw SallyError("Missing window on the other screen.") }
                guard let origin = source.focusedDisplay,
                      let first = try WindowFocus.visible().first(where: { $0.screen != origin }),
                      first.pid == pid, first.frame == rect else { throw SallyError("Test window obscured.") }
                let chosen = try await WindowFocus.activate("other display", from: pid)
                guard chosen.identity?.element == before.element, try fixture().element == before.element else {
                    throw SallyError("Selected the wrong window.")
                }
                print("PASS inventory, other-display question and exact same-app window focus")
                return
            }
            for phrase in ["make this browser screen go to the other display", "get that web browser onto the second monitor", "move that browser window to my other screen", "move that browser window to my other display", "move this window to the other screen", "resize this window to 1000 by 700",
                           "move this window to the other display and maximize it", "resize it to 75 percent"] {
                guard case .desktop(let task) = Commands.parseSpeech(phrase)?.first else { throw SallyError("Missing command") }
                let active = try await Target(app).locked()
                guard active.identity?.element == after.element else { throw SallyError("Fixture lost focus") }
                let previous = Node(after.element)?.frame
                let originalScreen = active.focusedDisplay
                _ = try await active.desktop(task)
                if case .place(let placement) = task, placement.size == .keep {
                    guard active.focusedDisplay != originalScreen, Node(after.element)?.frame?.size == previous?.size else {
                        throw SallyError("Move did not change displays or unexpectedly resized the browser.")
                    }
                }
                guard Node(before.element)?.frame == rect, let actual = Node(after.element)?.frame else {
                    throw SallyError("Original window changed")
                }
                print("PASS", phrase, actual)
            }
            return
        }
        let menus = try target.menuChoices(for: "View zoom")
        guard !menus.isEmpty else { throw SallyError("Menu discovery failed.") }
        print("PASS menu discovery")
        _ = try await target.desktop(.arrange(.center))
        print("PASS window positioning")
        for (tool, phrase, title) in [(GoalStep.Tool.hover,"hover over Card","Sally Desktop Check"),
                                       (.rightClick,"right click Card","Sally Context"),
                                       (.doubleClick,"double click Card","Sally Double"),
                                       (.drag,"drag Card to Tray","Sally Drag")] {
            _ = try fixture()
            model.tool = tool
            let request = planner ? "I want you to " + phrase : phrase
            let runner = try await MacGoal(request, in: Target(app).locked(), model: model, grid: grid, previous: nil)
            let result = try await runner.run(visual: false, progress: { stage, _ in print(stage, app.isActive) }, review: { action, _ in
                guard case .desktop(.gesture(_, "Card", _)) = action else { throw SallyError("Unexpected review") }
                _ = try fixture()
            })
            guard result.actions == 1, try fixture().title?.hasPrefix(title) == true else { throw SallyError("Wrong result for " + phrase) }
            print("PASS", phrase)
        }
    }
}
