import AppKit
import Carbon
import SallyCore

extension Target {
    @MainActor func desktop(_ task: DesktopTask) async throws -> Target {
        try Task.checkCancellation()
        switch task {
        case .spotifyPlaylist(let name):
            let spotify = try await Launcher.open("Spotify")
            let active = try await spotify.locked()
            let row = try await active.spotifyRow { lines, bounds in
                try PlaylistRow.library(name, in: lines, window: bounds)
            }
            try await active.checkSpotifyHit(row.point)
            try MacControls(pid: active.pid).postClick(at: row.point)
            return spotify
        case .track(let rank):
            let active = try await locked()
            try await active.playSpotifyTrack(rank)
            return self
        case .player(let app, let playing):
            try await app.setPlaying(playing)
            return self
        case .browserWindow(let name):
            return try await newWindow(in: name)
        case .gesture: throw SallyError("Pick a visible control before using the mouse.")
        case .arrange(let layout):
            return try await desktop(.place(WindowPlacement(size: .layout(layout))))
        case .fullScreen(let enter, let browser):
            let selected: Target
            if let browser { selected = try await WindowFocus.browser(browser, from: self) }
            else { selected = self }
            try await selected.setFullScreen(enter)
            return selected
        case .place(let placement):
            if let browser = placement.browser {
                let selected = try await WindowFocus.browser(browser, from: self)
                return try await selected.desktop(.place(.init(display: placement.display, size: placement.size)))
            }
            guard let main = NSScreen.screens.first, let current = try await locked().identity,
                  let frame = Node(current.element)?.frame,
                  let origin = NSScreen.screens.max(by: {
                      $0.overlap(frame, top: main.frame.maxY) < $1.overlap(frame, top: main.frame.maxY)
                  }), origin.overlap(frame, top: main.frame.maxY) > 0 else {
                throw SallyError("No visible window to arrange.")
            }
            let screen = try origin.destination(placement.display)
            // Resolve the destination before changing Spaces. Chrome restores its
            // old bounds and macOS restores the menu bar and Dock on exit.
            var restored = frame
            if current.element.read("AXFullScreen") as? Bool == true {
                let bound = try await locked()
                guard bound.identity == current else { throw SallyError("The focused window changed.") }
                try await bound.setFullScreen(false)
                restored = try await bound.restoredFrame(current)
            }
            guard NSScreen.screens.contains(screen), let primary = NSScreen.screens.first else {
                throw SallyError("The display changed before I could resize the window.")
            }
            var area = screen.visibleFrame
            area.origin.y = primary.frame.maxY - area.maxY
            let goal = placement.frame(in: area, current: restored)
            try await arrange(current, frame: goal, resize: goal.size != restored.size)
            return self
        case .file(let task):
            let source = try await performFile(task)
            if task.operation == .open {
                let app = try await NSWorkspace.shared.open(source, configuration: .init())
                return try await Launcher.waitForFocus(app)
            }
            if task.writes { return self }
            NSWorkspace.shared.activateFileViewerSelecting([source])
            for _ in 0..<50 {
                try Task.checkCancellation()
                if let finder = Target.foreground, finder.bundleIdentifier == "com.apple.finder",
                   let window = try? await Target(finder).locked().identity,
                   window.title == FileManager.default.displayName(atPath: source.deletingLastPathComponent().path) {
                    return Target(finder)
                }
                try await Task.sleep(for: .milliseconds(40))
            }
            throw SallyError("Couldn’t verify Finder opened the containing folder.")
        }
    }

    private func performFile(_ task: FileRequest) async throws -> URL {
        let controls = MacControls(pid: pid, expected: identity)
        if task.writes { _ = try controls.windowIdentity() }
        func root(_ folder: UserFolder) throws -> URL {
            guard let url = FileManager.default.urls(for: folder.directory, in: .userDomainMask).first,
                  try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
                throw SallyError("Choose a standard folder that isn’t a symbolic link.")
            }
            return url
        }
        let other = task.destination.flatMap { UserFolder(rawValue: $0.lowercased()) }
        return try task.perform(in: root(task.folder), destinationRoot: try other.map(root))
    }

    private func setFullScreen(_ enter: Bool) async throws {
        let controls = MacControls(pid: pid, expected: identity)
        let window = try controls.windowIdentity().element
        let key = "AXFullScreen"
        guard let current = window.read(key) as? Bool else {
            throw SallyError("This window doesn’t expose full-screen mode.")
        }
        guard current != enter else { return }
        try Task.checkCancellation()
        guard AXUIElementSetAttributeValue(window, key as CFString, enter ? kCFBooleanTrue : kCFBooleanFalse) == .success else {
            throw SallyError("This window couldn’t change full-screen mode.")
        }
        // The original AX window remains readable even while macOS switches Spaces.
        // Observe only that element. Subsequent actions independently recheck focus.
        for poll in 1...60 {
            try await Task.sleep(for: .milliseconds(40))
            let state = window.read(key) as? Bool
            if state == enter { return }
            // Chrome can ignore an exit during the entry animation. Reassert
            // the desired state once, only on the same still-focused window.
            if !enter, poll == 25, state == true,
               (try? controls.windowIdentity().element) == window {
                try Task.checkCancellation()
                AXUIElementSetAttributeValue(window, key as CFString, kCFBooleanFalse)
            }
        }
        throw SallyError("I couldn’t verify the full-screen change.")
    }

    private func restoredFrame(_ original: WindowIdentity) async throws -> CGRect {
        let controls = MacControls(pid: pid)
        var last: CGRect?
        var stable = 0
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(40))
            guard let active = try? controls.windowIdentity() else {
                stable = 0
                continue
            }
            guard active == original else { throw SallyError("Focus changed while leaving full screen.") }
            var writable = DarwinBoolean(false)
            guard active.element.read("AXFullScreen") as? Bool == false,
                  AXUIElementIsAttributeSettable(active.element, "AXSize" as CFString, &writable) == .success,
                  writable.boolValue, let frame = Node(active.element)?.frame, !frame.isEmpty else {
                stable = 0
                continue
            }
            stable = last == frame ? stable + 1 : 1
            if stable >= 3 { return frame }
            last = frame
        }
        throw SallyError("The original window isn’t ready to resize after leaving full screen.")
    }

    private func arrange(_ window: WindowIdentity, frame: CGRect, resize: Bool) async throws {
        let controls = MacControls(pid: pid, expected: window)
        let element = window.element
        let unavailable = SallyError("This window can’t be arranged in that position.")
        var position = frame.origin
        var size = frame.size
        guard try controls.windowIdentity() == window, element.read("AXFullScreen") as? Bool != true,
              let point = AXValueCreate(.cgPoint, &position), let extent = AXValueCreate(.cgSize, &size) else { throw unavailable }
        // Chrome can report a new window origin before the page's controls move.
        let page = controls.browser ? try controls.taskSnapshot(forPlanner: true).page : nil
        try Task.checkCancellation()
        // Enhanced UI can report the requested frame while animating from the
        // previous one. A second write would then restore the old dimensions.
        let root = AXUIElementCreateApplication(pid)
        let enhanced = "AXEnhancedUserInterface" as CFString
        let restore = root.read("AXEnhancedUserInterface") as? Bool == true &&
            AXUIElementSetAttributeValue(root, enhanced, kCFBooleanFalse) == .success
        defer { if restore { AXUIElementSetAttributeValue(root, enhanced, kCFBooleanTrue) } }
        func set(_ attribute: String, _ value: AXValue) throws {
            guard try controls.windowIdentity() == window,
                  AXUIElementSetAttributeValue(element, attribute as CFString, value) == .success else { throw unavailable }
        }
        func matchesSize(_ actual: CGRect) -> Bool {
            abs(actual.width - size.width) < 4 && abs(actual.height - size.height) < 4
        }
        if resize {
            // The source screen can constrain the size until the window crosses over.
            if let old = Node(element)?.frame, !old.intersects(frame) {
                try set("AXPosition", point)
                try await Task.sleep(for: .milliseconds(65))
            }
            try set("AXSize", extent)
            for _ in 0..<5 {
                if let rect = Node(try controls.windowIdentity().element)?.frame, matchesSize(rect) { break }
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        try set("AXPosition", point)
        for attempt in 0..<20 {
            if let actual = Node(try controls.windowIdentity().element)?.frame {
                if matchesSize(actual), abs(actual.minX - frame.minX) < 4, abs(actual.minY - frame.minY) < 4 {
                    if let page, let bounds = Node(page)?.frame, !actual.insetBy(dx: -4, dy: -4).contains(bounds) {
                        try await Task.sleep(for: .milliseconds(35))
                        continue
                    }
                    return
                }
                if resize && attempt == 2 && !matchesSize(actual) {
                    try set("AXSize", extent)
                }
            }
            try await Task.sleep(for: .milliseconds(35))
        }
        throw SallyError("The app constrained the window. I couldn’t verify its requested size or position.")
    }

    // Menu labels are data. Dispatch re-discovers the enabled item by its full path.
    /// Every enabled command in the menu bar. A browser's menus list visited pages, so they are left out.
    func menuItems() async throws -> [String] {
        let controls = MacControls(pid: pid, expected: identity)
        guard !controls.browser, let bar = asElement(controls.app.read("AXMenuBar")),
              let roots = bar.read("AXChildren") as? [AXUIElement] else { return [] }
        var items = [String]()
        let deadline = ContinuousClock.now + .milliseconds(250)
        for root in roots.dropFirst().prefix(14) {
            guard let menu = root.read("AXTitle") as? String,
                  let list = (root.read("AXChildren") as? [AXUIElement])?.first,
                  let children = list.read("AXChildren") as? [AXUIElement] else { continue }
            for item in children.prefix(48) {
                try Task.checkCancellation()
                if ContinuousClock.now > deadline { return items }
                guard let name = item.read("AXTitle") as? String, !name.isEmpty, name.count < 70,
                      item.read("AXEnabled") as? Bool == true else { continue }
                items.append(menu + " > " + name)
            }
        }
        return items
    }

    /// The ones that share a word with the request, best first.
    static func menus(_ items: [String], for goal: String) -> [String] {
        let words = { (text: String) in Set(text.lowercased().split { !$0.isLetter }.filter { $0.count > 2 }) }
        let wanted = words(goal)
        return items.map { ($0, wanted.intersection(words($0)).count) }.filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }.prefix(16).map(\.0)
    }
}

extension NSScreen {
    @MainActor func destination(_ display: WindowPlacement.Display) throws -> NSScreen {
        if display == .current { return self }
        let candidates = NSScreen.screens.filter { screen in
            switch display {
            case .current: return false
            case .other: return screen != self
            case .left: return screen.frame.midX < frame.midX
            case .right: return screen.frame.midX > frame.midX
            case .laptop, .external:
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
                return (CGDisplayIsBuiltin(id.uint32Value) != 0) == (display == .laptop)
            }
        }
        guard !candidates.isEmpty else { throw SallyError("No matching display. Check your display arrangement.") }
        guard candidates.count == 1 else { throw SallyError("Several displays match. Try the left, right or built-in screen.") }
        return candidates[0]
    }

    func overlap(_ rect: CGRect, top: CGFloat) -> CGFloat {
        var screen = frame
        screen.origin.y = top - screen.maxY
        let part = screen.intersection(rect)
        return part.isNull ? 0 : part.width * part.height
    }
}

extension MusicPlayer {
    // Spotify exposes a state-specific menu even while another app has focus.
    // A generic Play/Pause toggle cannot establish the current state.
    @MainActor func playbackMenu() -> (item: AXUIElement, playing: Bool)? {
        guard self == .spotify, AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first,
              let bar = asElement(AXUIElementCreateApplication(app.processIdentifier).read("AXMenuBar")),
              let roots = bar.read("AXChildren") as? [AXUIElement],
              let root = roots.first(where: { $0.read("AXTitle") as? String == "Playback" }),
              let menu = (root.read("AXChildren") as? [AXUIElement])?.first,
              let items = menu.read("AXChildren") as? [AXUIElement] else { return nil }
        let commands = items.filter {
            ["Play", "Pause"].contains($0.read("AXTitle") as? String ?? "") && $0.read("AXEnabled") as? Bool == true
        }
        guard commands.count == 1, let item = commands.first,
              let title = item.read("AXTitle") as? String, ["Play", "Pause"].contains(title) else { return nil }
        return (item, title == "Pause")
    }

    @MainActor func setPlaying(_ playing: Bool) async throws {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).contains { !$0.isTerminated }
        var useMenu: Bool?
        var menuDeadline = ContinuousClock.now
        try await control(playing: playing, running: running, launch: {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
                throw SallyError(rawValue + " isn’t installed.")
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
            menuDeadline = .now + .seconds(1)
            guard app.bundleIdentifier == bundle else { throw SallyError("Couldn’t verify " + rawValue + ".") }
        }, state: {
            if useMenu != false {
                if let menu = playbackMenu() {
                    useMenu = true
                    return menu.playing
                }
                if useMenu == true || (self == .spotify && .now < menuDeadline) { return nil }
                useMenu = false
            }
            return try script("return player state is playing")
        }, send: {
            if useMenu == true {
                guard let menu = playbackMenu() else { throw SallyError("The playback menu changed.") }
                guard menu.playing != playing else { return }
                try Task.checkCancellation()
                guard AXUIElementPerformAction(menu.item, "AXPress" as CFString) == .success else {
                    throw SallyError("Spotify didn’t accept the playback command.")
                }
            } else if try script((playing ? "play" : "pause") + "\nreturn true") != true {
                throw SallyError(rawValue + " didn’t accept the playback command.")
            }
        })
    }

    // The only inputs are fixed player bundle IDs and commands above.
    @MainActor private func script(_ command: String) throws -> Bool? {
        let source = """
        tell application id "\(bundle)"
            if not running then return missing value
            \(command)
        end tell
        """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if error?[NSAppleScript.errorNumber] as? Int == -1743 {
            throw SallyError("Allow Sally to control " + rawValue + " in Privacy & Security → Automation.")
        }
        guard error == nil, let result, result.descriptorType == typeBoolean ||
              result.descriptorType == typeTrue || result.descriptorType == typeFalse else { return nil }
        return result.booleanValue
    }
}

extension Target {
    @MainActor var focusedDisplay: NSScreen? {
        // Capture the source before activation changes NSScreen.main.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let origin = try? MacControls(pid: pid, expected: identity).windowIdentity()
        let frame = origin.flatMap { Node($0.element)?.frame }
        return frame.flatMap { rect in
            NSScreen.screens.filter { $0.overlap(rect, top: top) > 0 }.max {
                $0.overlap(rect, top: top) < $1.overlap(rect, top: top)
            }
        } ?? NSScreen.main
    }

    @MainActor func newWindow(in browser: String?) async throws -> Target {
        let display = focusedDisplay
        let target: Target
        let launching: Bool
        if let browser {
            let name = browser.lowercased()
            let aliases = ["chrome": "Google Chrome", "edge": "Microsoft Edge"]
            let wanted = aliases[name] ?? browser
            let running = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
            target = try await Launcher.open(wanted)
            launching = !running.contains(target.pid)
        } else {
            target = self
            launching = false
        }
        return try await target.openWindow(on: display, launching: launching)
    }

    @MainActor func openWindow(on display: NSScreen?, launching: Bool, optional: Bool = false) async throws -> Target {
        let target = self
        let root = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(root, 0.3)
        var existing = [AXUIElement]()
        if !launching {
            guard let windows = root.read("AXWindows") as? [AXUIElement],
                  root.read("AXFrontmost") as? Bool == true else { throw SallyError("I couldn’t check the browser windows.") }
            existing = windows
            try Task.checkCancellation()
            try await target.execute(.shortcut("command n"))
        }
        let controls = MacControls(pid: target.pid)
        for _ in 0..<(optional ? 10 : 75) {
            try Task.checkCancellation()
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid else {
                throw SallyError("Focus changed while opening the window.")
            }
            if let window = try? controls.windowIdentity(),
               !existing.contains(window.element), window.element.read("AXSubrole") as? String == "AXStandardWindow",
               let rect = Node(window.element)?.frame, rect.width > 0, rect.height > 0 {
                guard let top = NSScreen.screens.first?.frame.maxY, let display, NSScreen.screens.contains(display) else { throw SallyError("The focused display changed.") }
                if optional {
                    // Avoid rearranging restored workspaces, dialogs and full-screen apps.
                    guard let windows = root.read("AXWindows") as? [AXUIElement], windows.count == 1,
                          window.element.read("AXFullScreen") as? Bool != true else { return target }
                }
                if display.overlap(rect, top: top) < rect.width * rect.height / 2 {
                    var area = display.visibleFrame
                    area.origin.y = top - area.maxY
                    let fit = CGRect(x: 0, y: 0, width: min(rect.width, area.width), height: min(rect.height, area.height))
                    try await target.arrange(window, frame: Layout.center.frame(in: area, current: fit), resize: fit.size != rect.size)
                }
                return target
            }
            try await Task.sleep(for: .milliseconds(40))
        }
        if optional { return target }
        throw SallyError("I couldn’t verify a new browser window. I left existing windows in place.")
    }
}


private extension Target {
    func spotifyRow(_ locate: ([PlaylistRow.Line], CGRect) throws -> PlaylistRow) async throws -> PlaylistRow {
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == MusicPlayer.spotify.bundle else {
            throw SallyError("Bring the Spotify playlist forward first.")
        }
        let bounds = try await frame()
        let image = try await LiveWindow.pixels(self, frame: bounds)
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw SallyError("Couldn’t read Spotify’s playlist.")
        }
        let lines = try ScreenLayout.recognizedLines(image: data, frame: bounds, accurate: true)
        let row = try locate(lines, bounds)
        // Recheck the row pixels after OCR. Scrolling or changing playlists must cancel the click.
        let current = try await LiveWindow.pixels(self, frame: bounds)
        let scale = CGFloat(image.width) / bounds.width
        let region = CGRect(x: (row.point.x - bounds.minX) * scale - 260 * scale,
                            y: (row.point.y - bounds.minY - 20) * scale, width: 280 * scale, height: 40 * scale).integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        func patch(_ image: CGImage) -> Data? {
            guard let crop = image.cropping(to: region) else { return nil }
            return NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:])
        }
        guard let stamp = patch(image), stamp == patch(current) else {
            throw SallyError("The playlist changed. Try again when the song is visible.")
        }
        return row
    }

    @MainActor func checkSpotifyHit(_ point: CGPoint) async throws {
        var hit: AXUIElement?
        var owner: pid_t = 0
        guard let window = identity, try await locked().identity == window,
              AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
              let hit, AXUIElementGetPid(hit, &owner) == .success, owner == pid,
              hit == window.element || asElement(hit.read("AXWindow")) == window.element else {
            throw SallyError("The Spotify row is covered or the window changed.")
        }
        try Task.checkCancellation()
    }

    @MainActor func playSpotifyTrack(_ rank: Int) async throws {
        let row = try await spotifyRow { lines, bounds in
            guard let row = PlaylistRow.locate(rank, in: lines, window: bounds) else {
                throw SallyError("Show track \(rank) with the Title and Album columns visible in Spotify.")
            }
            return row
        }
        try await checkSpotifyHit(row.point)
        try await MouseGrid().perform(.doubleClick, from: row.point, to: nil, pid: pid)
        // Read the actual playing track. Never retry a click when verification fails.
        let script = NSAppleScript(source: """
        tell application id "com.spotify.client"
            if running and player state is playing then return name of current track
        end tell
        """)
        func normalize(_ name: String) -> String {
            name.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(120))
            var error: NSDictionary?
            let current = script?.executeAndReturnError(&error).stringValue
            if error?[NSAppleScript.errorNumber] as? Int == -1743 {
                throw SallyError("Track selected. Allow Spotify in Sally’s Automation settings to verify playback.")
            }
            if let current, !normalize(current).isEmpty, normalize(current) == normalize(row.title) { return }
        }
        throw SallyError("I selected \(row.title) but couldn’t verify playback. I won’t click again.")
    }
}
