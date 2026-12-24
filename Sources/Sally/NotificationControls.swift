import AppKit
import SallyCore

/// Resolve only live macOS banners. Never open history, press the body of a
/// notification, select a suggested response or act on a window underneath it.
struct NotificationControls {
    private struct Card {
        let element: AXUIElement
        let banner: VisibleBanner
        let frame: CGRect
        /// macOS groups one app's notifications into a single visible card.
        let stacked: Bool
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
            let stacked = ["AXNotificationCenterBannerStack", "AXNotificationCenterAlertStack"].contains(node.subrole)
            guard stacked || ["AXNotificationCenterBanner", "AXNotificationCenterAlert"].contains(node.subrole) else {
                pending.append(contentsOf: node.children)
                continue
            }
            guard let frame = node.frame, !frame.isEmpty, !id.isEmpty, node.allowed else { throw unavailable }
            var count: UInt32 = 0
            guard CGGetDisplaysWithRect(frame, 0, nil, &count) == .success, count > 0 else { continue }
            let description = element.read("AXDescription") as? String ?? ""
            let title = node.children.first { $0.read("AXIdentifier") as? String == "title" }?.read("AXValue") as? String ?? ""
            guard !title.isEmpty || !description.isEmpty else { throw unavailable }
            result.append(Card(element: element, banner: VisibleBanner(id: id, description: description, title: title), frame: frame, stacked: stacked))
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

    private static func actions(_ card: Card) -> [String] {
        var raw: CFArray?
        return AXUIElementCopyActionNames(card.element, &raw) == .success ? raw as? [String] ?? [] : []
    }

    func dismiss(_ query: String, id: String? = nil) async throws -> String {
        let card = try resolve(query, id: id)
        guard let close = Self.actions(card).first(where: { VisibleBanner.isDismissal($0, stacked: card.stacked) }) else {
            throw SallyError("macOS didn’t expose a Close action for that notification.")
        }
        guard let current = try cards().first(where: { $0.banner.id == card.banner.id }),
              current.element == card.element, current.banner == card.banner else {
            throw SallyError("The notification changed. Try again.")
        }
        return try await perform(close, on: card)
    }

    /// Press a button by name, or nil when no visible notification has it. Cancel closes a notification
    /// that offers no Cancel of its own.
    func press(_ button: String, on description: String) async throws -> String? {
        let fits = try cards().compactMap { card in VisibleBanner.fit(description, card.banner.source + " " + card.banner.text).map { (card, $0) } }
        guard let best = fits.map(\.1).max() else { return nil }
        let options = fits.filter { $0.1 == best }.compactMap { card, _ -> (Card, String)? in
            let actions = Self.actions(card)
            let action = actions.first { VisibleBanner.isButton($0, named: button) } ??
                (["cancel", "close", "dismiss"].contains(button) ? actions.first { VisibleBanner.isDismissal($0, stacked: card.stacked) } : nil)
            return action.map { (card, $0) }
        }
        guard let (card, action) = options.first else { return nil }
        guard options.count == 1 else { throw SallyError("Several notifications match. Say the app name or a few words from the title.") }
        return try await perform(action, on: card)
    }

    private func perform(_ action: String, on card: Card) async throws -> String {
        try Task.checkCancellation()
        guard AXUIElementPerformAction(card.element, action as CFString) == .success else {
            throw SallyError("macOS couldn’t press that on the notification.")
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

struct PromptMissing: LocalizedError {
    let errorDescription: String?
}

/// Prompts can belong to a system service or a background app while another app keeps focus.
/// Never send a global Escape, inspect field values or click inferred coordinates.
enum PromptPress {
    private struct Match: Equatable {
        let dialog: AXUIElement
        let button: AXUIElement
        let name: String
        let frame: CGRect
        /// Everything the prompt says, so a loose description can pick between prompts.
        var text = ""

        static func == (a: Self, b: Self) -> Bool {
            a.dialog == b.dialog && a.button == b.button && a.name == b.name && a.frame == b.frame
        }
    }

    private static let protected = SallyError("macOS may protect this prompt. Click its button directly if it’s visible.")

    static func handles(_ action: Action) -> Bool {
        switch action {
        case .pressPrompt, .dismissNotification(_, nil, false): return true
        default: return false
        }
    }

    static func resolve(_ action: Action, onlyOwner: pid_t? = nil,
                        appNames: () -> [String] = { SpokenApp.installed.map { $0.deletingPathExtension().lastPathComponent } }) async throws -> String {
        guard AXIsProcessTrusted() else { throw SallyError("Enable Accessibility in Sally Setup to answer prompts.") }
        var query: String
        switch action {
        case .pressPrompt(let button, let description):
            // A dialog's own button comes before closing a notification that merely fits.
            if let match = try find(button, on: description, onlyOwner: onlyOwner) {
                return try await press(match, button: button, onlyOwner: onlyOwner)
            }
            if onlyOwner == nil, let done = try await NotificationControls().press(button, on: description) { return done }
            throw PromptMissing(errorDescription: "No visible prompt has a \(button.capitalized) button I can reach. If macOS protects it, click it directly.")
        case .dismissNotification(let name, nil, false): query = name
        case .dismissNotification(let name, let id, _):
            guard onlyOwner == nil else { throw protected }
            return try await NotificationControls().dismiss(name, id: id)
        default: throw protected
        }
        // PID-scoped checks may never dismiss a real banner.
        let center = onlyOwner == nil ? try NotificationControls() : nil
        var banner = try center?.matchingBanner(query)
        var prompt = try find("cancel", on: query, alertsOnly: true, onlyOwner: onlyOwner)
        if banner == nil, prompt == nil, !query.isEmpty,
           let corrected = SpokenApp.correction(query, among: appNames()) {
            query = corrected
            banner = try center?.matchingBanner(query)
            prompt = try find("cancel", on: query, alertsOnly: true, onlyOwner: onlyOwner)
        }
        if let banner, let center {
            guard prompt == nil else { throw SallyError("Both a banner and a dialog match. Say press Cancel or name the banner.") }
            return try await center.dismiss(query, id: banner.id)
        }
        guard let match = prompt else {
            throw SallyError("No matching accessible alert. If macOS protects this prompt, click Cancel directly.")
        }
        return try await press(match, button: "cancel", onlyOwner: onlyOwner)
    }

    private static func press(_ match: Match, button: String, onlyOwner: pid_t?) async throws -> String {
        var owner: pid_t = 0
        guard AXUIElementGetPid(match.dialog, &owner) == .success,
              onlyOwner == nil || owner == onlyOwner else { throw protected }
        try Task.checkCancellation()
        guard let current = candidate(match.button, in: match.dialog, named: button), current == match,
              isVisible(current) else { throw protected }
        let label = current.name
        guard ActionPolicy.needsReview([.click(button)], planned: false) || !ActionPolicy.needsReview([.click(label)], planned: false) else {
            throw SallyError("Say “press \(label) on that prompt” to review this action.")
        }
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
        // An update window can stay open with its next step. Only Cancel promises that it closes.
        guard button == "cancel" else { return "Pressed \(label)." }
        throw SallyError("\(label) was pressed once. I couldn’t verify the prompt closed.")
    }

    private static func find(_ button: String, on query: String, alertsOnly: Bool = false, onlyOwner: pid_t?) throws -> Match? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]] else { throw protected }
        // An authentication agent can expose a dialog through Accessibility
        // without a corresponding capturable window. Still require a live hit test.
        let services = ["com.apple.LocalAuthentication.UIAgent", "com.apple.CoreAuthUI", "com.apple.SecurityAgent"]
        let agents = Set(services.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .map(\.processIdentifier))
        // Front to back, so a slow background app can't hide the prompt on top.
        var owners = Array(agents)
        let center = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier
        var matches = [Match]()
        let deadline = ContinuousClock.now + .milliseconds(850)
        for window in windows {
            try Task.checkCancellation()
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 90, frame.height > 55,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            if pid != center, !owners.contains(pid) { owners.append(pid) }
        }
        for pid in owners where onlyOwner == nil || pid == onlyOwner {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else {
                if !matches.isEmpty { break }
                throw SallyError("Couldn’t verify every visible prompt. Try again.")
            }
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
                    || root.read("AXModal") as? Bool == true || root.read("AXCancelButton") != nil || (!alertsOnly && isSmall(root)) {
                    dialogs.append(root)
                }
                for dialog in dialogs where !alertsOnly || identifies(query, dialog: dialog, owner: pid) {
                    try collect(button, in: dialog, owner: pid, into: &matches)
                }
            }
        }
        if !alertsOnly {
            let fits = matches.map { VisibleBanner.fit(query, $0.text) }
            let best = fits.compactMap { $0 }.max()
            matches = zip(matches, fits).filter { best != nil && $1 == best }.map(\.0)
        }
        guard matches.count <= 1 else { throw SallyError("More than one prompt has \(button.capitalized). Name the app or a few words from it.") }
        return matches.first
    }

    /// Updaters often use an ordinary little window rather than a dialog.
    private static func isSmall(_ window: AXUIElement) -> Bool {
        guard let frame = Node(window)?.frame else { return false }
        return frame.width <= 820 && frame.height <= 520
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

    private static func collect(_ button: String, in dialog: AXUIElement, owner: pid_t, into matches: inout [Match]) throws {
        var pending = [dialog]
        var seen = Set<AXUIElement>()
        var text = [NSRunningApplication(processIdentifier: owner)?.localizedName ?? "", dialog.read("AXTitle") as? String ?? ""]
        var found = [Match]()
        if button == "cancel", let cancel = asElement(dialog.read("AXCancelButton")),
           let match = candidate(cancel, in: dialog, named: button), isVisible(match) { found.append(match) }
        while let element = pending.popLast(), seen.count < 300 {
            try Task.checkCancellation()
            guard seen.insert(element).inserted, let node = Node(element) else { continue }
            switch node.rawRole {
            case "AXStaticText": text.append((element.read("AXValue") as? String) ?? (element.read("AXTitle") as? String) ?? "")
            case "AXButton":
                if let match = candidate(element, in: dialog, named: button), isVisible(match), !found.contains(match) { found.append(match) }
            case "AXTable", "AXOutline", "AXTextArea", "AXTextField", "AXMenuBar", "AXToolbar": continue
            default: pending.append(contentsOf: node.children)
            }
        }
        // “Later” means “Remind Me Later” unless a button says exactly that.
        let exact = found.filter { ScreenReference.tokens($0.name) == ScreenReference.tokens(button) }
        for var match in exact.isEmpty ? found : exact where !matches.contains(match) {
            match.text = text.joined(separator: " ")
            matches.append(match)
        }
    }

    private static func candidate(_ button: AXUIElement, in dialog: AXUIElement, named name: String) -> Match? {
        guard let node = Node(button), node.rawRole == "AXButton", node.allowed,
              button.read("AXEnabled") as? Bool == true, let label = node.label?.name,
              let frame = node.frame, !frame.isEmpty, let bounds = Node(dialog)?.frame,
              bounds.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return nil }
        let words = ScreenReference.tokens(name), caption = ScreenReference.tokens(label)
        guard caption == words || (name != "cancel" && !words.isEmpty && caption.count <= words.count + 3 && Set(words).isSubset(of: caption)) else { return nil }
        return Match(dialog: dialog, button: button, name: label, frame: frame)
    }

    private static func isVisible(_ match: Match) -> Bool {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(match.frame.midX),
            Float(match.frame.midY), &hit) == .success, let hit else { return false }
        return hit == match.button || asElement(hit.read("AXParent")) == match.button
    }
}
