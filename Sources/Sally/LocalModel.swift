import AppKit
import SallyCore

/// Share the existing per-user Ollama model. Never start a second 19 GB runner.
@MainActor final class LocalModel: ObservableObject {
    @Published private(set) var ready = false
    @Published private(set) var problem: String?
    let screen = LiveWindow()
    private let client = Glimmer()
    private var loading: Task<Void, Never>?
    private var routerLoading: Task<Void, Never>?
    @Published private(set) var routerReady = false

    func start() {
        guard loading == nil else { return }
        warmRouter()
        problem = nil
        ready = false
        loading = Task {
            defer { loading = nil }
            do {
                try await client.warm()
                try Task.checkCancellation()
                ready = true
            } catch is CancellationError { return }
            catch is URLError { problem = "Check local Ollama on port 11437." }
            catch { problem = error.localizedDescription }
        }
    }

    func warmRouter() {
        guard !routerReady, routerLoading == nil else { return }
        routerLoading = Task {
            defer { routerLoading = nil }
            do {
                try await client.warmRouter()
                try Task.checkCancellation()
                routerReady = true
            } catch {
                if !Task.isCancelled { NSLog("Sally browser model unavailable. Using standard planning.") }
            }
        }
    }

    func predict(_ request: BrowserRequest) async -> Action? {
        guard routerReady else { return nil }
        do { return try await client.route(request) }
        catch {
            if !Task.isCancelled {
                routerReady = false
                warmRouter()
            }
            return nil
        }
    }

    func shutdown() { screen.stop(); loading?.cancel(); routerLoading?.cancel() }

    func describeDisplay(_ question: String, target: Target) async throws -> String {
        guard ready else { throw SallyError("Glimmer isn’t ready. Check Sally Setup.") }
        let image = try await LiveWindow.displayImage(target)
        let answer = try await client.plan("Describe this Mac display. " + question, app: "Desktop", controls: [], image: image)
        guard answer.actions.isEmpty, !answer.answer.isEmpty else { throw SallyError("No screen description was returned.") }
        return answer.answer
    }

    func decide(_ request: GoalRequest, in target: Target, visual: Bool) async throws -> GoalStep {
        guard ready else {
            if problem != nil { start() }
            throw SallyError("Glimmer is loading. Direct commands still work.")
        }
        let image = visual ? try await screen.image(for: target, fresh: true) : nil
        try Task.checkCancellation()
        do {
            return try await client.next(request, image: image)
        } catch let error as URLError where error.code != .cancelled {
            ready = false
            problem = "Check local Ollama on port 11437."
            throw SallyError("Glimmer is unavailable. Check Ollama and retry in Sally.")
        }
    }

    func resolve(_ action: Action, in target: Target) async throws {
        let frame = try await target.frame()
        let image: Data
        if case .click = action {
            image = try await LiveWindow.capture(target, frame: frame, forCaption: true)
        } else {
            image = try await screen.image(for: target)
        }
        guard try await target.frame() == frame else { throw SallyError("The window moved. Try again.") }
        let name: String?
        switch action {
        case .focus(let field): return try await target.resolveField(field, text: nil, image: image, frame: frame)
        case .fill(let field, let text): return try await target.resolveField(field, text: text, image: image, frame: frame)
        case .click(let label): name = label
        case .webLink(_, .main), .webLink(_, .visible): name = nil
        default: throw SallyError("This command needs an exact control.")
        }
        let candidates = try await target.visualCandidates(image: image, frame: frame, name: name)
        guard !candidates.isEmpty else {
            throw SallyError("No matching control is exposed here. Try scrolling or say “show grid”.")
        }
        if let name {
            guard candidates.count == 1 else { throw SallyError("Several controls match. Add a position, or point and say “click here”.") }
            try Target.validateClick(candidates[0].label, requested: name)
            return try await target.press(candidates[0])
        }
        if case .webLink(let position, _) = action,
           let index = ScreenLayout.headline(position, titles: candidates.map { $0.label.name },
                                            lines: candidates.map(\.line), frame: frame) {
            return try await target.press(candidates[index])
        }
        guard ready else { throw SallyError("Glimmer is still loading. Try again shortly.") }
        let labels = candidates.map { ScreenLayout.describe($0.label.name, line: $0.line, frame: frame) }
        let index: Int
        do { index = try await client.selectControl(request: Commands.describe(action), labels: labels) }
        catch is URLError { throw SallyError("Glimmer is busy. Try the link’s visible name or say “show grid”.") }
        try Task.checkCancellation()
        try await target.press(candidates[index])
    }
}
