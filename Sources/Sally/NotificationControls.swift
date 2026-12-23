import AppKit
import SallyCore

/// Resolve only live macOS banners. Never open history, press the body of a
/// notification, select a suggested response or act on a window underneath it.
struct NotificationControls {
    private struct Card {
        let element: AXUIElement
        let banner: VisibleBanner
        let frame: CGRect
    }

    private let root: AXUIElement

    init() throws {
        guard AXIsProcessTrusted() else { throw SallyError("Enable Accessibility in Sally Setup to read notifications.") }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
        guard apps.count == 1, let app = apps.first,
              app.bundleURL?.path == "/System/Library/CoreServices/NotificationCenter.app" else {
            throw SallyError("macOS Notification Center isn’t available.")
        }
        root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.25)
    }

    private func cards() throws -> [Card] {
        let unavailable = SallyError("Couldn’t verify the visible notifications. Try again.")
        guard let windows = root.read("AXWindows") as? [AXUIElement] else { throw unavailable }
        var result = [Card]()
        var pending = windows
        var remaining = 96
        while let element = pending.popLast() {
            try Task.checkCancellation()
            remaining -= 1
            guard remaining >= 0, let node = Node(element) else { throw unavailable }
            guard ["AXWindow", "AXGroup", "AXScrollArea"].contains(node.rawRole) else { continue }
            if node.rawRole == "AXWindow", node.subrole != "AXSystemDialog" { continue }
            let id = element.read("AXIdentifier") as? String ?? ""
            if id == "widgets-overlay-view" { continue }
            guard ["AXNotificationCenterBanner", "AXNotificationCenterAlert"].contains(node.subrole) else {
                pending.append(contentsOf: node.children)
                continue
            }
            guard let frame = node.frame, !frame.isEmpty, !id.isEmpty, node.allowed else { throw unavailable }
            var count: UInt32 = 0
            guard CGGetDisplaysWithRect(frame, 0, nil, &count) == .success, count > 0 else { continue }
            let description = element.read("AXDescription") as? String ?? ""
            let title = node.children.first { $0.read("AXIdentifier") as? String == "title" }?.read("AXValue") as? String ?? ""
            guard !title.isEmpty || !description.isEmpty else { throw unavailable }
            result.append(Card(element: element, banner: VisibleBanner(id: id, description: description, title: title), frame: frame))
        }
        return result
    }

    private func resolve(_ query: String, id: String? = nil) throws -> Card {
        let visible = try cards().filter { id == nil || $0.banner.id == id }
        let selected = try VisibleBanner.select(query, from: visible.map(\.banner))
        guard let card = visible.first(where: { $0.banner == selected }) else { throw SallyError("The notification changed.") }
        return card
    }

    func matchingBanner(_ query: String) throws -> VisibleBanner? {
        let visible = try cards().map(\.banner)
        guard visible.contains(where: { $0.matches(query) }) else { return nil }
        return try VisibleBanner.select(query, from: visible)
    }

    func read(_ query: String) async throws -> VisibleBanner {
        try resolve(query).banner
    }

    func upperRightBanner() async throws -> VisibleBanner? {
        guard let point = CGEvent(source: nil)?.location else { return nil }
        var display: CGDirectDisplayID = 0
        var count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count == 1 else { return nil }
        let bounds = CGDisplayBounds(display)
        let visible = try cards().filter {
            bounds.intersects($0.frame) && $0.frame.midX > bounds.midX &&
                $0.frame.minY >= bounds.minY && $0.frame.minY < bounds.minY + bounds.height / 3
        }
        return visible.count == 1 ? visible[0].banner : nil
    }

    func dismiss(_ query: String, id: String? = nil) async throws -> String {
        let card = try resolve(query, id: id)
        var raw: CFArray?
        guard AXUIElementCopyActionNames(card.element, &raw) == .success,
              let actions = raw as? [String], let close = actions.first(where: VisibleBanner.isDismissal) else {
            throw SallyError("macOS didn’t expose a Close action for that notification.")
        }
        let current = try resolve(query, id: id)
        guard current.element == card.element, current.banner == card.banner else {
            throw SallyError("The notification changed. Try again.")
        }
        try Task.checkCancellation()
        guard AXUIElementPerformAction(card.element, close as CFString) == .success else {
            throw SallyError("macOS couldn’t close that notification.")
        }
        // A successful AX call alone doesn't prove that the card disappeared.
        for delay in [35, 65, 110, 170, 240, 280, 350] {
            try await Task.sleep(for: .milliseconds(delay))
            if let visible = try? cards(), !visible.contains(where: { $0.banner.id == card.banner.id }) {
                return card.banner.source.isEmpty ? "Notification dismissed" : card.banner.source + " notification dismissed"
            }
        }
        throw SallyError("Couldn’t verify dismissal. Check the notification.")
    }
}

/// Native prompts can belong to a system service while a browser remains frontmost.
/// Never send a global Escape, inspect field values or click inferred coordinates.
enum PromptCancel {
    private struct Match {
        let dialog: AXUIElement
        let button: AXUIElement
        let frame: CGRect
    }

    private static let protected = SallyError("macOS may protect this prompt. Click Cancel directly if it’s visible.")

    static func handles(_ action: Action) -> Bool {
        switch action {
        case .cancelPrompt, .dismissNotification(_, nil, false): return true
        default: return false
        }
    }

    static func resolve(_ action: Action, onlyOwner: pid_t? = nil,
                        appNames: () -> [String] = { SpokenApp.installed.map { $0.deletingPathExtension().lastPathComponent } }) async throws -> String {
        guard AXIsProcessTrusted() else { throw SallyError("Enable Accessibility in Sally Setup to press Cancel.") }
        var query: String
        let implicit: Bool
        switch action {
        case .cancelPrompt(let name): query = name; implicit = false
        case .dismissNotification(let name, nil, false): query = name; implicit = true
        case .dismissNotification(let name, let id, _):
            guard onlyOwner == nil else { throw protected }
            return try await NotificationControls().dismiss(name, id: id)
        default: throw protected
        }
        // PID-scoped checks may never dismiss a real banner.
        let center = implicit && onlyOwner == nil ? try NotificationControls() : nil
        var banner = try center?.matchingBanner(query)
        var prompt = try find(query, alertsOnly: implicit, onlyOwner: onlyOwner)
        if banner == nil, prompt == nil, !query.isEmpty,
           let corrected = SpokenApp.correction(query, among: appNames()) {
            query = corrected
            banner = try center?.matchingBanner(query)
            prompt = try find(query, alertsOnly: implicit, onlyOwner: onlyOwner)
        }
        if let banner, let center {
            guard prompt == nil else { throw SallyError("Both a banner and a dialog match. Say press Cancel or name the banner.") }
            return try await center.dismiss(query, id: banner.id)
        }
        guard let match = prompt else {
            throw SallyError("No matching accessible alert. If macOS protects this prompt, click Cancel directly.")
        }
        var owner: pid_t = 0
        guard AXUIElementGetPid(match.dialog, &owner) == .success,
              onlyOwner == nil || owner == onlyOwner else { throw protected }
        try Task.checkCancellation()
        guard identifies(query, dialog: match.dialog, owner: owner),
              let current = candidate(match.button, in: match.dialog), current.frame == match.frame,
              isVisible(current) else { throw protected }
        try Task.checkCancellation()
        guard AXUIElementPerformAction(current.button, "AXPress" as CFString) == .success else { throw protected }
        // Do not retry. An identical second prompt could appear in the same position.
        for delay in [35, 65, 120, 200, 350] {
            try await Task.sleep(for: .milliseconds(delay))
            if kill(owner, 0) == -1 && errno == ESRCH { return "The prompt closed." }
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(current.dialog, "AXRole" as CFString, &value) == .invalidUIElement { return "The prompt closed." }
            if current.dialog.read("AXHidden") as? Bool == true { return "The prompt closed." }
            if let windows = AXUIElementCreateApplication(owner).read("AXWindows") as? [AXUIElement],
               !windows.contains(current.dialog), !isVisible(current) { return "The prompt closed." }
        }
        throw SallyError("Cancel was pressed once. I couldn’t verify the prompt closed.")
    }

    private static func find(_ query: String, alertsOnly: Bool, onlyOwner: pid_t?) throws -> Match? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]] else { throw protected }
        // An authentication agent can expose a dialog through Accessibility
        // without a corresponding capturable window. Still require a live hit test.
        let services = ["com.apple.LocalAuthentication.UIAgent", "com.apple.CoreAuthUI", "com.apple.SecurityAgent"]
        let agents = Set(services.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .map(\.processIdentifier))
        var owners = agents
        var matches = [Match]()
        let deadline = ContinuousClock.now + .milliseconds(850)
        for window in windows {
            try Task.checkCancellation()
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 90, frame.height > 55,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            owners.insert(pid)
        }
        for pid in owners where onlyOwner == nil || pid == onlyOwner {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw SallyError("Couldn’t verify every visible prompt. Try again.") }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.08)
            var roots = app.read("AXWindows") as? [AXUIElement] ?? []
            if let focused = asElement(app.read("AXFocusedWindow")), !roots.contains(focused) { roots.append(focused) }
            let systemPrompt = agents.contains(pid)
            if systemPrompt, let main = asElement(app.read("AXMainWindow")), !roots.contains(main) {
                roots.append(main)
            }
            for root in roots {
                // Avoid fetching children and web metadata for ordinary app windows.
                let subrole = root.read("AXSubrole") as? String ?? ""
                let alert = ["AXSystemDialog", "AXAlert"].contains(subrole) || systemPrompt
                    || (subrole == "AXDialog" && root.read("AXModal") as? Bool == true)
                if alertsOnly && !alert { continue }
                var dialogs = alertsOnly && !systemPrompt ? [] : (root.read("AXSheets") as? [AXUIElement] ?? [])
                if alert || subrole == "AXDialog" || root.read("AXRole") as? String == "AXSheet"
                    || root.read("AXModal") as? Bool == true || root.read("AXCancelButton") != nil {
                    dialogs.append(root)
                }
                for dialog in dialogs where identifies(query, dialog: dialog, owner: pid) {
                    try collect(dialog, into: &matches)
                }
            }
        }
        guard matches.count <= 1 else { throw SallyError("More than one dialog has Cancel. Bring just one into view.") }
        return matches.first
    }

    // An authorization service can own the window. Match the displayed app
    // heading as well as the owner, never an arbitrary mention in the body.
    private static func identifies(_ query: String, dialog: AXUIElement, owner: pid_t) -> Bool {
        if query.isEmpty { return true }
        func equal(_ name: String?) -> Bool {
            VisibleBanner.sameName(query, name ?? "")
        }
        if equal(NSRunningApplication(processIdentifier: owner)?.localizedName)
            || equal(dialog.read("AXTitle") as? String) { return true }
        var pending = [dialog]
        for _ in 0..<64 {
            guard let item = pending.popLast() else { break }
            guard let node = Node(item), node.allowed else { continue }
            if node.rawRole == "AXStaticText",
               equal(item.read("AXValue") as? String) || equal(item.read("AXTitle") as? String) { return true }
            if ["AXWindow", "AXSheet", "AXGroup", "AXScrollArea"].contains(node.rawRole) {
                pending.append(contentsOf: node.children)
            }
        }
        return false
    }

    private static func collect(_ dialog: AXUIElement, into matches: inout [Match]) throws {
        var pending = [dialog]
        var seen = Set<AXUIElement>()
        if let button = asElement(dialog.read("AXCancelButton")) {
            if let match = candidate(button, in: dialog), isVisible(match),
               !matches.contains(where: { $0.button == button }) { matches.append(match) }
            return
        }
        while let element = pending.popLast() {
            try Task.checkCancellation()
            guard seen.insert(element).inserted, let node = Node(element) else { continue }
            guard seen.count <= 100 else { throw protected }
            if ["AXWindow", "AXSheet", "AXGroup", "AXSplitGroup", "AXScrollArea"].contains(node.rawRole) {
                pending.append(contentsOf: node.children)
            } else if node.rawRole == "AXButton", let match = candidate(element, in: dialog),
                      isVisible(match), !matches.contains(where: { $0.button == element }) {
                matches.append(match)
            }
        }
    }

    private static func candidate(_ button: AXUIElement, in dialog: AXUIElement) -> Match? {
        guard let node = Node(button), node.rawRole == "AXButton", node.allowed,
              button.read("AXEnabled") as? Bool == true, node.label?.name.lowercased() == "cancel",
              let frame = node.frame, !frame.isEmpty, let bounds = Node(dialog)?.frame,
              bounds.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return nil }
        return Match(dialog: dialog, button: button, frame: frame)
    }

    private static func isVisible(_ match: Match) -> Bool {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(match.frame.midX),
            Float(match.frame.midY), &hit) == .success, let hit else { return false }
        return hit == match.button || asElement(hit.read("AXParent")) == match.button
    }
}
