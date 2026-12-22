// Compiled with Session.swift instead of linking the production model client.
// Simulate inference which returns late even after its caller cancels it.
@MainActor final class LocalModel {
    let routerReady = false
    let ready = false
    func predict(_ request: GoalRequest) async -> Action? { nil }
    let screen = LiveWindow()
    var waiting: CheckedContinuation<GoalStep, Never>?
    func decide(_ request: GoalRequest, in target: Target, visual: Bool) async throws -> GoalStep {
        await withCheckedContinuation { waiting = $0 }
    }
    func warmRouter() { preconditionFailure("Unexpected router warmup") }
    func predict(_ request: BrowserRequest) async -> Action? { preconditionFailure("Unexpected router call") }
    func describeDisplay(_ question: String, target: Target) async throws -> String { throw SallyError("Unexpected display call") }
    func resolve(_ action: Action, in target: Target) async throws { throw SallyError("Unexpected visual fallback") }
}

@main struct SectionCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do { try await Session.runCheck() }
        catch { print("Check stopped", error.localizedDescription); exit(1) }
    }

}

extension Session {
    static func runCheck() async throws {
        let pid = Int32(CommandLine.arguments[1])!
        let url = CommandLine.arguments[2]
        guard let chrome = NSRunningApplication(processIdentifier: pid), chrome.bundleIdentifier == "com.google.Chrome",
              url.hasSuffix("/Sally-Section-Practice.html") else { exit(2) }
        let controls = MacControls(pid: pid)
        try await Task.sleep(for: .seconds(1))
        if !chrome.isActive { _ = chrome.activate() }
        for _ in 0..<50 {
            if (try? controls.windowIdentity().document) == url { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let window = try controls.windowIdentity()
        guard window.document == url else { throw SallyError("Missing isolated fixture.") }
        try controls.enablePageAccess()
        let session = Session()
        defer { session.stop() }
        session.listening = true
        session.reset()
        let first = "click on the first article in the newest section"
        let second = "open the second story under Newest"
        let goal = "summarize this article in three bullet points"
        guard Commands.parseSpeech(goal) == nil, [goal, first, second].allSatisfy({ VoiceWorkflow.match($0) == nil }) else { exit(2) }
        func waitFor(_ predicate: () -> Bool) async throws {
            for _ in 0..<200 {
                if case .message(_, let detail, true) = session.phase { throw SallyError(detail) }
                if predicate() { return }
                try await Task.sleep(for: .milliseconds(15))
            }
            throw SallyError("Timeout during \(session.phase)")
        }
        func verify(_ expected: String) async throws {
            try await waitFor { session.work == nil }
            for _ in 0..<12 {
                let state = try controls.scan(in: window, planning: true, useCache: false)
                if state.excerpts.contains(expected) { return }
                try await Task.sleep(for: .milliseconds(40))
            }
            throw SallyError("The fixture did not report \(expected)")
        }
        session.handleSpeech(goal, final: true)
        try await waitFor { session.model.waiting != nil }
        guard let old = session.work, let reply = session.model.waiting, try controls.windowIdentity() == window else { exit(2) }
        session.handleSpeech(first, final: false)
        guard !old.isCancelled else { throw SallyError("Partial interrupted reasoning.") }
        let start = ContinuousClock.now
        session.handleSpeech(first, final: true)
        guard old.isCancelled else { throw SallyError("New command waited behind reasoning.") }
        try await verify("Newest 1")
        print("First story confirmed while model still suspended", ContinuousClock.now - start)
        let phase = session.phase
        reply.resume(returning: GoalStep(.done, value: "Stale answer"))
        await old.value
        guard phase == session.phase else { throw SallyError("Old answer replaced the result.") }
        session.handleSpeech(second, final: true)
        session.handleSpeech(first, final: true)
        try await verify("Newest 1 → Newest 2 → Newest 1")
        print("Verified late answer suppression and ordered direct commands.")
    }
}
