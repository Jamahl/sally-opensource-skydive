import Foundation

/// Evidence comes from the executor, never from Muse's prediction.
public enum GoalEffect: Sendable {
    case observed(GoalScene, String)
    case failed(GoalScene, String) // Dispatched, with no visible effect. It may still have worked.
    case skipped(GoalScene, String) // Nothing was dispatched.
}

/// Muse thought aloud instead of giving a command.
struct UnclearReply: LocalizedError {
    let text: String
    var errorDescription: String? { "Glimmer didn’t return a complete next step." }
}

public struct GoalResult: Equatable, Sendable {
    public let message: String
    public let actions: Int
}

@MainActor public enum GoalLoop {
    public static let limit = 12

    /// A task's entire conversation is local to this call. Stop and override cancel the owning task.
    /// `conversation` already holds the screen and the request. `answer` puts a question to the person and waits.
    public static func run(_ start: GoalRequest, conversation: Conversation, picture: (() async throws -> Data)? = nil,
                           refresh: () async throws -> GoalScene,
                           answer: (String) async throws -> String,
                           decide: (Conversation) async throws -> GoalStep,
                           perform: (GoalMove, Int, inout Conversation) async throws -> GoalEffect) async throws -> GoalResult {
        guard !start.goal.isEmpty, start.goal.utf8.count <= 4096 else { throw SallyError("Try a shorter request.") }
        let outcome = ControlOutcome(start.goal)
        var conversation = conversation
        // The request, then each answer. Both are the person's own words.
        var goal = start.goal
        var scene = start.screen
        var actions = 0, attempts = 0, repairs = 0, waits = 0, looks = 0
        var claimed = false
        // Shown instead of Muse's own words, so a wrong time is noticed.
        var reminders = [String]()
        // Steps that must not run again: ever, or while the screen stays as they left it.
        var spent = [(step: GoalStep, until: GoalScene?)]()
        var deadline = ContinuousClock.now + .seconds(90)

        func retry(_ message: String) throws {
            repairs += 1
            guard repairs <= 3 else { throw SallyError(message) }
            conversation.observe(scene, remark: message)
        }

        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            let request = GoalRequest(goal: goal, screen: scene, notes: start.notes)
            var step: GoalStep
            var expected: ControlOutcome?
            // “Turn off autoplay” names one control and its state. No need to ask Muse about that.
            if let outcome, let option = try? outcome.resolve(in: scene) {
                if option.current == outcome.desired {
                    let fresh = try await refresh()
                    try Task.checkCancellation()
                    guard try outcome.satisfied(in: fresh) else { throw SallyError("The requested setting changed. Check it again.") }
                    return GoalResult(message: outcome.message, actions: actions)
                }
                step = GoalStep(.click, id: option.control.id)
                expected = outcome
            } else if attempts == 0, let gesture = request.namedGesture {
                step = gesture
            } else {
                do { step = try await decide(conversation) }
                catch let unclear as UnclearReply {
                    conversation.reply(unclear.text)
                    try retry("That was not a command. Reply with one command only. If what was asked for is not here, look for it or ask.")
                    continue
                }
                catch where !reminders.isEmpty && !(error is CancellationError) {
                    // Hearing only about the failure, the person would ask again and get two.
                    throw SallyError("Reminder set: " + reminders.joined(separator: "; ") + ". Then I had to stop. " + error.localizedDescription)
                }
            }
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { break }
            conversation.reply(step.line)
            switch step.tool {
            case .ask, .done:
                let text = String(step.value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
                if step.tool == .done, actions == 0, !claimed {
                    // An answer needs no action, but a finished task does. Only Muse knows which this was.
                    claimed = true
                    conversation.observe(scene, remark: "Nothing has been done yet. If the request needs a command, give it. If it was a question, repeat the answer.")
                    continue
                }
                if step.tool == .ask {
                    guard !text.isEmpty else {
                        try retry("Ask a specific question.")
                        continue
                    }
                    let reply = try await answer(text)
                    try Task.checkCancellation()
                    goal += "\n" + reply
                    deadline = .now + .seconds(90)
                    scene = try await refresh()
                    conversation.answer(reply, screen: scene)
                    continue
                }
                if !reminders.isEmpty {
                    return GoalResult(message: "Reminder set: " + reminders.joined(separator: "; "), actions: actions)
                }
                return GoalResult(message: text.isEmpty ? "Done" : text, actions: actions)
            case .look:
                // Often she only looked before the window had finished drawing. A picture takes seconds to read.
                let shown = scene
                scene = try await refresh()
                conversation.observe(scene)
                looks += 1
                if scene != shown, looks <= 2 { continue }
                guard let picture, conversation.pictures.count < 2 else {
                    throw SallyError("I couldn’t identify the target. Try naming a visible control.")
                }
                conversation.see(try await picture())
            case .wait:
                waits += 1
                guard waits <= 4 else { throw SallyError("The screen hasn’t settled. Check the active window.") }
                try await Task.sleep(for: .milliseconds(300))
                scene = try await refresh()
                conversation.observe(scene)
            default:
                guard attempts < limit else { throw SallyError("Stopped at the 12-step limit. Check the current screen.") }
                var move: GoalMove
                do { move = try request.move(for: step) }
                catch { try retry(error.localizedDescription); continue }
                move.outcome = expected
                // Pressing Next again on a new page is fine. Sending twice, or repeating something
                // that made no difference, is not.
                let consequential = ActionPolicy.isConsequential(move.action)
                if spent.contains(where: { $0.step == step && ($0.until == nil || $0.until == scene) }) {
                    try retry("That was already done. Do not repeat it. Choose a different command, or finish.")
                    continue
                }
                attempts += 1
                try Task.checkCancellation()
                let effect = try await perform(move, attempts, &conversation)
                try Task.checkCancellation()
                switch effect {
                case .observed(let next, let evidence):
                    actions += 1
                    if case .remind(let reminder) = move.action { reminders.append(reminder.summary) }
                    if let expected {
                        guard next.app == scene.app, next.site == scene.site, move.verified(in: next) else {
                            throw SallyError("The control didn’t reach the requested state. I stopped without clicking again.")
                        }
                        return GoalResult(message: expected.message, actions: actions)
                    }
                    if request.namedGesture == step { return GoalResult(message: move.summary, actions: actions) }
                    if case .desktop(.place) = move.action { return GoalResult(message: move.summary, actions: actions) }
                    if consequential || next == scene { spent.append((step, consequential ? nil : next)) }
                    scene = next
                    repairs = 0
                    conversation.observe(scene, remark: evidence)
                case .failed(let next, let reason):
                    if consequential || next == scene { spent.append((step, consequential ? nil : next)) }
                    scene = next
                    try retry(reason)
                case .skipped(let next, let reason):
                    scene = next
                    try retry(reason)
                }
            }
        }
        throw SallyError("Task timed out. Check the last change.")
    }
}
