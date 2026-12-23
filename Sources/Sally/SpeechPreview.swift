import Foundation
import SallyCore

/// One utterance, no executor. A changed transcript invalidates its proposed action.
@MainActor final class SpeechPreview {
    private var phrase = ""
    private var parsed: [Action]?
    private var interpretation: Task<Void, Never>?
    private var prediction: Task<Action?, Never>?
    private var discovery: Task<Void, Never>?
    private var planning: Bool?
    private var owner: pid_t?

    // Driven by Session's existing one-second heartbeat. Do not overlap scans
    // or collect planning excerpts while idle. Drop unfinished background trees.
    func prime(_ target: Target?) {
        guard phrase.isEmpty else { return }
        guard let target else { clear(); return }
        if owner != target.pid { clear() }
        discover(target, forPlanner: false, idle: true)
    }
    private(set) var snapshot: ControlSnapshot?

    func update(_ text: String, target: Target, model: LocalModel, recent: RecentCommands = RecentCommands()) {
        if owner != target.pid { clear() }
        guard text != phrase else { return }
        interpretation?.cancel()
        prediction?.cancel()
        prediction = nil
        parsed = nil
        phrase = text
        guard text.utf8.count <= 256 else { clear(); return }
        // Start accessibility requests in parallel with parsing the partial.
        if planning == nil, text.contains(#/(?i)^(?:(?:can|could|would) you )?(?:please )?(?:click|tap|focus|fill|enter|type|the one)\b/#) {
            discover(target, forPlanner: false)
        }
        if text.contains(#/(?i)^(?:(?:can|could|would) you )?(?:please )?(?:click|tap)\b/#) {
            model.screen.prepareClick(pid: target.pid)
        }
        interpretation = Task {
            let actions = await Self.parse(text)
            guard !Task.isCancelled else { return }
            parsed = actions
            switch actions?.first {
            case .fill, .focus, .click, .input, .personal:
                discover(target, forPlanner: false)
            case nil:
                if model.ready, var request = GoalRequest.quickIntent(text, app: target.name) {
                    request.recentCommands = recent.summaries()
                    discover(target, forPlanner: nil)
                    prediction = Task {
                        do { try await Task.sleep(for: .milliseconds(90)) } catch { return nil }
                        return await model.predict(request)
                    }
                } else if model.routerReady, let request = BrowserRequest(text), target.isBrowser {
                    discover(target, forPlanner: nil)
                    prediction = Task { await model.predict(request) }
                } else {
                    let verb = text.lowercased().split(separator: " ").first ?? ""
                    let plan = ["find","compare","look","research","use","give","get","put","i","what","describe"].contains(verb)
                    let controls = ["click","tap","fill","focus","enter"].contains(verb) ||
                        (verb == "search" && !target.isBrowser)
                    discover(target, forPlanner: plan ? true : controls ? false : nil)
                }
            default:
                discover(target, forPlanner: nil)
            }
        }
    }

    private nonisolated static func parse(_ text: String) async -> [Action]? {
        Task.isCancelled ? nil : Commands.parseSpeech(text)
    }

    // Never block a final command on an unfinished scan. MacControls checks
    // freshness, window identity and the live element again before use.
    private func discover(_ target: Target, forPlanner next: Bool?, idle: Bool = false) {
        owner = target.pid
        if next != planning {
            discovery?.cancel()
            discovery = nil
            snapshot = nil
            planning = next
        }
        guard let next, discovery == nil else { return }
        if let snapshot, ContinuousClock.now - snapshot.created < .milliseconds(next ? 250 : 500) { return }
        discovery = Task(priority: idle ? .utility : .userInitiated) {
            let state = try? await Self.read(target, planning: next, idle: idle)
            guard !Task.isCancelled else { return }
            discovery = nil
            snapshot = state
            // A short idle scan may have missed a complex page as speech began.
            if idle, state == nil, !phrase.isEmpty { discover(target, forPlanner: false) }
        }
    }

    private nonisolated static func read(_ target: Target, planning: Bool, idle: Bool) async throws -> ControlSnapshot? {
        try Task.checkCancellation()
        let controls = MacControls(pid: target.pid)
        if planning { return try controls.taskSnapshot(forPlanner: true) }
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

    func takePrediction(for final: String) -> Task<Action?, Never>? {
        guard final == phrase else { return nil }
        defer { prediction = nil }
        return prediction
    }

    func clear() {
        interpretation?.cancel()
        discovery?.cancel()
        prediction?.cancel()
        interpretation = nil
        discovery = nil
        prediction = nil
        phrase = ""
        parsed = nil
        snapshot = nil
        planning = nil
        owner = nil
    }
}
