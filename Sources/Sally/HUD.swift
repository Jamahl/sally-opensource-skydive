import AppKit
import SwiftUI
import SallyCore

final class CommandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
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
    private let panel = CommandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
    private let session: Session
    private var typing = false

    init(_ session: Session) {
        self.session = session
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.hasShadow = true
        panel.title = "Sally commands"
    }

    func update(_ phase: Phase) {
        if typing && phase != .typing { panel.orderOut(nil) }
        typing = phase == .typing
        guard phase != .hidden else { panel.orderOut(nil); return }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame
        let top = !typing && BarLayout.top
        let width = min(bounds.width - 16, CGFloat(typing ? 530 : max(phase == .listening ? 368 : 448, BarLayout.width)))
        let view = NSHostingView(rootView: CapsuleView(session: session, phase: phase, width: width))
        panel.contentView = view
        let size = view.fittingSize
        let ceiling = min(bounds.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        let y = typing ? bounds.midY + 50 : (top ? ceiling - size.height - 3 : bounds.minY + 26)
        let rect = NSRect(origin: CGPoint(x: bounds.midX - size.width / 2, y: y), size: size)
        let reveal = top && !panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(reveal ? rect.offsetBy(dx: 0, dy: 18) : rect, display: true)
        panel.alphaValue = reveal ? 0 : 1
        panel.orderFrontRegardless()
        if reveal {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                panel.animator().alphaValue = 1
                panel.animator().setFrame(rect, display: true)
            }
        }
        if typing { panel.makeKey() }
    }
}

private struct CapsuleView: View {
    @ObservedObject var session: Session
    let phase: Phase
    let width: CGFloat
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                content
                if phase != .typing && session.listening {
                    action("stop.fill", "Stop listening", session.stop)
                }
            }
            if case .review(_, let actions) = phase {
                let detail = actions.enumerated().map { "\($0.offset + 1).  " + Commands.describe($0.element) }.joined(separator: "\n")
                ViewThatFits(in: .vertical) {
                    reviewText(detail).fixedSize(horizontal: false, vertical: true)
                    ScrollView { reviewText(detail) }.frame(height: 210)
                }.frame(maxHeight: 210).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(session.listening ? "Say “confirm” or “cancel”" : "Check each action").foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel", action: session.reset)
                    Button("Confirm", action: session.confirm).buttonStyle(.borderedProminent).tint(.indigo)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(width: width, alignment: .leading)
        .foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 24).fill(Color(red: 0.09, green: 0.09, blue: 0.15).opacity(0.98)))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.14)))
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func reviewText(_ text: String) -> some View {
        Text(text).lineSpacing(5).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .typing:
            Image(systemName: "command").font(.title2)
            TextField("Type a Mac command…", text: $text)
                .textFieldStyle(.plain).font(.system(size: 18)).focused($focused)
                .onSubmit { session.handleTyped(text) }
                .onExitCommand(perform: session.reset)
                .onAppear { DispatchQueue.main.async { focused = true } }
            action("arrow.up.circle.fill", "Run command") { session.handleTyped(text) }
            action("xmark", "Dismiss", session.reset)
        case .review(let name, _):
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            Text("Review actions in " + name).font(.headline)
            Spacer()
        case .dictating(let field):
            WaveMeter(meter: session.meter)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(field).lineLimit(1)
                    Text("· Say “done” to insert").fixedSize()
                }.font(.caption.bold())
                Text(session.draft.isEmpty && session.partial.isEmpty ? "What should I type?" : session.draft + " " + session.partial)
                    .lineLimit(2, reservesSpace: true).truncationMode(.head)
            }.frame(maxWidth: .infinity, alignment: .leading)
            action("checkmark", "Insert text") { session.finishDictation() }
            action("xmark", "Cancel dictation", session.reset)
        case .listening:
            WaveMeter(meter: session.meter)
            LiveIndicator(screen: session.model.screen)
            Text(session.partial.isEmpty ? (session.quietInput ? "Quiet input · Check mic if speaking" : "Listening…") : session.partial)
                .lineLimit(2).font(.system(size: 15, weight: .medium)).truncationMode(.head)
                .frame(maxWidth: .infinity, minHeight: 35, maxHeight: 35, alignment: .leading)
            action("keyboard", "Type a command", session.beginTyping)
        case .starting:
            ProgressView().controlSize(.small)
            Text("Starting on-device speech…")
            Spacer()
            action("xmark", "Cancel", session.stop)
        case .busy(let name, let detail):
            ProgressView().controlSize(.small)
            caption(name, detail, lines: 2)
            action("xmark", "Cancel action", session.reset)
        case .message(let title, let detail, let error):
            Image(systemName: error ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.title2).foregroundStyle(error ? .orange : .mint)
            // While Sally waits for an answer, show what she is hearing above the question.
            caption(session.partial.isEmpty ? title : session.partial, detail, lines: 15)
            if !session.listening { action("xmark", "Dismiss", session.reset) }
        case .hidden: EmptyView()
        }
    }

    private func caption(_ title: String, _ detail: String, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            Text(detail).font(.system(size: 14, weight: .medium)).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func action(_ icon: String, _ label: String, _ handler: @escaping () -> Void) -> some View {
        Button(action: handler) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32).background(.white.opacity(0.12), in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(label).help(label)
    }
}

private struct WaveMeter: View {
    @ObservedObject var meter: Meter
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<7) { index in
                let scale = [0.34, 0.64, 1.0, 0.59, 0.87, 0.6, 0.28][index]
                Capsule().frame(width: 3, height: 4 + scale * (5 + 25 * meter.value))
            }
        }.frame(height: 35).foregroundStyle(.linearGradient(colors: [.cyan, .purple], startPoint: .leading, endPoint: .trailing))
            .animation(.easeOut(duration: 0.08), value: meter.value).accessibilityHidden(true)
    }
}

private struct LiveIndicator: View {
    @ObservedObject var screen: LiveWindow
    var body: some View {
        if screen.isLive {
            Image(systemName: "rectangle.inset.filled.and.cursorarrow")
                .foregroundStyle(.mint)
                .accessibilityLabel("Live window active")
                .help("Reading the active window locally")
        }
    }
}
