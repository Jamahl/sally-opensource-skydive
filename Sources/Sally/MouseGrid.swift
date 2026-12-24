import AppKit
import SallyCore

@MainActor
final class MouseGrid {
    private var panel: NSPanel?
    var isVisible: Bool { panel?.isVisible == true }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    func run(_ command: String, target app: Target) async throws {
        try Task.checkCancellation()
        if command == "hide" { return hide() }
        if command == "show" { return try show() }

        guard isVisible, let grid = panel?.contentView as? GridView,
              let id = panel?.screen?.cgDirectDisplayID, CGDisplayBounds(id) == grid.display else {
            hide()
            throw SallyError("Say “show grid” on the display you want to use.")
        }
        let parts = command.split(separator: " ")
        guard let number = parts.last.flatMap({ Int($0) }), (1...36).contains(number) else {
            throw SallyError("Choose a grid number from 1 to 36.")
        }
        let cell = grid.region.cell(number)
        let verb = parts.dropLast().joined(separator: " ")
        if verb == "zoom" {
            guard max(cell.width, cell.height) > 1.5 else {
                throw SallyError("At maximum zoom. Choose a cell or say “show grid” to reset.")
            }
            grid.region = cell
            return
        }
        try checkAccess()
        if verb == "link" || verb == "button" {
            let locked = try await app.locked()
            guard isVisible, panel?.contentView === grid, grid.region.cell(number) == cell else {
                throw SallyError("The grid changed. Choose the cell again.")
            }
            // Exclude the overlay itself from the system-wide Accessibility hit test.
            panel?.orderOut(nil)
            do { try await locked.clickInside(cell, role: verb) }
            catch {
                if panel?.contentView === grid { panel?.orderFrontRegardless() }
                throw error
            }
            guard panel?.contentView === grid else { return }
            return hide()
        }
        let target = cell.center
        hide()
        if parts.count == 4, parts[0] == "drag", parts[2] == "to",
           let start = Int(parts[1]), (1...36).contains(start), start != number {
            return try await drag(from: grid.region.cell(start).center, to: target, pid: nil)
        }
        if verb == "move" { return try post(mouse(.mouseMoved, target)) }
        try press(verb, at: target)
    }

    func perform(_ gesture: Gesture, from source: CGPoint, to destination: CGPoint?, pid: pid_t) async throws {
        try checkAccess()
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw SallyError("Focus changed.") }
        switch gesture {
        case .hover: try post(mouse(.mouseMoved, source))
        case .doubleClick: try press("double click", at: source)
        case .rightClick: try press("right click", at: source)
        case .drag:
            guard let destination else { throw SallyError("Choose a drop target.") }
            try await drag(from: source, to: destination, pid: pid)
        }
    }

    func click(_ verb: String = "click", at point: CGPoint) throws {
        try checkAccess()
        hide()
        try press(verb, at: point)
    }

    func drag(from start: CGPoint, to end: CGPoint) async throws {
        try checkAccess()
        hide()
        try await drag(from: start, to: end, pid: nil)
    }

    func pointer(_ command: String) throws {
        try checkAccess()
        let point = try cursor()
        hide()
        try press(command, at: point)
    }

    func scroll(_ direction: String, in target: Target) async throws {
        try checkAccess()
        if try await target.pageBrowser(direction) { return }
        guard Target.foreground?.processIdentifier == target.pid else { throw SallyError("Focus changed before scrolling.") }
        try scroll(direction)
    }

    func scroll(_ direction: String) throws {
        try checkAccess()
        let delta: (Int32, Int32)
        switch direction {
        case "up": delta = (440, 0)
        case "down": delta = (-440, 0)
        case "left": delta = (0, 440)
        case "right": delta = (0, -440)
        default: throw SallyError("Choose a scroll direction.")
        }
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: delta.0, wheel2: delta.1, wheel3: 0) else {
            throw SallyError("Couldn’t create a scroll event.")
        }
        let point = try cursor()
        event.location = point
        // Honor a pointer over a specific pane. Otherwise aim at the front window.
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
           let window = windows.first(where: { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0 }),
           let bounds = window[kCGWindowBounds as String] as? NSDictionary,
           let frame = CGRect(dictionaryRepresentation: bounds), !frame.insetBy(dx: 8, dy: 40).contains(point) {
            event.location = frame.center
        }
        post(event)
    }

    private func show() throws {
        let point = try cursor()
        guard let screen = NSScreen.screens.first(where: {
            $0.cgDirectDisplayID.map { CGDisplayBounds($0).contains(point) } == true
        }), let id = screen.cgDirectDisplayID else {
            throw SallyError("Move the pointer onto a connected display.")
        }
        hide()
        let window = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.contentView = GridView(display: CGDisplayBounds(id))
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        panel = window
    }

    private func checkAccess() throws {
        try Task.checkCancellation()
        guard AXIsProcessTrusted() else { throw SallyError("Allow Accessibility in System Settings first.") }
    }

    private func cursor() throws -> CGPoint {
        guard let point = CGEvent(source: nil)?.location else { throw SallyError("Couldn’t locate the pointer.") }
        return point
    }

    private func mouse(_ type: CGEventType, _ point: CGPoint, button: CGMouseButton = .left) throws -> CGEvent {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        else { throw SallyError("Couldn’t create a mouse event.") }
        return event
    }

    private func post(_ event: CGEvent) {
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: 0x53414C59)
        event.post(tap: .cghidEventTap)
    }

    private func press(_ verb: String, at point: CGPoint) throws {
        guard ["click", "double click", "right click"].contains(verb) else { throw SallyError("Unknown click type.") }
        let right = verb == "right click"
        let button: CGMouseButton = right ? .right : .left
        for count in 1...(verb == "double click" ? 2 : 1) {
            let down = try mouse(right ? .rightMouseDown : .leftMouseDown, point, button: button)
            let up = try mouse(right ? .rightMouseUp : .leftMouseUp, point, button: button)
            down.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            up.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            post(down)
            post(up)
        }
    }

    private func drag(from start: CGPoint, to target: CGPoint, pid: pid_t?) async throws {
        let release = try mouse(.leftMouseUp, start)
        try post(mouse(.mouseMoved, start))
        try post(mouse(.leftMouseDown, start))
        defer { post(release) } // Even a cancelled drag must release at its last actual point.
        for step in 1...16 {
            try await Task.sleep(for: .milliseconds(12))
            if let pid, NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
                throw SallyError("The foreground app changed during dragging.")
            }
            let t = CGFloat(step) / 16
            let point = CGPoint(x: start.x + (target.x - start.x) * t, y: start.y + (target.y - start.y) * t)
            try post(mouse(.leftMouseDragged, point))
            release.location = point
        }
    }
}

// Use global Quartz points for both hit targets and drawing. Convert to
// display-local coordinates only inside the flipped overlay, without pixel scaling.
private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }

    func cell(_ number: Int) -> CGRect {
        let w = width / 6, h = height / 6
        return CGRect(x: minX + CGFloat((number - 1) % 6) * w, y: minY + CGFloat((number - 1) / 6) * h,
                      width: w, height: h)
    }
}

private final class GridView: NSView {
    let display: CGRect
    var region: CGRect { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    init(display: CGRect) {
        self.display = display
        self.region = display
        super.init(frame: CGRect(origin: .zero, size: display.size))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // A separate key keeps the target visible when the cells shrink to a few points.
    private func labelArea(for target: CGRect, accent: NSColor, ink: NSColor) -> CGRect {
        guard target.width < 144 || target.height < 108 else { return target }
        let right = target.midX < bounds.midX
        let key = CGRect(x: right ? target.maxX + 16 : target.minX - 196,
                         y: max(40, min(bounds.maxY - 168, target.midY - 72)), width: 180, height: 144)
        accent.setStroke()
        NSBezierPath.strokeLine(from: CGPoint(x: right ? target.maxX : target.minX, y: target.midY),
                                to: CGPoint(x: right ? key.minX : key.maxX, y: key.midY))
        NSBezierPath(rect: target).stroke()
        accent.withAlphaComponent(0.62).setStroke()
        let lattice = NSBezierPath()
        lattice.lineWidth = 0.5
        for i in 1..<6 {
            let x = target.minX + target.width * CGFloat(i) / 6
            let y = target.minY + target.height * CGFloat(i) / 6
            lattice.move(to: CGPoint(x: x, y: target.minY))
            lattice.line(to: CGPoint(x: x, y: target.maxY))
            lattice.move(to: CGPoint(x: target.minX, y: y))
            lattice.line(to: CGPoint(x: target.maxX, y: y))
        }
        lattice.stroke()
        ink.setFill()
        NSBezierPath(roundedRect: key.insetBy(dx: -5, dy: -5), xRadius: 8, yRadius: 8).fill()
        return key
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        let accent = NSColor(calibratedRed: 0.57, green: 0.55, blue: 1, alpha: 0.94)
        let ink = NSColor(calibratedRed: 0.07, green: 0.065, blue: 0.15, alpha: 0.94)
        let target = region.offsetBy(dx: -display.minX, dy: -display.minY)
        let area = labelArea(for: target, accent: accent, ink: ink)
        let compact = region != display
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: compact ? 11 : 14, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        for number in 1...36 {
            let cell = area.cell(number)
            accent.withAlphaComponent(0.48).setStroke()
            NSBezierPath(rect: cell.insetBy(dx: 0.5, dy: 0.5)).stroke()
            let w: CGFloat = compact ? 21 : 32, h: CGFloat = compact ? 16 : 24
            let box = CGRect(x: cell.midX - w/2, y: cell.midY - h/2, width: w, height: h)
            let badge = NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6)
            ink.setFill()
            badge.fill()
            accent.setStroke()
            badge.stroke()
            let label = String(number) as NSString
            let size = label.size(withAttributes: attributes)
            label.draw(at: CGPoint(x: cell.midX - size.width/2, y: cell.midY - size.height/2), withAttributes: attributes)
        }
    }
}
