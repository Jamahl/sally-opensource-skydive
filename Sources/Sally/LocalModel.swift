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
    private var visionReady = false
    @Published private(set) var routerReady = false

    func start() {
        guard loading == nil else { return }
        problem = nil
        ready = false
        visionReady = false
        loading = Task {
            defer { loading = nil }
            do {
                try await client.warm()
                try Task.checkCancellation()
                ready = true
            } catch is CancellationError { return }
            catch is URLError { problem = "Check local Ollama on port 11437." }
            catch { problem = error.localizedDescription }
            // Ollama evicts smaller models to fit Glimmer, so load them after it.
            warmRouter()
            guard ready else { return }
            visionReady = (try? await client.warmVisionRouter()) != nil
            if !visionReady { NSLog("Sally optional visual routing unavailable") }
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

    func predict(_ request: GoalRequest) async -> Action? {
        guard ready, !Task.isCancelled, let step = try? await client.next(request), !Task.isCancelled else { return nil }
        return request.quickAction(step)
    }

    func shutdown() { screen.stop(); loading?.cancel(); routerLoading?.cancel() }

    func describeDisplay(_ question: String, target: Target) async throws -> String {
        guard ready else { throw SallyError("Glimmer isn’t ready. Check Sally Setup.") }
        var displayID: CGDirectDisplayID?
        if let scope = DisplayReference(question) {
            guard let origin = target.focusedDisplay, let id = try origin.destination(scope.display).sallyID else {
                throw SallyError("I couldn’t identify that display.")
            }
            displayID = id
        }
        let image = try await LiveWindow.displayImage(target, displayID: displayID)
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
        // One prediction per request. Never await a late route or reuse a previous one.
        let prediction = VisionPrediction()
        let command: String
        if case .click(let name) = action { command = "Click " + name }
        else { command = Commands.describe(action) }
        let routing: Task<Void, Never>?
        switch action {
        case .click, .webLink:
            routing = visionReady ? Task {
                prediction.route = try? await client.visionRoute(command)
            } : nil
        default: routing = nil
        }
        defer { routing?.cancel() }
        let image: Data
        if case .click(let label) = action {
            // A preview is only a hint. Require the current native control to
            // independently agree, otherwise use a fresh high-resolution capture.
            if let lines = screen.recentCaptions(for: target, frame: frame),
               let hit = try await target.previewHit(lines, name: label) {
                try Target.validateClick(hit.label, requested: label)
                return try await target.press(hit)
            }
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
        try Task.checkCancellation()
        guard !candidates.isEmpty else {
            if let name, visionReady,
               let hit = try await visualHit(command, route: prediction.route ?? .reasoning,
                                             image: image, frame: frame, target: target),
               hit.matchesCurrentCaption(ControlLabel.requestedLabel(name)) {
                try Target.validateClick(hit.label, requested: name)
                return try await target.press(hit)
            }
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
        if prediction.route == .fast,
           let hit = try await visualHit(command, route: .fast, image: image, frame: frame, target: target),
           let match = candidates.first(where: { $0.element == hit.element && $0.label == hit.label }) {
            return try await target.press(match)
        }
        guard ready else { throw SallyError("Glimmer is still loading. Try again shortly.") }
        let labels = candidates.map { ScreenLayout.describe($0.label.name, line: $0.line, frame: frame) }
        let index: Int
        do { index = try await client.selectControl(request: Commands.describe(action), labels: labels) }
        catch is URLError { throw SallyError("Glimmer is busy. Try the link’s visible name or say “show grid”.") }
        try Task.checkCancellation()
        try await target.press(candidates[index])
    }

    private final class VisionPrediction { var route: VisionRoute? }

    private func visualHit(_ command: String, route: VisionRoute, image: Data,
                           frame: CGRect, target: Target) async throws -> VisibleControl? {
        let start = ContinuousClock.now
        let point = try? await client.locate(command, image: image, route: route)
        try Task.checkCancellation()
        NSLog("Sally vision %@ in %@", route.rawValue, String(describing: ContinuousClock.now - start))
        guard let point, try await target.frame() == frame else { return nil }
        let location = CGPoint(x: frame.minX + point.x * frame.width, y: frame.minY + point.y * frame.height)
        return try await target.verifiedHit(at: location)
    }
}
