import AppKit
import SallyCore

/// The session owns cancellation and review. This object lives only for one user request.
@MainActor final class MacGoal {
    let goal: String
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
        try await GoalLoop.run(goal: goal, initial: window.scene, notes: notes, visual: visual,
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
                let result = try await self.model.decide(request, in: self.target, visual: image)
                try Task.checkCancellation()
                if result.tool == .done {
                    let current = try await self.target.observe(self.goal)
                    guard self.window.samePage(as: current) else { throw SallyError("The page changed before I could verify the result.") }
                }
                return result
            },
            perform: { move, step in
                if ActionPolicy.needsReview([move.action], planned: true, request: self.goal) {
                    try await review(move.action, self.target)
                }
                try Task.checkCancellation()
                progress("Step \(step) · \(self.target.name)", Commands.describe(move.action))
                return try await self.perform(move)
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
            evidence = try await target.perform(move, in: live, index: index)
        } else {
            switch move.action {
            case .launch(let name):
                target = try await Launcher.open(name)
                evidence = "active app is " + target.name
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
                try grid.scroll(direction)
            case .shortcut(let keys):
                guard window.snapshot.focused == live.snapshot.focused else { throw SallyError("Keyboard focus changed.") }
                if keys == "return" { try await target.execute(.fieldReturn) }
                else if keys == "command [" || keys == "command ]" {
                    try await target.execute(.history(forward: keys == "command ]"))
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
            let after = try await locked.observe(goal)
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
        try ObservedWindow(controls: MacControls(pid: pid, expected: identity, cached: prefetch), app: name, goal: goal, previous: previous)
    }

    func perform(_ move: GoalMove, in state: ObservedWindow, index: Int) async throws -> String? {
        try state.apply(move, index: index, controls: MacControls(pid: pid, expected: identity))
    }
}
