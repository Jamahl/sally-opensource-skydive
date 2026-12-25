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
    private var keeping: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var visionReady = false
    private var visionLoading: Task<Void, Never>?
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
            warmVision()
        }
    }

    /// Ollama drops an idle model after 15 minutes, and reading it back from disk takes several seconds.
    func keepLoaded() {
        warmRouter()
        keeping?.cancel()
        keeping = Task {
            while !Task.isCancelled {
                if ready { try? await client.warm() }
                do { try await Task.sleep(for: .seconds(600)) } catch { return }
            }
        }
    }

    func rest() { keeping?.cancel() }

    private func warmVision() {
        guard visionLoading == nil else { return }
        visionLoading = Task {
            defer { visionLoading = nil }
            visionReady = (try? await client.warmVisionRouter()) != nil
            if !visionReady, !Task.isCancelled { NSLog("Sally optional visual routing unavailable") }
        }
    }

    /// Find what the speaker described: in this window, then in other visible windows on every
    /// display, then by meaning. Nothing off screen can be returned.
    func find(_ reference: ScreenReference, from target: Target, byMeaning: Bool) async throws -> Target.Sighting? {
        var front = try await target.map()
        if let thing = try front.find(reference, app: target.name) { return .init(thing: thing, window: nil) }
        if front.things.count + front.texts.count < 12, CGPreflightScreenCaptureAccess(),
           let bounds = try? await target.frame(), let image = try? await LiveWindow.capture(target, frame: bounds, forCaption: true) {
            front.read(try await Self.lines(image, frame: bounds))
            if let thing = try front.find(reference, app: target.name) { return .init(thing: thing, window: nil) }
        }
        let windows = try WindowFocus.visible()
        for window in windows.dropFirst().prefix(8) {
            guard let map = try? await Self.map(window), let thing = try? map.find(reference, app: window.app, scrolling: false),
                  window.isVisible(at: CGPoint(x: thing.frame.midX, y: thing.frame.midY), among: windows) else { continue }
            return .init(thing: thing, window: window)
        }
        guard byMeaning, ready else { return nil }
        // Titles carry meaning. Short button captions already had their chance to match.
        let shown = front.things.filter { !$0.hidden }
        let items = Array((shown.filter(\.item.titled) + shown.filter { !$0.item.titled } + front.things.filter { $0.hidden && $0.item.titled }).prefix(40))
        guard !items.isEmpty, let index = try await client.selectReference(reference.phrase, items: items.map {
            String($0.item.name.prefix(110)) + ($0.item.nearby.isEmpty ? "" : " (" + $0.item.nearby.prefix(60) + ")")
        }) else { return nil }
        return .init(thing: items[index], window: nil)
    }

    /// A button beside the text that was described, such as an update notice inside a background window.
    func findButton(_ button: String, near description: String) async throws -> Target.Sighting? {
        guard !description.isEmpty else { return nil }
        let windows = try WindowFocus.visible()
        for window in windows.prefix(8) {
            guard let map = try? await Self.map(window) else { continue }
            for thing in map.things where thing.role == "button" && !thing.hidden &&
                ScreenReference.tokens(thing.item.name) == ScreenReference.tokens(button) &&
                window.isVisible(at: CGPoint(x: thing.frame.midX, y: thing.frame.midY), among: windows) {
                let area = thing.frame.insetBy(dx: -420, dy: -140)
                let beside = map.texts.filter { area.contains($0.frame) }.map(\.item.name).joined(separator: " ")
                if VisibleBanner.fit(description, beside) ?? 0 > 0 { return .init(thing: thing, window: window) }
            }
        }
        return nil
    }

    private nonisolated static func map(_ window: WindowFocus) async throws -> ScreenMap { try window.map() }

    private nonisolated static func lines(_ image: Data, frame: CGRect) async throws -> [(text: String, frame: CGRect)] {
        try ScreenLayout.recognizedLines(image: image, frame: frame, accurate: true)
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

    /// Have Muse read the screen before there is a request. Its own errors show up when the request is sent.
    func read(_ conversation: Conversation) {
        guard ready else { return }
        // Only the window in front matters.
        reading?.cancel()
        reading = Task { try? await client.read(conversation) }
    }

    func shutdown() { screen.stop(); keeping?.cancel(); reading?.cancel(); loading?.cancel(); routerLoading?.cancel(); visionLoading?.cancel() }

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

    func decide(_ conversation: Conversation) async throws -> GoalStep {
        try await ask { try await $0.next(conversation) }
    }

    func picture(of target: Target) async throws -> Data { try await screen.image(for: target, fresh: true) }

    func returnSends(_ conversation: inout Conversation) async throws -> Bool {
        var talk = conversation
        defer { conversation = talk }
        return try await ask { try await $0.returnSends(&talk) }
    }

    private func ask<Reply: Sendable>(_ request: (Glimmer) async throws -> Reply) async throws -> Reply {
        guard ready else {
            if problem != nil { start() }
            throw SallyError("Glimmer is loading. Direct commands still work.")
        }
        try Task.checkCancellation()
        do { return try await request(client) }
        catch let error as URLError where error.code != .cancelled {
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
                do { prediction.route = try await client.visionRoute(command) }
                // Ollama unloads an idle model, and a short request can't wait for it to load again.
                catch { if !Task.isCancelled { warmVision() } }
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
