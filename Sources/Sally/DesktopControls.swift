import AppKit
import Carbon
import SallyCore

extension Target {
    @MainActor func desktop(_ task: DesktopTask) async throws -> Target {
        try Task.checkCancellation()
        switch task {
        case .gesture: throw SallyError("Pick a visible control before using the mouse.")
        case .arrange(let layout):
            guard let main = NSScreen.screens.first, let current = try await locked().identity,
                  let frame = Node(current.element)?.frame,
                  let screen = NSScreen.screens.max(by: {
                      $0.overlap(frame, top: main.frame.maxY) < $1.overlap(frame, top: main.frame.maxY)
                  }), screen.overlap(frame, top: main.frame.maxY) > 0 else {
                throw SallyError("No visible window to arrange.")
            }
            var area = screen.visibleFrame
            area.origin.y = main.frame.maxY - area.maxY
            try await arrange(current, frame: layout.frame(in: area, current: frame), resize: layout != .center)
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
        if resize, AXUIElementSetAttributeValue(element, "AXSize" as CFString, extent) != .success { throw unavailable }
        guard AXUIElementSetAttributeValue(element, "AXPosition" as CFString, point) == .success else { throw unavailable }
        for _ in 0..<20 {
            if let actual = Node(try controls.windowIdentity().element)?.frame,
               abs(actual.minX - frame.minX) < 4, abs(actual.minY - frame.minY) < 4,
               abs(actual.width - frame.width) < 4, abs(actual.height - frame.height) < 4 {
                if let page, let bounds = Node(page)?.frame, !actual.insetBy(dx: -4, dy: -4).contains(bounds) {
                    try await Task.sleep(for: .milliseconds(35))
                    continue
                }
                return
            }
            try await Task.sleep(for: .milliseconds(35))
        }
        throw SallyError("The app constrained the window. I couldn’t verify its requested size or position.")
    }

    // Menu labels are data. Dispatch re-discovers the enabled item by its full path.
    func menuChoices(for goal: String) throws -> [String] {
        let controls = MacControls(pid: pid, expected: identity)
        guard let bar = asElement(controls.app.read("AXMenuBar")),
              let roots = bar.read("AXChildren") as? [AXUIElement] else { return [] }
        let tokens = Set(goal.lowercased().split { !$0.isLetter }.filter { $0.count > 2 })
        var candidates = [(String, Int)]()
        let deadline = ContinuousClock.now + .milliseconds(160)
        for root in roots.dropFirst().prefix(14) {
            guard let menu = root.read("AXTitle") as? String,
                  let list = (root.read("AXChildren") as? [AXUIElement])?.first,
                  let items = list.read("AXChildren") as? [AXUIElement] else { continue }
            for item in items.prefix(48) {
                try Task.checkCancellation()
                if ContinuousClock.now > deadline { break }
                guard let name = item.read("AXTitle") as? String, !name.isEmpty, name.count < 70,
                      item.read("AXEnabled") as? Bool == true else { continue }
                let path = menu + " > " + name
                let score = tokens.intersection(path.lowercased().split { !$0.isLetter }).count
                if score > 0 { candidates.append((path, score)) }
            }
            if ContinuousClock.now > deadline { break }
        }
        return candidates.sorted { $0.1 > $1.1 }.prefix(16).map(\.0)
    }
}

private extension NSScreen {
    func overlap(_ rect: CGRect, top: CGFloat) -> CGFloat {
        var screen = frame
        screen.origin.y = top - screen.maxY
        let part = screen.intersection(rect)
        return part.isNull ? 0 : part.width * part.height
    }
}
