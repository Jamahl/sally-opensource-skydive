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
