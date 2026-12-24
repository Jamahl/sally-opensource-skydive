import AppKit
import ScreenCaptureKit
import SallyCore

/// One active-window sample, scoped to the current listening session.
/// Sampling never invokes Ollama. Only a visual request can forward an image.
@MainActor final class LiveWindow: ObservableObject {
    private struct Sample {
        let pid: pid_t
        let window: WindowIdentity
        let bounds: CGRect
        let cursor: CGPoint?
        let start: ContinuousClock.Instant
        let image: Data
    }

    private(set) var revision = ScreenRevision()
    private var latest: Sample? {
        didSet {
            if let latest {
                let same = latest.window == oldValue?.window && latest.bounds == oldValue?.bounds &&
                    latest.image == oldValue?.image
                revision.observe(at: latest.start, unchanged: same)
            } else { revision.invalidate() }
            if !revision.stable { captions = nil }
            let active = latest != nil
            if active != isLive { isLive = active }
        }
    }
    @Published private(set) var isLive = false
    private(set) var desktop = [String]()
    private var sampling: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var captions: (generation: UInt64, lines: [(text: String, frame: CGRect)])?

    // Pre-read a stationary window once. Changing video frames never queue background OCR.
    func prepareClick(pid: pid_t) {
        guard reading == nil, let sample = latest, sample.pid == pid,
              captions == nil, revision.accepts(revision.generation) else { return }
        let generation = revision.generation
        reading = Task(priority: .utility) {
            let lines = await Self.readCaptions(sample)
            guard !Task.isCancelled else { return }
            reading = nil
            guard revision.accepts(generation), let lines else { return }
            captions = (generation, lines)
        }
    }

    private nonisolated static func readCaptions(_ sample: Sample) async -> [(text: String, frame: CGRect)]? {
        guard !Task.isCancelled else { return nil }
        return try? ScreenLayout.recognizedLines(image: sample.image, frame: sample.bounds)
    }

    func recentCaptions(for target: Target, frame: CGRect) -> [(text: String, frame: CGRect)]? {
        guard let captions, let latest, latest.window == target.identity, latest.bounds == frame,
              revision.accepts(captions.generation) else { return nil }
        return captions.lines
    }

    func start() {
        stop()
        guard UserDefaults.standard.object(forKey: "liveWindow") as? Bool ?? true,
              CGPreflightScreenCaptureAccess(), AXIsProcessTrusted() else { return }
        sampling = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    guard UserDefaults.standard.object(forKey: "liveWindow") as? Bool ?? true,
                          AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
                        self?.latest = nil
                        self?.desktop = []
                        return
                    }
                    // App names and geometry across displays only. Never retain background titles or pixels.
                    self?.desktop = (try? WindowFocus.inventory()) ?? []
                    if let app = NSWorkspace.shared.frontmostApplication, app != .current {
                        let target = try await Target(app).locked()
                        let frame = try await target.frame()
                        if self?.latest?.window != target.identity { self?.latest = nil }
                        let sample = try await Self.sample(target, frame: frame)
                        try Task.checkCancellation()
                        self?.latest = sample
                        if self?.revision.stable == true { self?.prepareClick(pid: target.pid) }
                    } else {
                        self?.latest = nil
                    }
                } catch {
                    if Task.isCancelled { return }
                    self?.latest = nil
                }
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            }
        }
    }

    func stop() {
        desktop = []
        sampling?.cancel()
        sampling = nil
        reading?.cancel()
        reading = nil
        captions = nil
        latest = nil
    }

    func image(for target: Target, fresh: Bool = false) async throws -> Data {
        let bounds = try await target.frame()
        guard CGPreflightScreenCaptureAccess() else {
            throw SallyError("Enable Screen Recording in Sally Setup for visual commands.")
        }
        if !fresh, let latest, latest.window == target.identity, latest.bounds == bounds,
           ContinuousClock.now - latest.start < .milliseconds(450),
           latest.cursor == CGEvent(source: nil)?.location {
            return latest.image
        }
        return try await Self.sample(target, frame: bounds).image
    }

    private static func sample(_ target: Target, frame: CGRect) async throws -> Sample {
        guard let identity = target.identity else { throw SallyError("Focus a window first.") }
        let start = ContinuousClock.now
        let cursor = CGEvent(source: nil)?.location
        let image = try await capture(target, frame: frame)
        return Sample(pid: target.pid, window: identity, bounds: frame, cursor: cursor, start: start, image: image)
    }

    /// A display question gets one uncached image. Exclude Sally's own HUD
    /// and never reuse this broader view for clicking, typing or planning.
    nonisolated static func displayImage(_ target: Target, displayID: CGDirectDisplayID? = nil) async throws -> Data {
        guard CGPreflightScreenCaptureAccess() else {
            throw SallyError("Enable Screen Recording in Sally Setup for display questions.")
        }
        let controls = MacControls(pid: target.pid)
        try controls.checkScreenAccess()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let point = CGEvent(source: nil)?.location
        guard let display = content.displays.first(where: { screen in
            if let displayID { return screen.displayID == displayID }
            return point.map { screen.frame.contains($0) } ?? false
        }) else {
            if displayID != nil { throw SallyError("The requested display disconnected.") }
            throw SallyError("Move the pointer onto the display you want to inspect.")
        }
        let own = content.windows.filter { $0.owningApplication?.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingWindows: own)
        filter.includeMenuBar = true
        let configuration = SCStreamConfiguration()
        let scale = min(1, 1440 / max(1, display.frame.width, display.frame.height))
        configuration.width = max(1, Int(display.frame.width * scale))
        configuration.height = max(1, Int(display.frame.height * scale))
        configuration.showsCursor = true
        try controls.checkScreenAccess()
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        try controls.checkScreenAccess()
        return try jpeg(image)
    }

    nonisolated static func capture(_ target: Target, frame: CGRect, forCaption: Bool = false) async throws -> Data {
        try jpeg(await pixels(target, frame: frame, limit: forCaption ? 1440 : 1024, cursor: !forCaption))
    }

    nonisolated static func pixels(_ target: Target, frame: CGRect, limit: CGFloat = 3200, cursor: Bool = false) async throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() else {
            throw SallyError("Enable Screen Recording in Sally Setup, then quit and reopen Sally if prompted.")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        let matching = content.windows.filter {
            $0.owningApplication?.processID == target.pid && $0.windowLayer == 0 &&
                abs($0.frame.midX - frame.midX) < 4 && abs($0.frame.midY - frame.midY) < 4 &&
                abs($0.frame.width - frame.width) < 8 && abs($0.frame.height - frame.height) < 8
        }
        // Two maximized windows of one app share a frame. The target is the focused one, which
        // is in front, and its identity is checked again before and after the capture.
        guard let id = WindowFocus.frontmost(of: matching.map(\.windowID)),
              let window = matching.first(where: { $0.windowID == id }) else {
            throw SallyError("I can’t capture this window. Bring it forward and try again.")
        }
        let config = SCStreamConfiguration()
        // Short captions can vanish at preview resolution. Preserve more text
        // detail only for a one-off, local named-control lookup.
        // A larger output can be padded instead of rescaled on a 1x display.
        let scale = min(1, limit / max(1, window.frame.width, window.frame.height))
        config.width = max(1, Int(window.frame.width * scale))
        config.height = max(1, Int(window.frame.height * scale))
        config.showsCursor = cursor
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard try await target.frame() == frame else { throw SallyError("The window changed.") }
        try Task.checkCancellation()
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        guard try await target.frame() == frame else { throw SallyError("The window changed.") }
        return image
    }

    private nonisolated static func jpeg(_ image: CGImage) throws -> Data {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.82])
        else { throw SallyError("Unable to capture this view.") }
        return data
    }
}
