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
    private(set) var snapshot: ControlSnapshot?

    func update(_ text: String, target: Target, model: LocalModel) {
        guard text != phrase else { return }
        interpretation?.cancel()
        prediction?.cancel()
        prediction = nil
        parsed = nil
        phrase = text
        guard text.utf8.count <= 256 else { clear(); return }
        interpretation = Task {
            let actions = await Self.parse(text)
            guard !Task.isCancelled else { return }
            parsed = actions
            switch actions?.first {
            case .fill, .focus, .click, .input, .personal:
                discover(target, forPlanner: false)
            case nil:
                if model.routerReady, let request = BrowserRequest(text), target.isBrowser {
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
    private func discover(_ target: Target, forPlanner next: Bool?) {
        guard next != planning else { return }
        discovery?.cancel()
        discovery = nil
        snapshot = nil
        planning = next
        guard let next else { return }
        discovery = Task {
            let state = try? await Self.read(target, planning: next)
            guard !Task.isCancelled else { return }
            snapshot = state
        }
    }

    private nonisolated static func read(_ target: Target, planning: Bool) async throws -> ControlSnapshot {
        try Task.checkCancellation()
        let controls = MacControls(pid: target.pid)
        return try planning ? controls.taskSnapshot(forPlanner: true) : controls.snapshot()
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
    }
}
