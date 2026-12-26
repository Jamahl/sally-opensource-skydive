import AppKit
import SallyCore

/// The screen, already described to Muse before the person finished talking.
struct PreparedScreen: Sendable {
    let numbers: ControlNumbers
    let window: ObservedWindow
    let conversation: Conversation
    let menus: [String]
}

/// The session owns cancellation and review. This object lives only for one user request.
@MainActor final class MacGoal {
    private var goal: String
    var previousAction: String?
    var recentCommands: [String]?
    var didVerify: ((Action, Target) -> Void)?
    /// Called with each chosen step before any review.
    var willAct: ((Action) -> Void)?
    private(set) var target: Target
    private let model: LocalModel
    private let grid: MouseGrid
    private let numbers: ControlNumbers
    /// Nil while the app in front has no window.
    private var window: ObservedWindow?
    /// The window as it was when the current step was chosen.
    private var decided: ObservedWindow?
    private var conversation: Conversation
    /// Every enabled menu command of one app. Read once, because that can take 150 ms.
    private var menus: (pid: pid_t, items: [String])?
    /// The last reminder that reached Reminders, in words.
    private var saved: String?
    private let previous: ClickAnchor?
    static var notes: String { UserDefaults.standard.string(forKey: VoiceWorkflow.contextKey) ?? "" }

    init(_ goal: String, in target: Target, model: LocalModel, grid: MouseGrid, previous: ClickAnchor?, prepared: PreparedScreen?) async throws {
        self.goal = goal
        self.target = target
        self.model = model
        self.grid = grid
        numbers = prepared?.numbers ?? ControlNumbers()
        self.previous = previous
        window = target.identity == nil ? nil : try await target.observe(numbers, prefetch: target.cached)
        if let prepared, let window, prepared.conversation.follows(to: window.scene(notes: Self.notes)) {
            conversation = prepared.conversation
            menus = (target.pid, prepared.menus)
        } else {
            conversation = Conversation(screen: window?.scene(notes: Self.notes) ?? Self.bare(target), notes: Self.notes)
        }
    }

    private static func bare(_ target: Target) -> GoalScene { GoalScene(app: target.name, title: "", controls: []) }

    private var scene: GoalScene {
        var scene = window?.scene(for: goal, notes: Self.notes) ?? Self.bare(target)
        if let menus, menus.pid == target.pid { scene.menus = Target.menus(menus.items, for: goal) }
        return scene
    }

    func run(visual: Bool, progress: (String, String) -> Void, answer: (String) async throws -> String,
             review: (Action, Target) async throws -> Void) async throws -> GoalResult {
        await readMenus()
        decided = window
        let start = scene
        var context = [Reminder.clock()]
        if !model.screen.desktop.isEmpty { context.append("Other open windows: " + model.screen.desktop.joined(separator: " | ")) }
        if let recentCommands { context.append("Earlier requests, already finished: " + recentCommands.joined(separator: "; ")) }
        if let previousAction { context.append("The last thing done here: " + previousAction) }
        if let window {
            let controls = MacControls(pid: target.pid, expected: target.identity)
            if let pointer = CGEvent(source: nil)?.location, let element = controls.atPoint(pointer, systemWide: true)?.element,
               let name = window.describe(element) { context.append("The pointer is over " + name) }
            if let previous, (try? previous.resolve(in: window.snapshot)) != nil, let name = window.describe(previous.element) {
                context.append("The last control clicked was " + name)
            }
        }
        if let useful = ToolMemory.suggestions(goal, app: target.name) { context.append("Commands that worked here before: " + useful.joined(separator: ", ")) }
        conversation.ask(goal, screen: start, context: context)
        if visual { conversation.see(try await model.picture(of: target)) }
        return try await GoalLoop.run(GoalRequest(goal: goal, screen: start, notes: Self.notes), conversation: conversation,
            picture: { try await self.model.picture(of: self.target) },
            refresh: {
                try await self.look()
                self.decided = self.window
                return self.scene
            },
            answer: { question in
                let reply = try await answer(question)
                // Controls that share a word with the answer now belong in the list.
                self.goal += "\n" + reply
                return reply
            },
            decide: { conversation in
                // Muse still has to say she is finished. The person shouldn't wait for that to know it is saved.
                if let reminder = self.saved { progress("Reminder set", reminder) } else { progress(self.target.name, self.goal) }
                return try await self.model.decide(conversation)
            },
            perform: { move, step, conversation in
                self.willAct?(move.action)
                if try await self.needsReview(move, &conversation) {
                    try await self.look()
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

    private func needsReview(_ move: GoalMove, _ conversation: inout Conversation) async throws -> Bool {
        guard ActionPolicy.needsReview([move.action], invented: move.invented, app: target.policyName) else { return false }
        guard move.action == .shortcut("return"), !ActionPolicy.entersTerminal([move.action], app: target.policyName) else { return true }
        // Return searches in a search field. In an app it may only finish a line, so ask Muse. On a web page
        // the page itself could mislead her, so the person decides.
        if window?.searching == true { return false }
        if window?.focusedOnPage != false { return true }
        return try await model.returnSends(&conversation)
    }

    /// Look again at the same app. It may have swapped its window, as many do while starting.
    private func look() async throws {
        guard let app = Target.foreground, app.processIdentifier == target.pid else {
            throw SallyError("The active app changed. Stopped before the next step.")
        }
        guard let fresh = try? await Target(app).locked() else {
            window = nil
            return
        }
        target = fresh
        window = try await fresh.observe(numbers)
    }

    private func readMenus() async {
        guard menus?.pid != target.pid, window != nil else { return }
        menus = (target.pid, (try? await target.menuItems()) ?? [])
    }

    private func perform(_ move: GoalMove) async throws -> GoalEffect {
        defer { decided = window }
        // Decisions and confirmations take time. Look again before every step.
        try await look()
        try Task.checkCancellation()
        let before = window
        var evidence: String?
        do {
            if let item = move.control {
                guard let decided, let before, let index = try? decided.validate(item, against: before) else {
                    return .skipped(scene, "Nothing was done, because that control changed first. Choose again.")
                }
                evidence = try await act(move, on: item, at: index, in: before)
            } else {
                // A step without a target goes to whichever window is in front, so it must still be the same one.
                if let decided, decided.snapshot.window.element != before?.snapshot.window.element {
                    return .skipped(scene, "Nothing was done, because the window changed first. Choose again.")
                }
                if case .shortcut = move.action, decided?.snapshot.focused != before?.snapshot.focused {
                    return .skipped(scene, "Nothing was done, because the cursor moved first. Choose again.")
                }
                evidence = try await act(move)
            }
        } catch let error as CancellationError { throw error
        } catch {
            // It may have partly worked. Show Muse the result instead of giving up.
            _ = try await settle(limit: .milliseconds(400), following: false) { _ in true }
            return .failed(scene, "That did not work: " + error.localizedDescription)
        }
        let (limit, following): (Duration, Bool) = switch move.action {
        case .launch, .visit, .settings, .folder, .focusWindow, .chromeTab, .webLink: (.seconds(4), true)
        case .click, .menu, .shortcut, .desktop, .dismissOverlay, .history, .remind: (.milliseconds(1500), true)
        default: (.milliseconds(1500), false)
        }
        let proof = evidence
        let changed = try await settle(limit: limit, following: following) { after in
            guard proof == nil, let before else { return true }
            return after.evidence(after: move, from: before) != nil
        }
        await readMenus()
        if let evidence { return .observed(scene, evidence) }
        guard changed, let window else { return .failed(scene, "That made no visible difference.") }
        return .observed(scene, before.flatMap { window.evidence(after: move, from: $0) } ?? "")
    }

    /// Wait for the effect, then for the window to stop changing. A new app can take half a second to show
    /// its first window. `following` allows for a step that opens another app or window.
    private func settle(limit: Duration, following: Bool, until effect: (ObservedWindow) -> Bool) async throws -> Bool {
        let start = ContinuousClock.now
        var changed: ContinuousClock.Instant?
        var last: (window: ObservedWindow, since: ContinuousClock.Instant)?
        while true {
            try Task.checkCancellation()
            let front = Target.foreground
            guard following || front?.processIdentifier == target.pid else {
                throw SallyError("The active app changed. Stopped before the next step.")
            }
            if let front, front != .current, let locked = try? await Target(front).locked(),
               let seen = try? await locked.observe(numbers) {
                target = locked
                window = seen
                if changed != nil || effect(seen) {
                    let since = changed ?? .now
                    changed = since
                    // A new row can appear well after the first change. A video or clock never stops changing.
                    if let last, last.window.matches(seen), ContinuousClock.now - last.since > .milliseconds(250) { return true }
                    if ContinuousClock.now - since > .milliseconds(1000) { return true }
                }
                if last?.window.matches(seen) != true { last = (seen, .now) }
            } else {
                last = nil
                if ContinuousClock.now - start > limit {
                    // The app is open without a window. Muse can still make one.
                    if let front, front != .current { target = Target(front) }
                    window = nil
                    return false
                }
            }
            if changed == nil, ContinuousClock.now - start > limit { return false }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func act(_ move: GoalMove, on item: GoalControl, at index: Int, in live: ObservedWindow) async throws -> String? {
        if case .click(let label) = move.action {
            try Target.validateClick(live.snapshot.targets[index].label, requested: label)
        }
        guard case .desktop(.gesture(let gesture, _, _)) = move.action else {
            let label = live.snapshot.targets[index].label
            if label.isRead, let frame = label.frame {
                try await target.press(.init(element: live.snapshot.window.element, item: .init(label.name, titled: true),
                                             role: label.role, frame: frame, url: nil), asked: label.name, grid: grid)
                return nil
            }
            return try live.apply(move, index: index, controls: MacControls(pid: target.pid, expected: target.identity))
        }
        let controls = MacControls(pid: target.pid, expected: target.identity)
        func point(_ i: Int) throws -> CGPoint {
            let (label, element) = live.snapshot.targets[i]
            try Target.validateClick(label, requested: label.name)
            guard let rect = label.frame else { throw SallyError("No visible bounds.") }
            let point = CGPoint(x: rect.midX, y: rect.midY)
            if label.isRead { try controls.checkPoint(point, in: live.snapshot.window) }
            else if controls.atPoint(point, systemWide: true)?.element != element {
                throw SallyError("The target is covered. No gesture was sent.")
            }
            return point
        }
        let end = try move.destination.map { try point(live.validate($0, against: live)) }
        let start = try point(index)
        try await grid.perform(gesture, from: start, to: end, pid: target.pid)
        guard gesture == .hover else { return nil }
        try await Task.sleep(for: .milliseconds(50))
        guard let cursor = CGEvent(source: nil)?.location, hypot(cursor.x-start.x, cursor.y-start.y) < 3 else {
            throw SallyError("The pointer moved away.")
        }
        return "The pointer is there."
    }

    private func act(_ move: GoalMove) async throws -> String? {
        var evidence: String?
        switch move.action {
        case .desktop(let task):
            target = try await target.desktop(task)
            evidence = "That worked."
        case .menu(let menu, let title):
            try await target.execute(.menu(menu, title))
        case .launch(let name):
            target = try await Launcher.open(name, from: target)
            evidence = target.name + " is in front."
        case .folder(let folder):
            target = try await Launcher.openFolder(folder)
            evidence = "Finder opened " + folder.rawValue + "."
        case .focusWindow(let title):
            target = try await WindowFocus.activate(title, from: target.pid)
            evidence = "That window is in front."
        case .chromeTab(let query, let number):
            target = try await ChromeTabs.activate(query, number: number, expected: nil, from: target.pid)
            evidence = "That tab is in front."
        case .copyParagraph(let index):
            _ = try await target.copyParagraph(index)
            evidence = "The paragraph was copied."
        case .selectParagraph, .selectText, .findInPage, .dismissOverlay, .replaceText, .editAddress:
            try await target.execute(move.action)
            evidence = "That worked."
        case .webLink:
            try await target.execute(move.action, waitForNavigation: true)
            evidence = "The link opened."
        case .history, .playback:
            try await target.execute(move.action)
        case .visit(let address):
            let current = target.name.lowercased()
            target = try await Launcher.visit(address, browser: ["google chrome","safari"].contains(current) ? current : nil)
            try await target.waitForPage(address)
            evidence = "The page loaded."
        case .settings(let pane):
            target = try await Launcher.settings(pane)
            evidence = "System Settings is in front."
        case .volume(let change):
            try await SystemControls.volume(change)
            evidence = "The sound changed."
        case .bluetooth(let enabled):
            target = try await Launcher.settings(.bluetooth)
            try await SystemControls.bluetooth(enabled, pid: target.pid)
            evidence = "Bluetooth changed."
        case .remind(let reminder):
            try await ReminderStore.add(reminder)
            saved = reminder.summary
            evidence = "The reminder is set: " + reminder.summary
        case .scroll(let direction):
            try await grid.scroll(direction, in: target)
        case .shortcut(let keys):
            if keys == "return" { try await target.execute(.fieldReturn) }
            else if keys == "command [" || keys == "command ]" {
                try await target.execute(.history(forward: keys == "command ]"))
            }
            else if keys == "command c" || keys == "command x" {
                let before = NSPasteboard.general.changeCount
                try await target.execute(move.action)
                for _ in 0..<15 {
                    if NSPasteboard.general.changeCount != before {
                        evidence = "It is on the clipboard."
                        break
                    }
                    try await Task.sleep(for: .milliseconds(20))
                }
                guard evidence != nil else { throw SallyError("I couldn’t verify a clipboard change.") }
            }
            else { try await target.execute(move.action) }
        default: throw SallyError("Unsupported step.")
        }
        return evidence
    }
}

extension Target {
    func observe(_ numbers: ControlNumbers, prefetch: ControlSnapshot? = nil) async throws -> ObservedWindow {
        let controls = MacControls(pid: pid, expected: identity, cached: prefetch)
        let state = try controls.taskSnapshot(forPlanner: true)
        let bare = state.page == nil && state.panels[.dialog] == nil && ScreenMap.isBare(state.targets.count + state.excerpts.count)
        let lines = bare ? await readLines() : []
        try Task.checkCancellation()
        return try ObservedWindow(state, lines: lines, controls: controls, app: name, numbers: numbers)
    }

    /// Describe the screen before there is a request, so Muse can read it early. Carries on from the last look if it can.
    func prepare(notes: String, after last: PreparedScreen? = nil) async throws -> PreparedScreen {
        let target = try await locked()
        if let last {
            let window = try await target.observe(last.numbers), scene = window.scene(notes: notes)
            if last.conversation.follows(to: scene) {
                var conversation = last.conversation
                conversation.show(scene)
                return PreparedScreen(numbers: last.numbers, window: window, conversation: conversation, menus: last.menus)
            }
        }
        let numbers = ControlNumbers()
        let window = try await target.observe(numbers)
        return PreparedScreen(numbers: numbers, window: window, conversation: Conversation(screen: window.scene(notes: notes), notes: notes),
                              menus: (try? await target.menuItems()) ?? [])
    }
}
