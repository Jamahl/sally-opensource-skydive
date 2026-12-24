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
                           previousAction: String? = nil, recentCommands: [String]? = nil,
                           refresh: () async throws -> GoalScene,
                           decide: (GoalRequest, Bool) async throws -> GoalStep,
                           perform: (GoalMove, Int) async throws -> GoalEffect) async throws -> GoalResult {
        guard !goal.isEmpty, goal.utf8.count <= 4096 else { throw SallyError("Try a shorter request.") }
        let form = FormPreview(goal)
        let outcome = ControlOutcome(goal)
        // Only check explicit trailing click instructions. Never treat quoted or
        // dictated text as permission to press a control.
        let finalClick = goal.firstMatch(of: #/(?i) (?:and(?: then)?|then) (?:please )?((?:click|tap) .+)$/#)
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
               finalClick == nil, !goal.contains(#/(?i)\b(then|open|show|preview|check|click|save|press|submit|send|search|switch|visit|go to)\b/#),
               history.count == completed.count {
                return GoalResult(message: "Verified \(completed.count) fields.", needsInput: false, actions: history.count)
            }
            var visible = GoalScene(app: scene.app, title: scene.title, site: scene.site, controls: available, text: scene.text)
            visible.menus = scene.menus
            visible.preferredTools = scene.preferredTools
            var request = GoalRequest(goal: goal, screen: visible, history: history, feedback: feedback, background: notes)
            request.recentCommands = recentCommands
            if history.isEmpty { request.previousAction = previousAction }
            if useImage { images += 1 }
            let step: GoalStep
            if let outcome, !request.readOnly, let option = try outcome.resolve(in: visible) {
                step = GoalStep(.click, id: option.control.id, value: outcome.desired.rawValue)
            } else if let gesture = request.namedGesture {
                step = gesture
            } else if let form {
                guard scene.app == initial.app, scene.site == initial.site else {
                    throw SallyError("The form changed. Stopped before the next step.")
                }
                guard let next = form.step(in: visible, filled: !completed.isEmpty) else {
                    if waits == 0 {
                        waits += 1
                        scene = try await refresh()
                        continue
                    }
                    throw SallyError("I couldn’t verify a unique form field or Preview button.")
                }
                step = next
            } else {
                step = try await decide(request, useImage)
            }
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { break }
            useImage = false
            // Model and local matches share the same state check. A requested
            // state is never permission to toggle an already satisfied control.
            if !request.readOnly, step.tool == .click, let desired = ControlOutcome.State(rawValue: step.value),
               let control = visible.controls.first(where: { $0.id == step.id }),
               let option = ControlOutcome.Option(control), option.current == desired {
                let expected = ControlOutcome(subject: option.subject, desired: desired)
                let fresh = try await refresh()
                try Task.checkCancellation()
                guard fresh.app == scene.app, fresh.site == scene.site, try expected.satisfied(in: fresh) else {
                    throw SallyError("The requested setting changed. Check it again.")
                }
                guard outcome == expected || !goal.contains(#/(?i)\b(and|then|after|before|also)\b/#) else {
                    return GoalResult(message: "That setting already matches. What should I do next?",
                                      needsInput: true, actions: history.count)
                }
                return GoalResult(message: expected.message, needsInput: false, actions: history.count)
            }
            switch step.tool {
            case .ask, .done:
                let text = String(step.value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
                if step.tool == .done, !request.readOnly, let finalClick,
                   !goal.contains(#/(?i)\b(type|write|dictate|say|search|called|named|without|not|never|don't|don’t)\b/#),
                   let actions = Commands.parse(String(finalClick.1)), actions.count == 1,
                   case .click(let requested) = actions[0] {
                    let clicked = dispatched.compactMap { move -> String? in
                        guard case .click(let name) = move.action else { return nil }
                        return name
                    }
                    if clicked.isEmpty {
                        try retry("The requested final click has not been observed. Recheck current controls or ask for clarification.")
                        continue
                    }
                    // A different or ambiguous label isn't proof, but may have
                    // effected the request. Never ask the model to retry it.
                    if !clicked.contains(where: { $0.caseInsensitiveCompare(requested) == .orderedSame }) {
                        return GoalResult(message: "I couldn’t verify the requested final click. Check the current screen.",
                                          needsInput: true, actions: history.count)
                    }
                }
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
                    if move.requiresStateVerification {
                        guard next.app == scene.app, next.site == scene.site, move.verified(in: next) else {
                            throw SallyError("The control didn’t reach the requested state. I stopped without clicking again.")
                        }
                        if let outcome, move.outcome == outcome {
                            return GoalResult(message: outcome.message,
                                              needsInput: false, actions: history.count + 1)
                        }
                    }
                    if request.namedGesture == step || (step.tool == .arrange && step.value == "transfer") {
                        return GoalResult(message: move.summary, needsInput: false, actions: history.count + 1)
                    }
                    dispatched.append((scene.app, scene.site, move.action))
                    if case .fill(let name, _) = move.action { completed.insert(fieldID(name)) }
                    var record = String((move.summary + " — " + evidence).prefix(220))
                    if goal.contains(#/(?i)\b(compare|cheapest|cost|price|lowest|highest|research)\b/#) {
                        let facts = scene.text.filter { $0.contains(where: \.isNumber) }.prefix(4)
                        if !facts.isEmpty { record += " · " + facts.joined(separator: " | ").prefix(300) }
                    }
                    if let form, case .click = move.action {
                        var observed = next
                        for _ in 0..<4 where !form.appeared(from: scene, to: observed) {
                            try await Task.sleep(for: .milliseconds(75))
                            observed = try await refresh()
                        }
                        try Task.checkCancellation()
                        guard observed.app == initial.app, observed.site == initial.site,
                              form.appeared(from: scene, to: observed) else {
                            throw SallyError("Clicked Preview once but couldn’t verify the preview.")
                        }
                        return GoalResult(message: "Field verified and preview opened.", needsInput: false, actions: history.count + 1)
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

// For an explicit field + preview request, both effects are required. IDs are
// rebound on every observation and still pass through move(), review and AX.
private struct FormPreview {
    let field: String
    let value: String

    init?(_ goal: String) {
        guard let parts = goal.wholeMatch(of: #/(?i)(?:(?:can|could|would) you )?(?:please )?put ([\p{L}\d .'-]{1,80}?) (?:as|in|into) (?:my |the )?([\p{L} ]{1,40}?)(?: field)?(?:,? and(?: then)?|,? then) (?:show(?: me)?|open|click(?: on)?) (?:the )?preview(?: button)?[.!?]?/#),
              !parts.1.contains(#/(?i)\b(and|then|don't|not|never)\b/#),
              !parts.2.contains(#/(?i)\b(and|then|not|never)\b/#) else { return nil }
        field = parts.2.lowercased()
        value = String(parts.1)
    }

    func step(in scene: GoalScene, filled: Bool) -> GoalStep? {
        let options = scene.controls.filter {
            $0.role == (filled ? "button" : "field") && $0.name.lowercased() == (filled ? "preview" : field)
        }
        guard options.count == 1 else { return nil }
        return GoalStep(filled ? .click : .fill, id: options[0].id, value: filled ? "" : value)
    }

    func appeared(from before: GoalScene, to after: GoalScene) -> Bool {
        let old = Set(before.text + [before.title])
        return (after.text + [after.title]).contains { !old.contains($0) && $0.contains(#/(?i)\bpreview\b/#) }
    }
}
