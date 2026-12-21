import Foundation

/// Evidence comes from the executor, never from the model's prediction.
public enum GoalEffect: Sendable {
    case observed(GoalScene, String)
    case replan(GoalScene, String) // No mutation was dispatched, or a harmless scroll stalled.
}

public struct GoalResult: Equatable, Sendable {
    public let message: String
    public let needsInput: Bool
    public let actions: Int
}

@MainActor public enum GoalLoop {
    public static let limit = 12

    /// A goal's entire history is local to this call. Stop and override cancel the owning task.
    public static func run(goal: String, initial: GoalScene, notes: String = "", visual: Bool = false,
                           refresh: () async throws -> GoalScene,
                           decide: (GoalRequest, Bool) async throws -> GoalStep,
                           perform: (GoalMove, Int) async throws -> GoalEffect) async throws -> GoalResult {
        guard !goal.isEmpty, goal.utf8.count <= 4096 else { throw SallyError("Try a shorter request.") }
        var scene = initial
        var history = [String]()
        var dispatched = [(app: String, site: String, action: Action)]()
        var attempts = 0
        var completed = Set<String>()
        func fieldID(_ name: String) -> String { [scene.app, scene.site, scene.title, name].joined(separator: "\u{0}") }
        var feedback = ""
        var repairs = 0
        var waits = 0
        var images = 0
        var useImage = visual
        let deadline = ContinuousClock.now + .seconds(90)

        func retry(_ message: String) throws {
            repairs += 1
            guard repairs <= 2 else { throw SallyError(message) }
            feedback = message
        }

        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            // Remove verified fields from future choices even if a renderer renumbered its controls.
            let available = scene.controls.filter { $0.role != "field" || !completed.contains(fieldID($0.name)) }
            if !completed.isEmpty, !available.contains(where: { $0.role == "field" }),
               scene.controls.filter({ $0.role == "field" }).count == completed.count,
               goal.contains(#/(?i)^(?:(?:can|could|would) you )?(?:please )?(?:fill|put|use|enter|set)\b/#),
               !goal.contains(#/(?i)\b(then|open|show|preview|check|click|save|press|submit|send|search|switch|visit|go to)\b/#),
               history.count == completed.count {
                return GoalResult(message: "Verified \(completed.count) fields.", needsInput: false, actions: history.count)
            }
            let visible = GoalScene(app: scene.app, title: scene.title, site: scene.site, controls: available, text: scene.text)
            let request = GoalRequest(goal: goal, screen: visible, history: history, feedback: feedback, background: notes)
            if useImage { images += 1 }
            let step = try await decide(request, useImage)
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { break }
            useImage = false
            switch step.tool {
            case .ask, .done:
                let text = String(step.value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
                if step.tool == .done && !feedback.isEmpty {
                    try retry("The last step was not verified. Choose another route or ask the user.")
                    continue
                }
                if step.tool == .done && history.isEmpty && !request.readOnly &&
                    !goal.contains(#/(?i)\b(find|look up|read|check|tell|compare|show|report|summari[sz]e)\b/#) {
                    try retry("No actions have been performed. Use a tool or ask for clarification.")
                    continue
                }
                guard !text.isEmpty || !history.isEmpty && step.tool == .done else {
                    try retry("Include a short answer or ask a specific question.")
                    continue
                }
                return GoalResult(message: text.isEmpty ? (history.last ?? "") : text, needsInput: step.tool == .ask, actions: history.count)
            case .inspect:
                guard images < 2 else { throw SallyError("I couldn’t identify the target. Try naming a visible control.") }
                useImage = true
                scene = try await refresh()
            case .wait:
                guard waits < 2 else { throw SallyError("The screen hasn’t settled. Check the active window.") }
                waits += 1
                try await Task.sleep(for: .milliseconds(250))
                scene = try await refresh()
            default:
                guard attempts < limit else { throw SallyError("Stopped at the 12-step limit. Check the current screen.") }
                let move: GoalMove
                do { move = try request.move(for: step) }
                catch { try retry(error.localizedDescription); continue }
                let repeated = dispatched.contains { $0.app == scene.app && $0.site == scene.site && $0.action == move.action }
                if repeated, case .scroll = move.action {
                    if !feedback.isEmpty { try retry("Scroll stalled. Use a different control or ask."); continue }
                } else if repeated {
                    try retry("Already tried that action. Do not repeat it. Use a different route or ask.")
                    continue
                }
                attempts += 1
                try Task.checkCancellation()
                let effect = try await perform(move, attempts)
                try Task.checkCancellation()
                switch effect {
                case .observed(let next, let evidence):
                    dispatched.append((scene.app, scene.site, move.action))
                    if case .fill(let name, _) = move.action { completed.insert(fieldID(name)) }
                    var record = String((move.summary + " — " + evidence).prefix(220))
                    if goal.contains(#/(?i)\b(compare|cheapest|cost|price|lowest|highest|research)\b/#) {
                        let facts = scene.text.filter { $0.contains(where: \.isNumber) }.prefix(4)
                        if !facts.isEmpty { record += " · " + facts.joined(separator: " | ").prefix(300) }
                    }
                    scene = next
                    feedback = ""
                    history.append(record)
                case .replan(let next, let reason):
                    if case .scroll = move.action { dispatched.append((scene.app, scene.site, move.action)) }
                    scene = next
                    try retry(reason)
                }
            }
        }
        throw SallyError("Task timed out. Check the last change.")
    }
}
