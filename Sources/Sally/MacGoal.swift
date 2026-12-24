import AppKit
import SallyCore

/// The session owns cancellation and review. This object lives only for one user request.
@MainActor final class MacGoal {
    let goal: String
    var previousAction: String?
    var recentCommands: [String]?
    var didVerify: ((Action, Target) -> Void)?
    /// Called with each chosen step before any review.
    var willAct: ((Action) -> Void)?
    private(set) var target: Target
    private let model: LocalModel
    private let grid: MouseGrid
    private var window: ObservedWindow
    private let notes = UserDefaults.standard.string(forKey: VoiceWorkflow.contextKey) ?? ""

    init(_ goal: String, in target: Target, model: LocalModel, grid: MouseGrid, previous: ClickAnchor?) async throws {
        self.goal = goal
        self.target = target
        self.model = model
        self.grid = grid
        window = try await target.observe(goal, prefetch: target.cached, previous: previous)
    }

    func run(visual: Bool, progress: (String, String) -> Void,
             review: (Action, Target) async throws -> Void) async throws -> GoalResult {
        try await GoalLoop.run(goal: goal, initial: window.scene, notes: notes, visual: visual, previousAction: previousAction, recentCommands: recentCommands,
            refresh: {
                let fresh = try await self.target.observe(self.goal)
                guard self.window.samePage(as: fresh) else { throw SallyError("The page changed during planning.") }
                self.window = fresh
                return fresh.scene
            },
            decide: { request, image in
                let step = request.history.count + 1
                progress(image ? "Reading the window" : "Step \(step) · \(self.target.name)",
                         request.history.last ?? self.goal)
                var context = request
                if !self.model.screen.desktop.isEmpty {
                    context.desktop = self.model.screen.desktop
                }
                let result = try await self.model.decide(context, in: self.target, visual: image)
                try Task.checkCancellation()
                if result.tool == .done {
                    let current = try await self.target.observe(self.goal)
                    guard self.window.samePage(as: current) else { throw SallyError("The page changed before I could verify the result.") }
                }
                return result
            },
            perform: { move, step in
                self.willAct?(move.action)
                if ActionPolicy.needsReview([move.action], planned: true, request: self.goal, app: self.target.policyName) {
                    try await review(move.action, self.target)
                }
                try Task.checkCancellation()
                progress("Step \(step) · \(self.target.name)", Commands.describe(move.action))
                let app = self.target.name
                let effect = try await self.perform(move)
                if case .observed = effect {
                    self.didVerify?(move.action, self.target)
                    ToolMemory.record(move.action, goal: self.goal, app: app)
                } else {
                    ToolMemory.record(move.action, goal: self.goal, app: app, success: false)
                }
                return effect
            })
    }

    private func perform(_ move: GoalMove) async throws -> GoalEffect {
        // Decisions and confirmations can take seconds. Rebind before every dispatch.
        let live = try await target.observe(goal)
        try Task.checkCancellation()
        guard window.samePage(as: live) else { throw SallyError("The active page changed. Stopped before acting.") }
        var evidence: String?
        if let item = move.control {
            let index: Int
            do { index = try window.validate(item, against: live) }
            catch {
                window = live
                return .replan(live.scene, "Target changed or was ambiguous. Select another unique control or ask.")
            }
            if case .click(let label) = move.action {
                try Target.validateClick(live.snapshot.targets[index].label, requested: label)
            }
            if case .desktop(.gesture(let gesture, _, let destination)) = move.action {
                let controls = MacControls(pid: target.pid, expected: target.identity)
                func point(_ i: Int) throws -> CGPoint {
                    let (label, element) = live.snapshot.targets[i]
                    try Target.validateClick(label, requested: label.name)
                    guard let rect = label.frame else { throw SallyError("No visible bounds.") }
                    let point = CGPoint(x: rect.midX, y: rect.midY)
                    guard controls.atPoint(point, systemWide: true)?.element == element else {
                        throw SallyError("The target is covered. No gesture was sent.")
                    }
                    return point
                }
                var end: CGPoint?
                if let destination {
                    guard let other = window.scene.controls.first(where: { $0.name == destination }) else {
                        throw SallyError("The drop target changed.")
                    }
                    end = try point(window.validate(other, against: live))
                }
                let start = try point(index)
                try await grid.perform(gesture, from: start, to: end, pid: target.pid)
                if gesture == .hover {
                    try await Task.sleep(for: .milliseconds(50))
                    guard let cursor = CGEvent(source: nil)?.location, hypot(cursor.x-start.x, cursor.y-start.y) < 3 else {
                        throw SallyError("The pointer moved away.")
                    }
                    evidence = "pointer at control"
                }
            } else {
                evidence = try await target.perform(move, in: live, index: index)
            }
        } else {
            switch move.action {
            case .desktop(let task):
                target = try await target.desktop(task)
                evidence = "native operation completed"
            case .menu(let menu, let title):
                guard live.scene.menus?.contains(menu + " > " + title) == true else {
                    window = live
                    return .replan(live.scene, "That menu item is no longer enabled.")
                }
                try await target.execute(move.action)
            case .launch(let name):
                do { target = try await Launcher.open(name, from: target) }
                catch is AppNotFound { return .replan(live.scene, "No app found. Consider a folder or window, or ask.") }
                evidence = "active app is " + target.name
            case .folder(let folder):
                target = try await Launcher.openFolder(folder)
                evidence = "Finder opened " + folder.rawValue
            case .focusWindow(let title):
                target = try await WindowFocus.activate(title, from: target.pid)
                evidence = "requested window active"
            case .chromeTab(let query, let number):
                target = try await ChromeTabs.activate(query, number: number, expected: nil, from: target.pid)
                evidence = "requested tab active"
            case .copyParagraph(let index):
                _ = try await target.copyParagraph(index)
                evidence = "paragraph copied"
            case .selectParagraph, .selectText, .findInPage, .dismissOverlay, .replaceText, .editAddress:
                guard live.snapshot.focused == window.snapshot.focused else { throw SallyError("Keyboard focus changed.") }
                try await target.execute(move.action)
                evidence = "native control verified"
            case .webLink:
                try await target.execute(move.action, waitForNavigation: true)
                evidence = "link destination loaded"
            case .history, .playback:
                try await target.execute(move.action)
            case .visit(let address):
                let current = target.name.lowercased()
                target = try await Launcher.visit(address, browser: ["google chrome","safari"].contains(current) ? current : nil)
                try await target.waitForPage(address)
                evidence = "requested page loaded"
            case .settings(let pane):
                target = try await Launcher.settings(pane)
                evidence = "System Settings active"
            case .volume(let change):
                try await SystemControls.volume(change)
                evidence = "audio state verified"
            case .bluetooth(let enabled):
                target = try await Launcher.settings(.bluetooth)
                try await SystemControls.bluetooth(enabled, pid: target.pid)
                evidence = "Bluetooth state verified"
            case .scroll(let direction):
                try await grid.scroll(direction, in: target)
            case .shortcut(let keys):
                guard window.snapshot.focused == live.snapshot.focused else { throw SallyError("Keyboard focus changed.") }
                if keys == "return" { try await target.execute(.fieldReturn) }
                else if keys == "command [" || keys == "command ]" {
                    try await target.execute(.history(forward: keys == "command ]"))
                }
                else if keys == "command c" || keys == "command x" {
                    let before = NSPasteboard.general.changeCount
                    try await target.execute(move.action)
                    for _ in 0..<15 {
                        if NSPasteboard.general.changeCount != before {
                            evidence = "clipboard updated"
                            break
                        }
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    guard evidence != nil else { throw SallyError("I couldn’t verify a clipboard change.") }
                }
                else { try await target.execute(move.action) }
            default: throw SallyError("Unsupported step.")
            }
        }
        try Task.checkCancellation()
        // Observe immediately. Only poll when macOS hasn't exposed the expected result yet.
        let deadline = ContinuousClock.now + .seconds(2)
        repeat {
            try Task.checkCancellation()
            guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == target.pid else {
                throw SallyError("The active app changed unexpectedly.")
            }
            let locked = try await Target(app).locked()
            let after: ObservedWindow
            do { after = try await locked.observe(goal) }
            catch {
                // A title or URL can change between the post-action lock and scan.
                // Re-read only the same window. Never dispatch the action twice.
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline,
                      let current = try? await Target(app).locked(),
                      current.identity?.element == locked.identity?.element,
                      current.identity != locked.identity else { throw error }
                try await Task.sleep(for: .milliseconds(30))
                continue
            }
            try Task.checkCancellation()
            if let proof = evidence ?? after.evidence(after: move, from: live) {
                target = locked
                window = after
                return .observed(after.scene, proof)
            }
            if ContinuousClock.now >= deadline {
                if case .scroll = move.action {
                    target = locked
                    window = after
                    return .replan(after.scene, "Scrolling did not move the view. Try another route.")
                }
                throw SallyError("Couldn’t verify the last step. I stopped without repeating it.")
            }
            try await Task.sleep(for: .milliseconds(70))
        } while true
    }
}

private extension Target {
    func observe(_ goal: String, prefetch: ControlSnapshot? = nil, previous: ClickAnchor? = nil) async throws -> ObservedWindow {
        var state = try ObservedWindow(controls: MacControls(pid: pid, expected: identity, cached: prefetch), app: name, goal: goal, previous: previous)
        state.scene.preferredTools = ToolMemory.suggestions(goal, app: name)
        if !isBrowser || goal.contains(#/(?i)\b(menu|toolbar|bookmark|print|zoom|sidebar|export)\b/#) {
            let items = try menuChoices(for: goal)
            if !items.isEmpty { state.scene.menus = items }
        }
        return state
    }

    func perform(_ move: GoalMove, in state: ObservedWindow, index: Int) async throws -> String? {
        try state.apply(move, index: index, controls: MacControls(pid: pid, expected: identity))
    }
}
