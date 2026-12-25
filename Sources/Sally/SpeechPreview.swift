import Foundation
import SallyCore

/// One utterance, no executor. A changed transcript invalidates its proposed action.
@MainActor final class SpeechPreview {
    private var phrase = ""
    private var parsed: [Action]?
    private var interpretation: Task<Void, Never>?
    private var prediction: Task<Action?, Never>?
    private var discovery: Task<Void, Never>?
    /// What Muse has been shown of the window in front. Kept from one request to the next.
    private var prepared: (pid: pid_t, screen: Task<PreparedScreen?, Never>)?
    private var preparedPhrase = false
    private var lastLook: (at: ContinuousClock.Instant, pid: pid_t, generation: UInt64)?
    private var owner: pid_t?
    private var lastIdleScan: ContinuousClock.Instant?

    // Driven by Session's existing listening heartbeat. Do not overlap scans
    // or collect planning excerpts while idle. Drop unfinished background trees.
    func prime(_ target: Target?, revision: ScreenRevision, model: LocalModel) {
        guard phrase.isEmpty else { return }
        guard let target else { clear(); return }
        if owner != target.pid { clear() }
        keepRead(target, revision: revision, model: model)
        // Avoid running a failed 80 ms probe on every video frame or complex page.
        if snapshot == nil, let lastIdleScan, ContinuousClock.now - lastIdleScan < .milliseconds(950) { return }
        if let snapshot, !revision.predatesCurrentView(snapshot.created),
           ContinuousClock.now - snapshot.created < .milliseconds(850) { return }
        lastIdleScan = .now
        discover(target, idle: true)
    }
    private(set) var snapshot: ControlSnapshot?

    func update(_ text: String, target: Target, model: LocalModel) {
        if owner != target.pid { clear() }
        guard text != phrase else { return }
        interpretation?.cancel()
        prediction?.cancel()
        prediction = nil
        parsed = nil
        phrase = text
        guard text.utf8.count <= 256 else { clear(); return }
        // Start accessibility requests in parallel with parsing the partial.
        if discovery == nil, snapshot == nil, text.contains(#/(?i)^(?:(?:can|could|would) you )?(?:please )?(?:click|tap|focus|fill|enter|type|the one|open|go to|show|bring up|pull up|take me to)\b/#) {
            discover(target)
        }
        if text.contains(#/(?i)^(?:(?:can|could|would) you )?(?:please )?(?:click|tap)\b/#) {
            model.screen.prepareClick(pid: target.pid)
        }
        interpretation = Task {
            let actions = await Self.parse(text)
            guard !Task.isCancelled else { return }
            parsed = actions
            owner = target.pid
            switch actions?.first {
            case .fill, .focus, .click, .input, .personal, .launch: discover(target)
            case .search where target.isBrowser: prepareForPhrase(target, model: model)
            case nil:
                if model.routerReady, let request = BrowserRequest(text), target.isBrowser {
                    let route = Task { await model.predict(request) }
                    prediction = route
                    if await route.value != nil || Task.isCancelled { return }
                }
                prepareForPhrase(target, model: model)
            default: break
            }
        }
    }

    // Reading a busy window takes Muse one to three seconds, longer than most requests take to say.
    // So she reads it once it has settled, and then only what changes. A video never settles.
    private func keepRead(_ target: Target, revision: ScreenRevision, model: LocalModel) {
        guard model.ready else { return }
        if let last = lastLook, last.pid == target.pid {
            guard last.generation != revision.generation,
                  ContinuousClock.now - last.at > (revision.stable ? .seconds(1) : .seconds(5)) else { return }
        }
        lastLook = (.now, target.pid, revision.generation)
        prepare(target, model: model)
    }

    private func prepare(_ target: Target, model: LocalModel) {
        let last = prepared?.pid == target.pid ? prepared?.screen : nil
        let notes = MacGoal.notes
        prepared = (target.pid, Task {
            let last = await last?.value
            guard let screen = try? await target.prepare(notes: notes, after: last) else { return last }
            model.read(screen.conversation)
            return screen
        })
    }

    // No instant command fits so far, so this is probably Muse's to answer. Take a last look while the person talks.
    private func prepareForPhrase(_ target: Target, model: LocalModel) {
        guard !preparedPhrase, model.ready else { return }
        preparedPhrase = true
        prepare(target, model: model)
    }

    private nonisolated static func parse(_ text: String) async -> [Action]? {
        Task.isCancelled ? nil : Commands.parseSpeech(text)
    }

    // Never block a final command on an unfinished scan. MacControls checks
    // freshness, window identity and the live element again before use.
    private func discover(_ target: Target, idle: Bool = false) {
        owner = target.pid
        guard discovery == nil else { return }
        if let snapshot, ContinuousClock.now - snapshot.created < .milliseconds(500) { return }
        discovery = Task(priority: idle ? .utility : .userInitiated) {
            let state = try? await Self.read(target, idle: idle)
            guard !Task.isCancelled else { return }
            discovery = nil
            snapshot = state
            // A short idle scan may have missed a complex page as speech began.
            if idle, state == nil, !phrase.isEmpty { discover(target) }
        }
    }

    private nonisolated static func read(_ target: Target, idle: Bool) async throws -> ControlSnapshot? {
        try Task.checkCancellation()
        let controls = MacControls(pid: target.pid)
        var state = try controls.scan(in: controls.windowIdentity(), budget: idle ? 0.08 : 1.2)
        if idle && !state.complete { return nil }
        state.prefetched = true
        state.focused = asElement(controls.app.read("AXFocusedUIElement"))
        return state
    }

    func snapshot(for target: Target?) -> ControlSnapshot? {
        guard let target, owner == target.pid else { return nil }
        return snapshot
    }

    func actions(for final: String) -> [Action]? { final == phrase ? parsed : nil }

    func takePrediction(for final: String, target: Target?) -> Task<Action?, Never>? {
        guard let target, owner == target.pid, final == phrase else { return nil }
        defer { prediction = nil }
        return prediction
    }

    /// Hand over the early reading. It stays useful even if the last words changed.
    func preparation(for target: Target?) -> Task<PreparedScreen?, Never>? {
        guard let target, prepared?.pid == target.pid else { return nil }
        return prepared?.screen
    }

    /// Listening has stopped.
    func forget() {
        clear()
        prepared = nil
        lastLook = nil
    }

    func clear() {
        preparedPhrase = false
        interpretation?.cancel()
        discovery?.cancel()
        prediction?.cancel()
        interpretation = nil
        discovery = nil
        prediction = nil
        phrase = ""
        parsed = nil
        snapshot = nil
        owner = nil
        lastIdleScan = nil
    }
}
