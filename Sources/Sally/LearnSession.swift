import AppKit
import AVFoundation
import Carbon
import SallyCore

@MainActor final class LearnSession: ObservableObject {
    enum State { case setup, starting, recording, paused, review }
    @Published private(set) var state = State.setup
    @Published var narrate = false
    @Published var draft = VoiceWorkflow()
    @Published var snapshots = false
    @Published var audio = false
    @Published var rows = [Lesson]()
    @Published var message = ""
    @Published var preview = ""
    @Published var elapsed = 0
    @Published var count = 0
    var changed: () -> Void = {}
    var active: Bool { state == .starting || state == .recording || state == .paused }
    private let speech = SpeechEngine()
    private var clips = LessonAudio()
    private var events = [Lesson.Step]()
    private var narration = [Lesson]()
    private var assets = [String: Data]()
    private var frame: (at: Double, pid: pid_t, data: Data)?
    private var firstWord: (time: Double, app: String, pid: pid_t)?
    private var monitor: Any?
    private var clock: Task<Void, Never>?
    private var sampling: Task<Void, Never>?
    private var startTask: Task<Void, Never>?
    private var token = UUID()
    private var start = ContinuousClock.now
    private var lastScroll = -1.0
    private var offset = 0.0
    private var lastPID: pid_t?
    private var seconds: Double { offset + (ContinuousClock.now - start) / .seconds(1) }
    private var assetBytes = 0
    private var screens = [Double: String]()
    private var failedImages = 0

    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "Sally/Lessons", directoryHint: .isDirectory)
    }

    func begin() {
        guard state == .setup || state == .paused else { return }
        guard AXIsProcessTrusted() else { message = "Enable Accessibility in Sally Setup first."; return }
        guard !snapshots || CGPreflightScreenCaptureAccess() else {
            message = "Enable Screen Recording in Setup or turn off snapshots."
            return
        }
        let resuming = state == .paused
        state = .starting
        message = ""
        changed()
        token = UUID()
        let id = token
        speech.onPartial = { [weak self] words in
            guard let self, state == .recording, !words.isEmpty else { return }
            if firstWord == nil, let app = Target.foreground {
                firstWord = (seconds, app.localizedName ?? "Mac", app.processIdentifier)
            }
            preview = words
        }
        speech.onCommand = { [weak self] in self?.record($0) }
        speech.onError = { [weak self] text in self?.pause(reason: text) }
        startTask = Task {
            do {
                if narrate {
                    try await speech.start(vocabulary: VoiceWorkflow.load().map(\.phrase), observeAudio: audio ? clips.tap() : nil)
                }
                guard token == id else { return }
                monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) {
                    [weak self] in self?.handleEvent($0)
                }
                guard monitor != nil else { throw SallyError("Couldn’t observe actions. Check Accessibility.") }
                start = .now
                state = .recording
                changed()
                watch(id)
            } catch {
                guard token == id else { return }
                endCapture()
                state = resuming ? .paused : .setup
                message = error.localizedDescription
                changed()
            }
        }
    }

    private func watch(_ id: UUID) {
        clock = Task {
            while token == id {
                elapsed = Int(seconds)
                if IsSecureEventInputEnabled() || !AXIsProcessTrusted() {
                    pause(reason: "Secure input or permission change. Resume when ready.", dropSpeech: true)
                    return
                }
                if assetBytes >= 180_000_000 || events.count + narration.count >= 2500 {
                    stop()
                    message = "Recording limit reached. Save these examples before continuing."
                    return
                }
                if let app = Target.foreground, app != .current {
                    if let field = asElement(AXUIElementCreateApplication(app.processIdentifier).read("AXFocusedUIElement")),
                       field.read("AXSubrole") as? String == "AXSecureTextField" || field.read("AXProtectedContent") as? Bool == true {
                        pause(reason: "Paused for a protected field.", dropSpeech: true)
                        return
                    }
                    if lastPID != app.processIdentifier {
                        lastPID = app.processIdentifier
                        add("App switch", app: app)
                    }
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        if snapshots {
            sampling = Task {
                while token == id {
                    if let app = Target.foreground, app != .current {
                        let at = seconds
                        let jpeg = try? await LiveWindow.displayImage(Target(app))
                        guard token == id else { return }
                        if let jpeg { frame = (at, app.processIdentifier, jpeg) }
                        else { failedImages += 1 }
                    }
                    try? await Task.sleep(for: .milliseconds(850))
                }
            }
        }
    }

    private func handleEvent(_ event: NSEvent) {
        guard state == .recording, !IsSecureEventInputEnabled(), let app = Target.foreground,
              app != .current else { return }
        switch event.type {
        case .keyDown:
            guard !event.isARepeat else { return }
            guard let command = LearnCapture.shortcut(event) else {
                // Mark gaps without collecting characters. App switches are
                // captured by the foreground observer instead of replaying Tab.
                if event.keyCode == kVK_Tab && event.modifierFlags.contains(.command) { return }
                let kind = event.modifierFlags.intersection([.command, .control]).isEmpty ? "Typing omitted" : "Unsupported shortcut"
                if events.last?.kind != kind || lastPID != app.processIdentifier { add(kind, app: app) }
                return
            }
            add("Shortcut", app: app, label: command, command: command)
        case .scrollWheel:
            guard seconds - lastScroll > 0.55, abs(event.scrollingDeltaY) > 0 else { return }
            lastScroll = seconds
            let command = event.scrollingDeltaY < 0 ? "Scroll down" : "Scroll up"
            add("Scroll", app: app, label: command, command: command)
        default:
            guard let point = event.cgEvent?.location, let target = LearnCapture.target(at: point, appPID: app.processIdentifier) else { return }
            let kind = event.type == .rightMouseDown ? "Right click" : event.clickCount > 1 ? "Double click" : "Click"
            if kind == "Double click", events.last?.kind == "Click", events.last?.point == point {
                events.removeLast()
                count -= 1
            }
            add(kind, app: app, label: target.label, point: point, command: kind == "Click" ? target.command : nil)
        }
    }

    private func add(_ kind: String, app: NSRunningApplication, label: String? = nil, point: CGPoint? = nil, command: String? = nil) {
        let time = seconds
        events.append(.init(seconds: time, app: app.localizedName ?? "Mac", kind: kind, label: label, point: point, command: command))
        if kind != "App switch" { keepFrame(at: time, pid: app.processIdentifier) }
        count += 1
    }

    private func keepFrame(at time: Double, pid: pid_t) {
        guard let frame, frame.pid == pid, abs(time - frame.at) < 2 else { return }
        let key = UUID().uuidString + ".jpg"
        assets[key] = frame.data
        screens[time] = key
        assetBytes += frame.data.count
    }

    private func record(_ words: String) {
        guard state == .recording, !IsSecureEventInputEnabled() else { return }
        let app = Target.foreground
        let time = firstWord?.time ?? seconds
        var item = Lesson(seconds: time, app: firstWord?.app ?? app?.localizedName ?? "Mac", preview: preview, heard: words)
        if audio, let data = clips.take(duration: seconds - time + (firstWord == nil ? 4 : 1.5)) {
            let key = item.id.uuidString + ".wav"
            item.microphone = key
            assets[key] = data
            assetBytes += data.count
        }
        keepFrame(at: time, pid: firstWord?.pid ?? app?.processIdentifier ?? 0)
        narration.append(item)
        firstWord = nil
        preview = ""
        count += 1
    }

    private func endCapture() {
        token = UUID()
        clock?.cancel()
        sampling?.cancel()
        startTask?.cancel()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        speech.stop()
        clips = LessonAudio()
        frame = nil
        firstWord = nil
        preview = ""
        lastPID = nil
    }

    func pause(reason: String = "Paused. No capture.", dropSpeech: Bool = false) {
        guard state == .recording || state == .starting else { return }
        if state == .recording {
            if !dropSpeech, !preview.isEmpty { record(preview) }
            offset = seconds
        }
        endCapture()
        var batch = Lesson.assemble(narration, events: events)
        for i in batch.indices {
            let key = batch[i].steps.compactMap { screens[$0.seconds] }.first
            batch[i].screenshot = key ?? screens[batch[i].seconds]
        }
        rows += batch
        screens.removeAll()
        narration.removeAll()
        events.removeAll()
        let kept = Set(rows.flatMap { [$0.screenshot, $0.microphone].compactMap { $0 } })
        assets = assets.filter { kept.contains($0.key) }
        assetBytes = assets.values.reduce(0) { $0 + $1.count }
        state = .paused
        message = reason
        changed()
    }

    func stop() {
        guard active else { return }
        pause()
        draft = VoiceWorkflow.recording(rows)
        state = .review
        message = failedImages > 0 ? "Some snapshots were unavailable." : ""
        changed()
    }

    func asset(_ key: String?) -> Data? { key.flatMap { assets[$0] } }

    func discard() {
        endCapture()
        draft = VoiceWorkflow()
        rows.removeAll()
        assets.removeAll()
        screens.removeAll()
        narration.removeAll()
        events.removeAll()
        count = 0
        offset = 0
        elapsed = 0
        lastScroll = -1
        failedImages = 0
        assetBytes = 0
        state = .setup
        message = ""
        changed()
    }

    func saveWorkflow() {
        do {
            let phrase = draft.phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.phrase = phrase
            try VoiceWorkflow.save(VoiceWorkflow.load() + [draft])
            discard()
            message = "Saved “" + phrase + "”. Say it while listening or type it in Sally."
        } catch { message = error.localizedDescription }
    }

    func saveExamples() {
        do {
            let folder = try Lesson.save(rows, assets: assets, in: Self.directory)
            ToolMemory.learn(rows)
            let total = rows.count
            message = "Saved \(total) examples. Your workflow is still available for review."
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } catch { message = error.localizedDescription }
    }
}
