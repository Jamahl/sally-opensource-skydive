import AppKit
import SallyCore

enum Phase: Equatable {
    case hidden, starting, listening, typing
    case dictating(String)
    case busy(String, String)
    case review(String, [Action])
    case message(String, String, Bool)
    /// Sally is waiting for an answer, with any replies she can offer.
    case question(String, [Answer])
}

/// When Sally stops waiting for an answer or an OK.
struct Deadline {
    let end: Date
    let length: Double

    func remaining(at now: Date) -> Double { min(1, max(0, end.timeIntervalSince(now) / length)) }
}

private extension Action {
    var isAppScoped: Bool {
        switch self {
        case .telegramDraft, .folder, .desktop(.spotifyPlaylist), .desktop(.player), .desktop(.browserWindow), .pressPrompt: true
        case .launch: true
        default: false
        }
    }
}

@MainActor final class Session: ObservableObject {
    let model = LocalModel()
    let grid = MouseGrid()
    let meter = Meter()
    @Published private(set) var listening = false
    @Published private(set) var phase = Phase.hidden {
        didSet { if phase != oldValue { onPhase(phase) } }
    }
    @Published private(set) var partial = ""
    @Published private(set) var deadline: Deadline?
    @Published private(set) var quietInput = false
    private var signalCheck: Task<Void, Never>?
    private var lastSignal = ContinuousClock.now
    private var preparedPID: pid_t?
    var onPhase: (Phase) -> Void = { _ in }
    var onHelp: () -> Void = {}
    private let speech = SpeechEngine()
    private let gemma = GemmaSpeech()
    private let second = SecondListener()
    /// Final speech waits here in order while an unclear command is heard again.
    private var finals = [(heard: Heard, confidence: Double, lastVoice: ContinuousClock.Instant?, clip: SecondListener.Clip?)]()
    private var recheck: Task<Void, Never>?
    func waitForSpeechShutdown() async {
        await gemma.waitForShutdown()
        await second.waitForShutdown()
    }
    private var preparingDictation = false
    private var work: Task<Void, Never>?
    // True during inference and observation. Native action sequences stay ordered.
    private var reasoning = false
    private var timeout: Task<Void, Never>?
    private var goalReview: CheckedContinuation<Void, Error>?
    /// Muse asked something and her task is waiting. What the person says next is the answer.
    private var goalAnswer: (question: String, reply: CheckedContinuation<String, Error>)?
    var question: String? { goalAnswer?.question }
    private var goalDeadline: Task<Void, Never>?
    private var pending: (actions: [Action], target: Target)?
    private var dictation: (target: Target, field: InputDestination, format: String?)?
    @Published private(set) var draft = ""
    private var queued = [(text: String, points: [CGPoint])]()
    /// Followed only while listening and never saved.
    private var trail = PointerTrail()
    private var following: Task<Void, Never>?
    private var timing: CommandTimer?
    private let log = CommandLog()
    private var typedTarget: Target?
    private let preview = SpeechPreview()
    private var spokenTarget: Target?
    private var lastBanner: (id: String, pid: pid_t, expires: ContinuousClock.Instant)?
    private var tabChoices: ChromeTabs.Choices?
    private var choices: (items: ClickChoices, pid: pid_t)?
    private var recent = RecentCommands()
    private var expiry: Task<Void, Never>?

    private func scheduleExpiry() {
        expiry?.cancel()
        guard let deadline = recent.nextExpiry else { return }
        expiry = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) }
            catch { return }
            self?.recent.expire()
            self?.scheduleExpiry()
        }
    }
    private var lastClick: ClickAnchor?
    private var forgetClick: Task<Void, Never>?

    private func remember(_ anchor: ClickAnchor?) {
        forgetClick?.cancel()
        lastClick = anchor
        guard let anchor else { return }
        forgetClick = Task { [weak self] in
            do { try await Task.sleep(until: anchor.expires, clock: .continuous) } catch { return }
            self?.lastClick = nil
        }
    }

    // Timing and outcome only. The record has no text, names or targets.
    private func finishTiming(_ outcome: CommandRecord.Outcome) {
        guard let record = timing?.finish(outcome) else { return }
        timing = nil
        guard UserDefaults.standard.object(forKey: CommandLog.preference) as? Bool ?? true else { return }
        Task { [log] in
            do { try await log.append(record) } catch { NSLog("Sally couldn’t save command timing") }
        }
    }

    // Hold the original app for the whole utterance, including corrections.
    private func prepare(_ text: String) {
        guard !text.isEmpty, pending == nil,
              reasoning || (work == nil && phase == .listening) else { return }
        if spokenTarget == nil { spokenTarget = currentTarget() }
        guard let spokenTarget, AXIsProcessTrusted() else { return }
        preview.update(text, target: spokenTarget, model: model)
    }

    init() {
        speech.onLevel = { [weak self] value in
            guard let self else { return }
            self.meter.value = value
            if value > 0.02 {
                self.lastSignal = .now
                if self.quietInput { self.quietInput = false }
            }
        }
        speech.onPartial = { [weak self] text in
            guard let self, self.listening, self.phase != .typing else { return }
            self.handlePartial(text)
        }
        speech.onCommand = { [weak self] text in
            guard let self, self.listening, self.phase != .typing else { return }
            self.finals.append((Heard(text: self.gemma.finish(text), pointed: self.speech.pointed), self.speech.confidence, self.speech.lastVoice, self.second.take()))
            self.handleFinals()
        }
        speech.onError = { [weak self] error in
            self?.stop()
            self?.show("Microphone stopped", error, error: true)
        }
    }

    private func clearSpeech() {
        partial = ""
        preview.clear()
        spokenTarget = nil
    }

    private func handlePartial(_ text: String) {
        if dictation != nil || preparingDictation { partial = text; return }
        let command = Commands.afterWake(text) ?? text
        if goalAnswer != nil {
            // Keep the question on screen, and its time running, while they answer it.
            partial = command
            if !command.isEmpty { dismiss(after: ClickChoices.patience) }
            return
        }
        if case .message = phase, !command.isEmpty { prepareForInput() }
        partial = command
        if case .question = phase { return }
        prepare(command)
    }

    private func handleFinals() {
        while recheck == nil, !finals.isEmpty {
            let final = finals.removeFirst()
            let command = Commands.afterWake(final.heard.text) ?? final.heard.text
            guard let clip = final.clip, needsRecheck(command, confidence: final.confidence) else {
                handleSpeech(final.heard, lastVoice: final.lastVoice)
                continue
            }
            recheck = Task {
                let better = await second.recheck(command, in: clip, apps: Launcher.appNames())
                guard !Task.isCancelled else { return }
                recheck = nil
                handleSpeech(better ?? final.heard, lastVoice: final.lastVoice)
                handleFinals()
            }
        }
    }

    /// Dictation, answers to Sally's questions and the user's own phrases keep Apple's words.
    private func needsRecheck(_ command: String, confidence: Double) -> Bool {
        dictation == nil && !preparingDictation && pending == nil && goalAnswer == nil && choices == nil && tabChoices == nil && !command.isEmpty &&
            VoiceWorkflow.match(command) == nil && RecentCommands.control(command) == nil &&
            SecondOpinion.isNeeded(command, confidence: confidence, apps: Launcher.appNames)
    }

    private func dropFinals() {
        recheck?.cancel()
        recheck = nil
        finals = []
    }

    private func handleSpeech(_ heard: Heard, lastVoice: ContinuousClock.Instant?) {
        let text = heard.text
        // Dictated text never enters the command queue, even during field lookup.
        if dictation != nil || preparingDictation {
            partial = ""
            if dictation != nil { handleDictation(text) }
            else if queued.count < 12 { queued.append((text, [])) }
            else { reset() }
            return
        }
        let command = Commands.afterWake(text) ?? text
        if !command.isEmpty, goalAnswer == nil {
            switch phase {
            case .message, .question: prepareForInput()
            default: break
            }
        }
        if command.isEmpty { clearSpeech(); return }
        let points = heard.pointed.compactMap { trail.point(at: $0) }
        handleCommand(command, heard: lastVoice, points: points.count == heard.pointed.count ? points : [])
    }

    // Chrome prepares character bounds asynchronously. Start that work as
    // the browser becomes active without reading or caching any page text.
    private func preparePage(_ target: Target?) {
        guard let pid = target?.pid, preparedPID != pid, AXIsProcessTrusted() else { return }
        preparedPID = pid
        Task.detached(priority: .userInitiated) {
            try? MacControls(pid: pid).enablePageAccess()
        }
    }

    func toggleVoice() {
        if listening || phase == .starting { stop(); return }
        reset()
        phase = .starting
        preparePage(currentTarget())
        model.keepLoaded()
        work = Task {
            do {
                // Seed recognition once per listening session. Never include
                // workflow steps, page contents, field values or clipboard text.
                let triggers = VoiceWorkflow.load().map(\.phrase)
                _ = await Task.detached(priority: .userInitiated) { SpokenApp.installed }.value
                try Task.checkCancellation()
                let apps = Launcher.appNames()
                try await speech.start(vocabulary: triggers + apps)
                try Task.checkCancellation()
                work = nil
                second.start()
                let checksSearches = GemmaSpeech.enabled
                if checksSearches, let resources = GemmaSpeech.resources { gemma.start(resources: resources) }
                speech.onAudio = { [weak self] audio, level, began in
                    guard let self else { return }
                    guard self.phase != .typing, self.dictation == nil, !self.preparingDictation else {
                        self.gemma.reset()
                        self.second.reset()
                        return
                    }
                    self.second.observe(audio, level: level, at: began)
                    guard checksSearches else { return }
                    if self.phase == .listening { self.gemma.observe(audio, level: level, partial: self.partial) }
                    else { self.gemma.reset() }
                }
                listening = true
                lastSignal = .now
                followPointer()
                // Other visible apps can be named or pointed at too, and some take seconds to describe themselves.
                Task.detached(priority: .utility) {
                    for pid in Set(((try? WindowFocus.visible()) ?? []).map(\.pid)) { try? MacControls(pid: pid).enablePageAccess() }
                }
                signalCheck = Task { [weak self] in
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                        guard let self, self.listening else { return }
                        let active = self.currentTarget()
                        self.preparePage(active)
                        if self.model.screen.isLive, self.work == nil, self.phase == .listening,
                           self.dictation == nil, self.pending == nil, !self.preparingDictation {
                            self.preview.prime(active, revision: self.model.screen.revision, model: self.model)
                        }
                        let quiet = ContinuousClock.now - self.lastSignal > .seconds(6)
                        if self.quietInput != quiet { self.quietInput = quiet }
                    }
                }
                model.screen.start()
                phase = .listening
            } catch {
                if !Task.isCancelled { show("Can’t listen", error.localizedDescription, error: true) }
            }
        }
    }

    private func followPointer() {
        following = Task { [weak self] in
            while !Task.isCancelled {
                if let point = CGEvent(source: nil)?.location { self?.trail.add(point, at: CACurrentMediaTime()) }
                do { try await Task.sleep(for: .seconds(PointerTrail.interval)) } catch { return }
            }
        }
    }

    func stop() {
        following?.cancel()
        following = nil
        trail = PointerTrail()
        expiry?.cancel()
        recent = RecentCommands()
        lastBanner = nil
        model.rest()
        model.screen.stop()
        speech.onAudio = nil
        gemma.stop()
        second.stop()
        speech.stop()
        grid.hide()
        listening = false
        signalCheck?.cancel()
        signalCheck = nil
        preparedPID = nil
        quietInput = false
        reset()
        preview.forget()
    }

    func reset() {
        dropFinals()
        tabChoices = nil
        choices = nil
        remember(nil)
        prepareForInput()
    }

    private func prepareForInput() {
        queued.removeAll()
        clearCurrent()
    }

    private func clearCurrent() {
        finishTiming(.cancelled)
        clearSpeech()
        reasoning = false
        preparingDictation = false
        work?.cancel()
        goalDeadline?.cancel()
        goalDeadline = nil
        goalReview?.resume(throwing: CancellationError())
        goalReview = nil
        goalAnswer?.reply.resume(throwing: CancellationError())
        goalAnswer = nil
        timeout?.cancel()
        work = nil
        pending = nil
        dictation = nil
        draft = ""
        typedTarget = nil
        phase = listening ? .listening : .hidden
    }

    func beginTyping() {
        if phase == .typing { reset(); return }
        dropFinals()
        if goalAnswer == nil { prepareForInput() } else { timeout?.cancel(); deadline = nil }
        typedTarget = currentTarget()
        preparePage(typedTarget)
        phase = .typing
    }

    func handleTyped(_ text: String) {
        let target = typedTarget
        if goalAnswer == nil { prepareForInput() }
        handleCommand(text, target: target, typed: true)
    }

    func handleOverride() {
        // Nothing is running while Muse waits for an answer.
        guard !ReminderStore.asking, goalAnswer == nil else { return }
        if work != nil && phase != .starting { reset() }
        switch phase {
        case .busy, .review, .dictating: reset()
        default: break
        }
    }

    func confirm() {
        guard let pending else { return }
        if let continuation = goalReview {
            goalReview = nil
            self.pending = nil
            timeout?.cancel()
            timing?.resume()
            phase = .busy("Checking target", pending.target.name)
            continuation.resume()
            return
        }
        var approved = timing
        approved?.resume()
        timing = nil
        clearCurrent()
        timing = approved
        phase = .busy("Running", pending.target.name)
        work = Task {
            do {
                try await check(pending.target)
                try await execute(pending.actions, from: pending.target, reviewed: true)
            } catch { handleFailure(error) }
        }
    }

    private func handleCommand(_ text: String, target: Target? = nil, heard: ContinuousClock.Instant? = nil, typed: Bool = false,
                               points: [CGPoint] = []) {
        let received = ContinuousClock.now
        partial = ""
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        // Anyone could be speaking to a locked Mac.
        guard !Target.screenLocked else { return }
        if dictation != nil { handleDictation(raw); return }
        let input = raw
            .replacing(#/(?i)^(?:hey )?sally,? +/#, with: "")
        guard !input.isEmpty else { return }
        if let control = RecentCommands.control(input) {
            switch control {
            case .show:
                prepareForInput()
                let lines = recent.summaries()?.reversed().joined(separator: "\n")
                show("Recent commands · newest first", lines ?? "No recent commands.", duration: 10)
            case .clear:
                reset()
                expiry?.cancel()
                recent = RecentCommands()
                lastBanner = nil
                show("Cleared", "Recent command context cleared.")
            }
            return
        }
        if let waiting = goalAnswer, VoiceWorkflow.match(input) == nil {
            switch Commands.parse(input) {
            case [.stop], [.cancel], [.help]: break
            default:
                // “The first one” only means something next to the question, so Muse reads it, not the quick rules.
                goalAnswer = nil
                timeout?.cancel()
                clearSpeech()
                timing = CommandTimer(heard: heard, start: received)
                timing?.choose(.planner)
                phase = .busy("Interpreting", input)
                waiting.reply.resume(returning: input)
                return
            }
        }
        var contextTarget: Target?
        let previous = lastBanner
        lastBanner = nil
        let tabs = tabChoices
        tabChoices = nil
        var chosenTab: ChromeTabs.Tab?
        let question = choices
        choices = nil
        var reply: ClickChoices.Reply?
        let direct: [Action]?
        var intent: ScreenIntent?
        let workflow = VoiceWorkflow.match(input)
        if let question, workflow == nil {
            do { reply = try question.items.answer(input) }
            catch { handleFailure(error); return }
        }
        if let workflow {
            do { direct = try workflow.actions() }
            catch { show("Check your workflow", error.localizedDescription, error: true); return }
        } else if let tabs, let index = ClickChoices.position(input, count: tabs.tabs.count) {
            guard tabs.expires > .now, tabs.pid == currentTarget()?.pid, tabs.tabs.indices.contains(index) else {
                show("Chrome", "Choose a current tab. Ask me to find it again.", error: true)
                return
            }
            chosenTab = tabs.tabs[index]
            direct = [.chromeTab(tabs.query)]
        } else if let reply {
            guard question?.pid == currentTarget()?.pid else {
                show("App changed", "Name the control again.", error: true)
                return
            }
            direct = [.click(reply.choices.name)]
        } else if let previous, input.wholeMatch(of: #/(?i)(?:please )?(?:close|dismiss|get rid of) (?:it|that|that one|that notification)(?: please)?[.!?]?/#) != nil {
            guard previous.expires > .now, previous.pid == currentTarget()?.pid else {
                show("Notification Center", "Name the notification again.", error: true)
                return
            }
            direct = [.dismissNotification("", id: previous.id)]
        } else {
            do {
                let spoken = listening && !typed
                let base = spoken ? (preview.actions(for: input) ?? Commands.parseSpeech(input)) : Commands.parse(input)
                let current = target ?? spokenTarget ?? currentTarget()
                let owner = current.flatMap { NSRunningApplication(processIdentifier: $0.pid) }
                let contextual = (work == nil || reasoning) && pending == nil &&
                    (target == nil && spokenTarget == nil || current?.pid == currentTarget()?.pid)
                let result = try CommandResolution(input, parsed: base, spoken: spoken, plannerReady: model.ready,
                    recent: recent, pid: contextual ? owner?.processIdentifier : nil, bundleID: owner?.bundleIdentifier,
                    window: {
                        guard let owner, let identity = try? MacControls(pid: owner.processIdentifier).windowIdentity() else { return nil }
                        contextTarget = Target(owner, identity: identity)
                        return identity.contextKey
                    }, visibleApps: { (try? WindowFocus.visible().map(\.app)) ?? [] }, installedApps: Launcher.appNames,
                    supportsSpan: { TextSpan($0) != nil })
                direct = result.actions.map { Pointing.aim($0, at: points) }
                intent = result.screen
            } catch {
                prepareForInput()
                show("Needs input", error.localizedDescription, error: true)
                return
            }
        }
        if workflow == nil, direct?.count == 1, let action = direct?.first,
           PromptPress.handles(action), !ActionPolicy.needsReview([action]) {
            prepareForInput()
            grid.hide()
            phase = .busy("Checking visible alerts", Commands.describe(action))
            work = Task {
                do {
                    let message = try await answerPrompt(action)
                    try Task.checkCancellation()
                    recent.record(action, app: "macOS", pid: 0)
                    scheduleExpiry()
                    show("Done", message, duration: 1.8)
                } catch { handleFailure(error) }
            }
            return
        }
        switch direct {
        case [.stop]: stop(); return
        case [.cancel]: reset(); grid.hide(); return
        case [.help]: stop(); onHelp(); return
        case [.confirm]:
            if pending != nil { confirm() } else if work == nil { show("No pending action", "Give a new command.") }
            return
        default: break
        }
        // Only a finalized, understood replacement can preempt reasoning.
        // clearCurrent below cancels the task and watchdog before dispatch.
        let interrupt = reasoning && direct != nil
        if work != nil && pending == nil && phase != .starting && !interrupt {
            guard queued.count < 12 else {
                reset()
                show("Stopped", "Too many pending commands. Try a shorter sequence.", error: true)
                return
            }
            queued.append((raw, points))
            return
        }
        if interrupt || pending != nil { queued.removeAll() }
        // An explicit new command supersedes an unconfirmed plan.
        if pending != nil && direct == nil { reset(); show("Cancelled", "Give a new command."); return }
        let started = contextTarget ?? target ?? spokenTarget ?? currentTarget()
        var state = interrupt ? nil : preview.snapshot(for: started)
        // Named clicks, fills and focus re-check the chosen control on the live screen and scan
        // again if it moved, changed or is covered. An unrelated change, like a blinking caret,
        // must not discard their list. Other uses have no such check and need a current view.
        let rechecked = switch direct?.first {
        case .click, .fill, .focus: true
        default: false
        }
        if !rechecked, let snapshot = state, model.screen.revision.predatesCurrentView(snapshot.created) { state = nil }
        let prediction = direct == nil ? preview.takePrediction(for: input, target: started) : nil
        let preparation = preview.preparation(for: started)
        clearCurrent()
        timing = CommandTimer(heard: heard, start: received)
        timing?.prepared = state != nil
        if intent == nil, let direct { timing?.decide(workflow == nil ? .direct : .workflow, direct) }
        if direct == nil, input.wholeMatch(of: #/(?i)(?:(?:can|could|would) you )?(?:please )?search(?: the web| online)? for[.!?]?/#) != nil {
            prediction?.cancel()
            show("Search", "Include the search terms, like “search for local AI”.", error: true)
            return
        }
        if direct == nil, Commands.unresolvedNotification(input) {
            prediction?.cancel()
            show("Notifications", "Name one visible Mac notification, like “dismiss the Settings notification”.", error: true)
            return
        }
        // App-scoped commands have no source window, even when Sally itself has focus.
        let current = currentTarget()
        let appScoped = workflow == nil && direct?.allSatisfy(\.isAppScoped) == true
        let noWindow = current == nil && direct == nil && model.ready
        guard var active = appScoped || noWindow ? (current ?? Target(.current)) : started,
              appScoped || noWindow || active.pid == current?.pid else {
            prediction?.cancel()
            show("Select an app first", "Switch to the app you want to control.", error: true)
            return
        }
        active.clickReply = reply
        if workflow == nil, direct != nil, Commands.requiresFillOnly(input), !Commands.isFillOnly(direct) {
            prediction?.cancel()
            show("Stopped", "Name the fields to fill, such as “fill my name and email without submitting”.", error: true)
            return
        }
        if case .input(_, nil) = direct?.first { preparingDictation = true }
        if direct == nil {
            reasoning = true
            phase = .busy("Interpreting", input)
        }
        work = Task {
            defer { prediction?.cancel() }
            do {
                try Task.checkCancellation()
                if let intent, let started, started.pid == active.pid {
                    if let (locked, action) = try await started.resolve(intent, prepared: state) {
                        try await check(locked)
                        prediction?.cancel()
                        timing?.decide(.direct, [action])
                        try await execute([action], from: locked)
                        return
                    }
                    try Task.checkCancellation()
                }
                if intent != nil, let direct { timing?.decide(.direct, direct) }
                switch direct?.first {
                case .fill, .focus, .click, .input, .personal, nil: active.cached = state
                default: break
                }
                if let direct {
                    if workflow == nil, model.ready, Commands.mayMeanThisSite(direct, said: input), await self.hasOwnSearch(direct, in: active, preparation) {
                        reasoning = true
                        phase = .busy("Interpreting", input)
                        try await runGoal(input, in: active, preparation)
                    } else if workflow == nil, direct == [.shortcut("return")],
                       !ActionPolicy.entersTerminal(direct, app: active.policyName), await active.editingField() {
                        try Task.checkCancellation()
                        try await execute([.fieldReturn], from: active)
                    } else if ActionPolicy.needsReview(direct, app: active.policyName) {
                        let locked = try await active.locked()
                        try await review(direct, target: locked)
                    } else {
                        do {
                            try await execute(direct, from: active, chosenTab: chosenTab)
                        } catch let missing as AppNotFound where workflow == nil && direct.count == 1 {
                            // A known application target failing to launch is not an unknown intent.
                            guard case .launch = direct[0] else { throw missing }
                            try await check(active)
                            if !noWindow, try await openReference(input, from: active, byMeaning: true) { return }
                            guard model.ready else { throw missing }
                            reasoning = true
                            phase = .busy("Interpreting", input)
                            try await runGoal(input, in: active, preparation)
                        } catch let missing as ControlNotFound where workflow == nil && direct.count == 1 && model.ready {
                            // The quick reading was wrong, or the field goes by another name. A named click means that exact thing.
                            if case .click = direct[0] { throw missing }
                            try await check(active)
                            reasoning = true
                            phase = .busy("Interpreting", input)
                            try await runGoal(input, in: active, preparation)
                        }
                    }
                    return
                }
                if !noWindow, try await openReference(input, from: active, byMeaning: false) { return }
                let browser = model.routerReady && active.isBrowser ? BrowserRequest(input) : nil
                // Bind app-relative predictions before waiting for inference.
                if !noWindow, browser != nil || prediction != nil, let locked = try? await active.locked() { active = locked }
                let proposed: Action?
                if let prediction {
                    proposed = await withTaskCancellationHandler {
                        await prediction.value
                    } onCancel: { prediction.cancel() }
                } else if let browser {
                    proposed = await model.predict(browser)
                } else { proposed = nil }
                try Task.checkCancellation()
                if let proposed {
                    let reviewNeeded = ActionPolicy.needsReview([proposed], app: active.policyName)
                    timing?.decide(.router, [proposed])
                    if proposed.isAppScoped && !reviewNeeded {
                        try await execute([proposed], from: active)
                        return
                    }
                    guard active.identity != nil else { throw SallyError("Focus a window and try again.") }
                    try await check(active)
                    if reviewNeeded {
                        try await review([proposed], target: active)
                    } else {
                        try await execute([proposed], from: active)
                    }
                    return
                }
                try await runGoal(input, in: active, preparation)
            } catch { handleFailure(error) }
        }
    }

    /// “Search for coffee cups” on a shop's page usually means the shop. Muse decides, but only if the page can search.
    private func hasOwnSearch(_ actions: [Action], in active: Target, _ preparation: Task<PreparedScreen?, Never>?) async -> Bool {
        if actions.count > 1 { return true }
        guard active.isBrowser else { return false }
        if let ready = await preparation?.value { return ready.window.hasPageSearch }
        return (try? await active.locked().observe(ControlNumbers()).hasPageSearch) ?? false
    }

    private func runGoal(_ input: String, in active: Target, _ preparation: Task<PreparedScreen?, Never>?) async throws {
        timing?.choose(.planner)
        var watchdog = startWatchdog()
        defer { watchdog.cancel() }
        // An app can be in front without a window. Muse can still open something.
        let locked: Target
        do { locked = try await active.locked() } catch where AXIsProcessTrusted() { locked = active }
        try Task.checkCancellation()
        let runner = try await MacGoal(input, in: locked, model: model, grid: grid, previous: lastClick, prepared: preparation?.value)
        runner.previousAction = recent.previous(pid: locked.pid)
        runner.recentCommands = recent.summaries()
        let turn = UUID()
        runner.didVerify = { [weak self] action, target in
            self?.record(action, in: target, turn: turn)
        }
        runner.willAct = { [weak self] action in
            guard !Task.isCancelled else { return }
            if self?.timing?.undecided == true { self?.timing?.decide(.planner, [action]) }
        }
        remember(nil)
        try Task.checkCancellation()
        let visual = input.contains(#/(?i)^(?:look |describe |what .*?(?:screen|image|icon|see|cursor|pointer)|where .*?(?:screen|cursor|pointer))/#)
        let result = try await runner.run(visual: visual, progress: { title, detail in
            if !Task.isCancelled { self.phase = .busy(title, detail) }
        }, answer: { question in
            try Task.checkCancellation()
            watchdog.cancel()
            self.finishTiming(.asked)
            self.queued.removeAll()
            let reply = try await withCheckedThrowingContinuation { continuation in
                self.goalAnswer = (question, continuation)
                self.phase = .question(question, [])
                self.dismiss(after: ClickChoices.patience)
            }
            watchdog = self.startWatchdog()
            return reply
        }, review: { action, target in
            try await self.check(target)
            try await withCheckedThrowingContinuation { continuation in
                self.timing?.pause()
                self.goalReview = continuation
                self.pending = ([action], target)
                self.phase = .review(target.name, [action])
                self.dismiss(after: 25)
            }
        })
        try Task.checkCancellation()
        timing?.count(steps: result.actions)
        if !continueQueue(after: runner.target) {
            let title = result.actions == 0 ? "Sally" : "Sally · " + String(result.actions) + (result.actions == 1 ? " step" : " steps")
            show(title, result.message, duration: 12)
        }
    }

    private func startWatchdog() -> Task<Void, Never> {
        let watchdog = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(90)) } catch { return }
            self?.finishTiming(.failed)
            self?.reset()
            self?.show("Stopped", "Task timed out. Check the last change.", error: true)
        }
        goalDeadline = watchdog
        return watchdog
    }

    func finishDictation() { handleDictation("done") }

    // Never send a draft back through the action parser, even across speech endpoints.
    private func handleDictation(_ raw: String) {
        guard let destination = dictation else { return }
        switch raw.lowercased().replacing(#/[.!?]+$/#, with: "") {
        case "stop listening", "hey sally stop listening", "hey sally, stop listening", "stop": stop()
        case "cancel", "cancel dictation": reset()
        case "done", "done dictating", "finish dictation", "stop dictation":
            guard !draft.isEmpty else { reset(); return }
            let text = Commands.formattedInput(draft, field: destination.format ?? destination.field.name)
            clearCurrent()
            phase = .busy("Typing", destination.field.name)
            work = Task {
                do {
                    try await check(destination.target)
                    try await destination.target.insert(text, into: destination.field)
                    try Task.checkCancellation()
                    record(.type(""), in: destination.target, turn: UUID())
                    if !continueQueue(after: destination.target) { show("Text entered", destination.field.name, duration: 1.8) }
                } catch { handleFailure(error) }
            }
        default:
            let next = draft.isEmpty ? raw : draft + " " + raw
            guard next.utf8.count <= 4096 else {
                reset()
                show("Dictation too long", "Nothing entered. Try a shorter passage.", error: true)
                return
            }
            draft = next
        }
    }

    private func continueQueue(after target: Target) -> Bool {
        guard !queued.isEmpty else { return false }
        finishTiming(.done)
        guard let active = currentTarget(), active.pid == target.pid else {
            show("Stopped", "Focus changed before the next command.", error: true)
            return true
        }
        work = nil
        let next = queued.removeFirst()
        handleCommand(next.text, target: active, points: next.points)
        return true
    }

    private func currentTarget() -> Target? {
        guard let app = Target.foreground, app != .current else { return nil }
        return Target(app)
    }

    private func check(_ target: Target) async throws {
        try Task.checkCancellation()
        guard currentTarget()?.pid == target.pid else { throw SallyError("The active app changed. Try again.") }
        if target.identity != nil { _ = try await target.locked() }
        try Task.checkCancellation()
    }

    private func review(_ actions: [Action], target: Target) async throws {
        try await check(target)
        timing?.pause()
        pending = (actions, target)
        phase = .review(target.name, actions)
        dismiss(after: 25)
    }

    private func record(_ action: Action, in target: Target, turn: UUID) {
        guard !Task.isCancelled else { return }
        recent.record(action, app: target.name, pid: target.pid, window: target.identity?.contextKey, turn: turn)
        scheduleExpiry()
    }

    private func execute(_ actions: [Action], from initial: Target, chosenTab: ChromeTabs.Tab? = nil,
                         reviewed: Bool = false) async throws {
        try Task.checkCancellation()
        reasoning = false
        let start = ContinuousClock.now
        let turn = UUID()
        var target = initial
        var verified: Int?
        var dismissed: String?
        // Keep intentional repeated writes in saved sequences ordered.
        let names = actions.compactMap { action -> String? in
            switch action {
            case .fill(let name, _), .setControl(let name, _): name.lowercased()
            default: nil
            }
        }
        let batch = actions.count > 1 && Set(names).count == actions.count
        for (index, requested) in actions.enumerated() {
            try Task.checkCancellation()
            if index > 0 {
                // The launcher already waits for the requested application to take focus.
                switch actions[index - 1] {
                case .launch, .visit, .newTabVisit, .browserVisit: break
                default: try await Task.sleep(for: .milliseconds(60))
                }
            }
            if index > 0 {
                target.cached = nil
                if case .focusWindow = actions[index - 1] { try await check(target) }
            }
            guard (index == 0 && actions.allSatisfy(\.isAppScoped)) || currentTarget()?.pid == target.pid else {
                throw SallyError("Focus changed. Stopped before the next action.")
            }
            // Resolve after any preceding app switch. Native app searches only fill a field.
            let action: Action
            if case .search(let query) = requested, !target.isBrowser {
                action = .fill("Search", query)
            } else { action = requested }
            // A pointer or window switch can land in a terminal after the first check.
            if !reviewed, ActionPolicy.entersTerminal([action], app: target.policyName),
               ActionPolicy.needsReview([action], app: target.policyName) {
                // Earlier steps are done. Ask about the rest instead of starting over.
                try await review(Array(actions[index...]), target: target.locked())
                return
            }
            var context: Target?
            let previous = lastClick
            remember(nil)
            if actions.count > 1 { phase = .busy(target.name, Commands.describe(action)) }
            switch action {
            case .shortcut("command n") where target.isBrowser && NSScreen.screens.count > 1:
                target = try await target.newWindow(in: nil)
            case .telegramDraft(let text):
                target = try await Launcher.open("Telegram")
                try await target.draftTelegram(text)
            case .desktop(let task):
                target = try await target.desktop(task)
            case .dismissNotification, .pressPrompt:
                phase = .busy("Checking visible alerts", Commands.describe(action))
                dismissed = try await answerPrompt(action)
            case .readNotification(let query):
                let banner = try await NotificationControls().read(query)
                try showBanner(banner, target: target)
                return
            case .describeDisplay(let question):
                if let answer = try WindowFocus.answer(question, target: target) {
                    if !continueQueue(after: target) { show("Displays", answer, duration: 10) }
                    return
                }
                reasoning = true
                if DisplayReference(question) == nil, question.contains(#/\b(?:top|upper)[ -]right\b/#),
                   let banner = try? await NotificationControls().upperRightBanner() {
                    try showBanner(banner, target: target)
                    return
                }
                try Task.checkCancellation()
                phase = .busy("Reading the display", question)
                let answer = try await model.describeDisplay(question, target: target)
                try await check(target)
                if !continueQueue(after: target) { show("Display · Muse Glimmer", answer, duration: 12) }
                return
            case .findClick(let name):
                reasoning = true
                let locked = try await target.locked()
                let controls = MacControls(pid: locked.pid, expected: locked.identity)
                try await controls.findClick(name, validate: { try Target.validateClick($0, requested: name) }) { pass in
                    try Task.checkCancellation()
                    guard self.currentTarget()?.pid == locked.pid else { throw SallyError("Focus changed.") }
                    self.phase = .busy("Looking for " + name, "Scroll " + String(pass))
                    try self.grid.scroll("down")
                }
                try Task.checkCancellation()
                reasoning = false
            case .form, .setControl,
                 .fill where batch:
                let locked = try await target.locked()
                let runner = AdaptiveTask(controls: MacControls(pid: locked.pid, expected: locked.identity),
                                          actions: batch ? actions : [action])
                verified = try await runner.run { step, label in
                    if !Task.isCancelled { self.phase = .busy("Step " + String(step), label) }
                }
            case .volume(let change): try await SystemControls.volume(change)
            case .settings(let pane): target = try await Launcher.settings(pane)
            case .bluetooth(let enabled):
                target = try await Launcher.settings(.bluetooth)
                try await SystemControls.bluetooth(enabled, pid: target.pid)
            case .folder(let folder): target = try await Launcher.openFolder(folder)
            case .linkEffect(let effect, let position, let order, let section):
                let locked = try await target.locked()
                let url = try await locked.performLink(effect, position: position, order: order, section: section)
                if effect == .newTab, index + 1 < actions.count || !queued.isEmpty {
                    try await locked.waitForLink(url)
                }
                if effect == .copy {
                    try await check(locked)
                    let clipboard = NSPasteboard.general
                    clipboard.clearContents()
                    guard clipboard.setString(url.absoluteString, forType: .string),
                          clipboard.string(forType: .string) == url.absoluteString else {
                        throw SallyError("Couldn’t verify the copied link.")
                    }
                }
            case .launch(let name): target = try await Launcher.open(name, from: target)
            case .chromeTab(let query, let number):
                phase = .busy("Finding an open Chrome tab", query)
                do {
                    target = try await ChromeTabs.activate(query, number: number, expected: chosenTab, from: target.pid)
                } catch let matches as ChromeTabs.Choices {
                    try Task.checkCancellation()
                    tabChoices = matches
                    ask("Which of \(matches.tabs.count) Chrome tabs?", matches.answers)
                    return
                }
            case .focusWindow(let name): target = try await WindowFocus.activate(name, from: target.pid)
            case .browserVisit(let link, let browser): target = try await Launcher.visit(link, browser: browser)
            case .newTabVisit(let link), .visit(let link):
                let browser = target.name.lowercased()
                if AXIsProcessTrusted(), NSRunningApplication(processIdentifier: target.pid)?.bundleIdentifier == "com.google.Chrome" {
                    target = try await target.openChromeSite(link, additional: action == .newTabVisit(link),
                        tabAlreadyRequested: index > 0 && actions[index - 1] == .shortcut("command t"))
                } else {
                    target = try await Launcher.visit(link, browser: ["google chrome","safari","brave","brave browser","microsoft edge"].contains(browser) ? browser : nil)
                }
            case .grid(let cmd): try await grid.run(cmd, target: target)
            case .selectParagraph:
                let locked = try await target.locked()
                try await locked.execute(action)
                context = locked
            case .copyParagraph(let index):
                let locked = try await target.locked()
                let text = try await locked.copyParagraph(index)
                context = locked
                if actions.count == 1 {
                    record(action, in: locked, turn: turn)
                    if !continueQueue(after: locked) { show("Paragraph copied", String(text.prefix(120)), duration: 3) }
                    return
                }
            case .cursorInfo:
                let detail = try await target.cursorContext() ?? "Move the pointer over a visible control."
                try await check(target)
                if !continueQueue(after: target) { show("Pointer", detail) }
                return
            case .input(let name, let value):
                guard listening || value != nil else { throw SallyError("Include text, like “Enter blue shoes into the input box”.") }
                let locked = try await target.locked()
                let field = try await locked.prepareInput(named: name)
                try await check(locked)
                if let value {
                    try await locked.insert(Commands.formattedInput(value, field: name ?? field.name), into: field)
                } else {
                    work = nil
                    preparingDictation = false
                    dictation = (locked, field, name)
                    finishTiming(.done)
                    phase = .dictating(field.name)
                    while dictation != nil && !queued.isEmpty { handleDictation(queued.removeFirst().text) }
                    return
                }
            case .cursorLink:
                grid.hide()
                try await target.execute(action)
            case .pointer(let cmd): try grid.pointer(cmd)
            case .point(let gesture, let points): target = try await perform(gesture, at: points, from: target)
            case .scroll(let direction): try await grid.scroll(direction, in: target)
            case .type:
                // Bind to the window after any launch or focus change in this sequence.
                try await target.locked().execute(action)
            case .replaceText, .findInPage, .editAddress, .search, .click, .webLink, .sectionLink, .focus, .fill:
                let locked = try await target.locked()
                do {
                    if case .click(let name) = action {
                        let anchor = try await locked.click(name, after: previous)
                        try Task.checkCancellation()
                        remember(anchor)
                    } else {
                        try await locked.execute(action, waitForNavigation: index + 1 < actions.count || !queued.isEmpty)
                    }
                }
                catch let lookup as IconLookup {
                    try Task.checkCancellation()
                    reasoning = true
                    phase = .busy("Checking icon", Commands.describe(action))
                    let anchor = try await locked.pressIcon(lookup)
                    try Task.checkCancellation()
                    reasoning = false
                    remember(anchor)
                }
                catch let matches as ClickChoices where index + 1 == actions.count {
                    try await check(locked)
                    if previous?.window == locked.identity { remember(previous) }
                    choices = (matches, locked.pid)
                    finishTiming(.asked)
                    if !continueQueue(after: locked) { ask("Which “\(matches.name)”?", matches.answers) }
                    return
                }
                catch let miss as VisualLookup {
                    if case .webLink(_, .page) = action { throw miss }
                    if case .webLink = action, index + 1 < actions.count || !queued.isEmpty {
                        throw SallyError("I couldn’t verify this link’s destination for the next step.")
                    }
                    try await check(locked)
                    if case .click(let name) = action, let reference = ScreenReference(phrase: name),
                       let seen = try await model.find(reference, from: locked, byMeaning: false) {
                        target = try await press(seen, asked: name, in: locked)
                        break
                    }
                    guard CGPreflightScreenCaptureAccess() else { throw miss }
                    reasoning = true
                    phase = .busy("Reading the window", Commands.describe(action))
                    try await model.resolve(action, in: locked)
                    try Task.checkCancellation()
                    reasoning = false
                }
            default: try await target.execute(action)
            }
            record(action, in: context ?? target, turn: turn)
            if batch { break }
            if index + 1 < actions.count || !queued.isEmpty {
                switch action {
                case .visit(let url), .newTabVisit(let url), .browserVisit(let url, _):
                    try await target.waitForPage(url)
                case .search(let query):
                    try await target.waitForSearch(query)
                default: break
                }
            }
        }
        try Task.checkCancellation()
        if continueQueue(after: target) { return }
        if let verified, batch || actions.count == 1 {
            show("Verified", String(verified) + (verified == 1 ? " control" : " controls"), duration: 1.8)
            return
        }
        let elapsed = (ContinuousClock.now - start).formatted(.units(allowed: [.milliseconds]))
        if let dismissed, actions.count == 1 {
            show("Dismissed · " + elapsed, dismissed, duration: 1.8)
            return
        }
        if actions.count == 1, case .telegramDraft = actions[0] {
            show("Telegram · " + elapsed, "Draft ready in the open chat. Nothing sent.", duration: 2.5)
            return
        }
        if actions.count == 1, case .desktop(.player(let player, let playing)) = actions[0] {
            show(player.rawValue + " · " + elapsed, playing ? "Playing" : "Playback stopped", duration: 1.8)
            return
        }
        if actions.count == 1, case .editAddress(let edit) = actions[0] {
            let detail = edit.submit ? "Address updated and Enter pressed." : "Address updated. Press Enter to load it."
            show(target.name + " · " + elapsed, detail, duration: 2.5)
            return
        }
        let summary = actions.count == 1 ? Commands.describe(actions[0]) : "Ran \(actions.count) actions"
        show("\(target.name) · \(elapsed) execution", summary, duration: 1.8)
    }

    /// “Open the Alicia Park article” names something on screen rather than an app or a control.
    private func openReference(_ input: String, from target: Target, byMeaning: Bool) async throws -> Bool {
        guard let reference = ScreenReference(input) else { return false }
        let locked = try await target.locked()
        phase = .busy("Looking on screen", reference.phrase)
        let seen: Target.Sighting?
        do { seen = try await model.find(reference, from: locked, byMeaning: byMeaning) }
        catch is SeveralMatches where model.ready { return false }
        guard let seen else { return false }
        try await check(locked)
        let action = Action.click(reference.phrase)
        // Only an explicit “click” reaches the review for sending, buying or deleting.
        guard !ActionPolicy.needsReview([action]) || seen.thing.opensPage else {
            throw SallyError("Say “click \(reference.phrase)” to review this action.")
        }
        timing?.decide(.direct, [action])
        reasoning = false
        let owner = try await press(seen, asked: reference.phrase, in: locked)
        record(action, in: owner, turn: UUID())
        if !continueQueue(after: owner) { show("Opened", String(seen.thing.item.name.prefix(160)), duration: 2.5) }
        return true
    }

    /// Act where the pointer was as “this”, “that” or “here” was spoken, or where it is now for typed commands.
    private func perform(_ gesture: Pointing, at points: [CGPoint], from target: Target) async throws -> Target {
        guard let point = points.first ?? CGEvent(source: nil)?.location else { throw SallyError("Couldn’t locate the pointer.") }
        if gesture == .window { return try await WindowFocus.activate("under the cursor", from: target.pid, at: point) }
        if gesture == .drag {
            guard points.count == 2 else {
                throw SallyError("Point at the item as you say “this”, then at the destination as you say “here”.")
            }
            try await grid.drag(from: points[0], to: points[1])
            return target
        }
        let owner = try await WindowFocus.raise(at: point, from: target)
        if gesture != .rightClick, let control = MacControls(pid: owner.pid).atPoint(point, systemWide: true) {
            try Target.validateClick(control.label, requested: "this")
        }
        try grid.click(gesture == .doubleClick ? "double click" : gesture == .rightClick ? "right click" : "click", at: point)
        return owner
    }

    private func answerPrompt(_ action: Action) async throws -> String {
        do { return try await PromptPress.resolve(action) }
        catch let missing as PromptMissing {
            guard case .pressPrompt(let button, let description) = action,
                  let seen = try await model.findButton(button, near: description), let window = seen.window else { throw missing }
            try await window.raise().press(seen.thing, asked: button, grid: grid)
            return "Pressed \(seen.thing.item.name) in \(window.app)."
        }
    }

    private func press(_ seen: Target.Sighting, asked phrase: String, in target: Target) async throws -> Target {
        let owner = try await seen.window?.raise() ?? target
        try await owner.press(seen.thing, asked: phrase, grid: grid)
        return owner
    }

    private func showBanner(_ banner: VisibleBanner, target: Target) throws {
        try Task.checkCancellation()
        guard currentTarget()?.pid == target.pid else { throw SallyError("The active app changed. Try again.") }
        lastBanner = (banner.id, target.pid, .now + .seconds(12))
        if !continueQueue(after: target) {
            show("Notification Center", String(banner.text.prefix(480)), duration: 12)
        }
    }

    private func handleFailure(_ error: Error) {
        if !Task.isCancelled { show("Stopped", error.localizedDescription, error: true) }
    }

    private func show(_ title: String, _ detail: String, error: Bool = false, duration: Double = 5) {
        finish(error ? .failed : .done, showing: .message(title, detail, error), for: duration)
    }

    private func ask(_ question: String, _ answers: [Answer]) {
        finish(.asked, showing: .question(question, answers), for: ClickChoices.patience)
    }

    private func finish(_ outcome: CommandRecord.Outcome, showing result: Phase, for seconds: Double) {
        finishTiming(outcome)
        reasoning = false
        preparingDictation = false
        work = nil
        pending = nil
        queued.removeAll()
        phase = result
        dismiss(after: seconds)
    }

    private func dismiss(after seconds: Double) {
        deadline = Deadline(end: .now + seconds, length: seconds)
        timeout?.cancel()
        timeout = Task {
            do {
                try await Task.sleep(for: .seconds(seconds))
                lastBanner = nil
                tabChoices = nil
                choices = nil
                // A successful click can still be referenced after its HUD fades.
                prepareForInput()
            }
            catch { return }
        }
    }
}

@MainActor final class Meter: ObservableObject {
    @Published var value: Double = 0
}
