import AppKit
import SwiftUI

final class CommandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// macOS would otherwise move it down, out of the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
    }
}

enum BarLayout {
    static let widths = [368, 448, 560, 680]
    static var width: Int {
        let value = UserDefaults.standard.integer(forKey: "barWidth")
        return widths.contains(value) ? value : 448
    }
    static var top: Bool { UserDefaults.standard.object(forKey: "barTop") as? Bool ?? true }
}

@MainActor final class HUD {
    private let panel = CommandPanel()
    private let glow = CommandPanel()
    private let session: Session
    private let host: NSHostingView<SessionNotch>
    private var place = NotchPlace()
    private var screen: NSScreen?
    private var size = CGSize.zero
    private var phase = Phase.hidden

    init(_ session: Session) {
        self.session = session
        host = NSHostingView(rootView: SessionNotch(session: session, place: place, resize: { _ in }))
        // The panel follows the content, never the other way round.
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.title = "Sally commands"
        panel.contentView = host
        // Light must never take a click meant for the app below it.
        glow.ignoresMouseEvents = true
        glow.contentView = GlowView()
        glow.alphaValue = 0
    }

    func update(_ phase: Phase) {
        // Give the keyboard back to the app that had it.
        if self.phase == .typing && phase != .typing { panel.orderOut(nil) }
        let hidden = self.phase == .hidden
        self.phase = phase
        guard phase != .hidden else { retract(); return }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let moved = screen != self.screen
        self.screen = screen
        place = NotchPlace(screen)
        host.rootView = SessionNotch(session: session, place: place, resize: { [weak self] in self?.resize($0) })
        if hidden || moved {
            panel.alphaValue = screen.hasNotch && place.top ? 1 : 0
            panel.setFrame(frame(for: closed), display: true)
        }
        panel.orderFrontRegardless()
        if !hidden { arrange(animated: !moved) }
        if phase == .typing { panel.makeKey() }
    }

    private func resize(_ size: CGSize) {
        self.size = size
        if phase != .hidden { arrange(animated: true) }
    }

    /// The camera housing, or a sliver of the same shape on a screen without one.
    private var closed: CGSize { CGSize(width: screen?.hasNotch == true ? place.gap : place.idle * 0.7, height: place.strip) }

    private func frame(for size: CGSize) -> NSRect {
        guard let screen else { return .zero }
        let width = size.width + 2 * place.flare
        let y = place.top ? screen.frame.maxY - size.height : screen.visibleFrame.minY + 26
        return NSRect(x: (screen.frame.midX - width / 2).rounded(), y: y, width: width, height: size.height)
    }

    private func arrange(animated: Bool) {
        let rect = frame(for: size), light = rect.insetBy(dx: -GlowView.margin, dy: -GlowView.margin)
        let shining = switch phase {
        case .question, .review: true
        case .typing: session.question != nil
        default: false
        }
        if glow.alphaValue == 0 { glow.setFrame(light, display: false) }
        if shining { glow.order(.below, relativeTo: panel.windowNumber) }
        else { glow.orderOut(nil); glow.alphaValue = 0 }
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated && !still ? 0.34 : 0
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 1.15, 0.4, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(rect, display: true)
            guard shining else { return }
            glow.animator().alphaValue = 1
            glow.animator().setFrame(light, display: true)
        }
    }

    private func retract() {
        glow.orderOut(nil)
        glow.alphaValue = 0
        guard panel.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { panel.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(frame(for: closed), display: true)
            if screen?.hasNotch != true || !place.top { panel.animator().alphaValue = 0 }
        } completionHandler: {
            MainActor.assumeIsolated { if self.phase == .hidden { self.panel.orderOut(nil) } }
        }
    }
}

private extension NSScreen {
    var hasNotch: Bool { safeAreaInsets.top > 0 }
}

private extension NotchPlace {
    @MainActor init(_ screen: NSScreen) {
        top = BarLayout.top
        width = min(screen.visibleFrame.width - 40, CGFloat(max(440, BarLayout.width)))
        guard top else { return }
        if screen.hasNotch, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            strip = screen.safeAreaInsets.top
            gap = right.minX - left.maxX
        } else {
            strip = min(38, max(28, screen.frame.maxY - screen.visibleFrame.maxY))
        }
    }
}

private struct SessionNotch: View {
    @ObservedObject var session: Session
    let place: NotchPlace
    let resize: (CGSize) -> Void

    var body: some View {
        NotchView(content: NotchContent(session), place: place, deadline: session.deadline, meter: session.meter, screen: session.model.screen,
                  actions: NotchActions(control: run, submit: session.handleTyped, confirm: session.confirm), resize: resize)
    }

    private func run(_ control: NotchContent.Control) {
        switch control {
        case .type: session.beginTyping()
        case .insert: session.finishDictation()
        case .cancel: session.reset()
        case .stop: session.stop()
        }
    }
}

/// A warm light under the lower edge, breathing slowly. Core Animation runs it, so waiting costs almost nothing.
final class GlowView: NSView {
    static let margin: CGFloat = 60
    private let light = CALayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        light.shadowColor = NSColor(red: 1, green: 0.627, blue: 0.157, alpha: 1).cgColor
        light.shadowRadius = 17
        light.shadowOffset = .zero
        light.shadowOpacity = 0.8
        layer?.addSublayer(light)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let breath = CABasicAnimation(keyPath: "shadowOpacity")
        breath.fromValue = 0.42
        breath.toValue = 0.9
        breath.duration = 1.8
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        light.add(breath, forKey: "breath")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let box = bounds.insetBy(dx: Self.margin, dy: Self.margin)
        light.frame = bounds
        light.shadowPath = CGPath(roundedRect: CGRect(x: box.minX + 0.07 * box.width, y: box.minY - 4, width: 0.86 * box.width, height: max(56, box.height * 0.4)),
                                  cornerWidth: 28, cornerHeight: 28, transform: nil)
        CATransaction.commit()
    }
}
