import SallyCore
import SwiftUI

/// What the notch says. Amber means Sally is waiting for the person, so nothing else may use it.
struct NotchContent: Equatable {
    enum Mark { case voice, quiet, ripple, tick, problem, waiting, keyboard }
    enum Control { case type, insert, cancel, stop }

    var mark: Mark
    var label = ""
    var text = ""
    var note = ""
    var steps = [String]()
    var options = [Answer]()
    var controls = [Control]()
    var needsYou = false
    var approval = false
    var field = false

    var open: Bool { field || !text.isEmpty }
}

extension NotchContent {
    @MainActor init?(_ session: Session) {
        let partial = session.partial
        switch session.phase {
        case .hidden: return nil
        case .starting:
            self.init(mark: .ripple, label: "Starting", text: "Getting ready to listen", controls: [.stop])
        case .listening where partial.isEmpty:
            self.init(mark: session.quietInput ? .quiet : .voice, controls: [.stop])
        case .listening:
            self.init(mark: .voice, text: partial, controls: [.type, .stop])
        case .typing:
            self.init(mark: session.question == nil ? .keyboard : .waiting, label: session.question ?? "", controls: [.cancel],
                      needsYou: session.question != nil, field: true)
        case .dictating(let field):
            let draft = [session.draft, partial].filter { !$0.isEmpty }.joined(separator: " ")
            self.init(mark: .voice, label: field + " · say “done” to insert", text: draft.isEmpty ? "What should I type?" : draft,
                      controls: [.insert, .cancel])
        case .busy(let name, let detail):
            self.init(mark: .ripple, label: name, text: detail, controls: [.cancel])
        case .message(let title, let detail, let error):
            self.init(mark: error ? .problem : .tick, label: title, text: detail,
                      controls: [session.listening && !error ? .stop : .cancel])
        case .question(let question, let options) where partial.isEmpty:
            self.init(mark: .waiting, label: "Sally needs an answer", text: question, options: options,
                      controls: [.type, .cancel], needsYou: true)
        case .question(let question, let options):
            self.init(mark: .voice, label: question, text: partial, options: options, controls: [.cancel], needsYou: true)
        case .review(let app, let actions):
            let steps = actions.map(Commands.describe)
            self.init(mark: .waiting, label: "Sally needs your OK", text: steps.count == 1 ? steps[0] : "Do these \(steps.count) steps?",
                      note: "In " + app, steps: steps.count == 1 ? [] : steps, needsYou: true, approval: true)
        }
    }
}

/// Where the notch hangs. A screen without a camera has no gap to leave.
struct NotchPlace: Equatable {
    static let flare: CGFloat = 12
    var top = true
    var strip: CGFloat = 32
    var gap: CGFloat = 40
    var width: CGFloat = 440

    var idle: CGFloat { gap + 2 * 68 }
    var flare: CGFloat { top ? Self.flare : 0 }
}

/// Flush with the screen edge, flowing out of it at the top corners.
struct NotchShape: Shape {
    let flare: CGFloat

    static func radius(_ height: CGFloat) -> CGFloat { min(28, height / 2) }

    func path(in rect: CGRect) -> Path {
        guard flare > 0 else { return Path(roundedRect: rect, cornerRadius: Self.radius(rect.height), style: .continuous) }
        return Path { path in
            path.move(to: rect.origin)
            path.addQuadCurve(to: CGPoint(x: rect.minX + flare, y: rect.minY + flare), control: CGPoint(x: rect.minX + flare, y: rect.minY))
            NotchEdge(flare: flare).add(to: &path, in: rect)
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - flare, y: rect.minY))
            path.closeSubpath()
        }
    }
}

/// The sides and lower edge, where the light sits.
struct NotchEdge: Shape {
    let flare: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + flare, y: rect.minY + flare))
            add(to: &path, in: rect)
        }
    }

    func add(to path: inout Path, in rect: CGRect) {
        let left = rect.minX + flare, right = rect.maxX - flare
        let radius = max(0, min(NotchShape.radius(rect.height), rect.height - flare))
        path.addArc(tangent1End: CGPoint(x: left, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: right, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.minY), radius: radius)
        path.addLine(to: CGPoint(x: right, y: rect.minY + flare))
    }
}

extension Color {
    static let sallyLight = Color(red: 0.96, green: 0.714, blue: 0.404)
    fileprivate static let ink = Color(red: 0.957, green: 0.953, blue: 0.941)
    fileprivate static let soft = Color(red: 0.706, green: 0.694, blue: 0.667)
}

struct NotchActions {
    var control: (NotchContent.Control) -> Void = { _ in }
    var submit: (String) -> Void = { _ in }
    var confirm: () -> Void = {}
}

struct NotchView: View {
    let content: NotchContent?
    let place: NotchPlace
    let deadline: Deadline?
    let meter: Meter
    let screen: LiveWindow
    let actions: NotchActions
    let resize: (CGSize) -> Void

    var body: some View {
        let shape = NotchShape(flare: place.flare)
        ZStack(alignment: .top) {
            shape.fill(.black)
            if let content {
                VStack(alignment: .leading, spacing: 0) {
                    strip(content)
                    if content.open { details(content) }
                }
                .frame(width: content.open ? place.width : place.idle, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
                .id(stage(content))
                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.05)), removal: .identity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(shape)
        .overlay {
            if let content, content.open {
                // Keeps the shape visible against a black window.
                NotchEdge(flare: place.flare).stroke(.white.opacity(0.12), lineWidth: 1)
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
                if content.needsYou { WarmLight(flare: place.flare, deadline: deadline).transition(.opacity) }
            }
        }
        .foregroundStyle(Color.ink)
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.3), value: content?.needsYou)
    }

    /// New words in the same stage change in place. A new stage fades in.
    private func stage(_ content: NotchContent) -> String {
        "\(content.mark) \(content.open) \(content.field) \(content.approval) \(content.label)"
    }

    private func strip(_ content: NotchContent) -> some View {
        HStack(spacing: 6) {
            NotchMark(mark: content.mark, amber: content.needsYou, meter: meter)
            if content.mark == .voice, !content.needsYou { LiveIndicator(screen: screen) }
            Spacer(minLength: 0)
            ForEach(content.controls, id: \.self) { control in
                Button { actions.control(control) } label: {
                    Image(systemName: control.symbol).font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24).background(.white.opacity(0.11), in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.plain).accessibilityLabel(control.label).help(control.label)
            }
        }
        .padding(.leading, content.open ? 24 : 18).padding(.trailing, 12)
        .frame(height: place.strip)
    }

    private func details(_ content: NotchContent) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if !content.label.isEmpty {
                Text(content.label).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(content.mark == .waiting ? Color.sallyLight : Color.soft)
                    .lineLimit(content.needsYou ? 3 : 1)
            }
            if content.field {
                NotchField(prompt: content.needsYou ? "Type your answer" : "Type a Mac command", submit: actions.submit) { actions.control(.cancel) }
            } else {
                Text(content.text).font(font(content)).lineSpacing(1.5)
                    .lineLimit(content.mark == .voice || content.mark == .ripple ? 4 : 18)
                    .truncationMode(content.mark == .voice ? .head : .tail)
            }
            if !content.note.isEmpty { Text(content.note).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.soft) }
            if !content.steps.isEmpty { steps(content.steps) }
            if !content.options.isEmpty { options(content.options) }
            if content.approval { approval }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 24).padding(.top, 5).padding(.bottom, 20)
    }

    private func font(_ content: NotchContent) -> Font {
        if content.text.count > 110 { return .system(size: 14, weight: .medium) }
        return .system(size: content.needsYou ? 20 : 17, weight: .semibold)
    }

    private func steps(_ steps: [String]) -> some View {
        let list = VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(String(index + 1)).foregroundStyle(Color.soft).monospacedDigit()
                    Text(step).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.font(.system(size: 14, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
        return ViewThatFits(in: .vertical) {
            list
            ScrollView { list }.frame(height: 210)
        }.frame(maxHeight: 210).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
    }

    private func options(_ options: [Answer]) -> some View {
        VStack(spacing: 6) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                Button { actions.submit(option.reply) } label: {
                    HStack(spacing: 11) {
                        Text(String(index + 1)).fontWeight(.semibold).foregroundStyle(Color.sallyLight).monospacedDigit()
                        Text(option.label).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 14, weight: .medium)).padding(.horizontal, 12).frame(height: 34)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 11)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(.top, 5)
    }

    private var approval: some View {
        HStack(spacing: 8) {
            pill("Confirm", fill: .sallyLight, ink: Color(red: 0.114, green: 0.071, blue: 0.024), actions.confirm)
            pill("Cancel", fill: .white.opacity(0.13), ink: .ink) { actions.control(.cancel) }
        }.padding(.top, 8)
    }

    private func pill(_ title: String, fill: Color, ink: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink)
                .padding(.horizontal, 18).frame(height: 32).background(fill, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain)
    }
}

private extension NotchContent.Control {
    var symbol: String {
        switch self {
        case .type: "keyboard"
        case .insert: "checkmark"
        case .cancel: "xmark"
        case .stop: "stop.fill"
        }
    }

    var label: String {
        switch self {
        case .type: "Type instead"
        case .insert: "Insert text"
        case .cancel: "Cancel"
        case .stop: "Stop listening"
        }
    }
}

private struct NotchField: View {
    let prompt: String
    let submit: (String) -> Void
    let cancel: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $text)
            .textFieldStyle(.plain).font(.system(size: 18, weight: .medium)).focused($focused)
            .onSubmit { submit(text) }
            .onExitCommand(perform: cancel)
            .onAppear { DispatchQueue.main.async { focused = true } }
    }
}

/// The line along the lower edge. It closes towards the middle as the time to answer runs out.
private struct WarmLight: View {
    let flare: CGFloat
    let deadline: Deadline?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: still || deadline == nil)) { time in
            let half = 0.5 * (still ? 1 : deadline?.remaining(at: time.date) ?? 1)
            let fade = min(0.18, half)
            NotchEdge(flare: flare).stroke(Color.sallyLight, lineWidth: 3)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black, location: 0.95)],
                                     startPoint: .top, endPoint: .bottom))
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0.5 - half), .init(color: .black, location: 0.5 - half + fade),
                    .init(color: .black, location: 0.5 + half - fade), .init(color: .clear, location: 0.5 + half)
                ], startPoint: .leading, endPoint: .trailing))
        }
        .clipShape(NotchShape(flare: flare))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct NotchMark: View {
    let mark: NotchContent.Mark
    let amber: Bool
    @ObservedObject var meter: Meter
    @State private var moving = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            switch mark {
            case .voice: bars { [0.45, 0.8, 1, 0.65, 0.9][$0] * 18 * meter.value + 4 }
                    .animation(.easeOut(duration: 0.08), value: meter.value)
            case .quiet: bars { _ in 4 }.opacity(0.4)
                    .help("Quiet input. Check your microphone if you’re speaking.").accessibilityLabel("Quiet input")
            case .ripple:
                HStack(spacing: 3) {
                    ForEach(0..<5) { index in
                        Capsule().frame(width: 3, height: 5).opacity(moving || still ? 1 : 0.28)
                            .animation(still ? nil : .easeInOut(duration: 0.55).repeatForever().delay(Double(index) * 0.13), value: moving)
                    }
                }
            case .waiting:
                Circle().fill(Color.sallyLight).frame(width: 10, height: 10).shadow(color: .sallyLight, radius: 5)
                    .scaleEffect(moving ? 1.12 : 0.84)
                    .animation(still ? nil : .easeInOut(duration: 1.8).repeatForever(), value: moving)
            case .tick: Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
            case .problem: Image(systemName: "exclamationmark.circle").font(.system(size: 15, weight: .semibold))
            case .keyboard: Image(systemName: "keyboard").font(.system(size: 13, weight: .medium))
            }
        }
        .foregroundStyle(amber ? Color.sallyLight : .ink)
        .frame(height: 22)
        .accessibilityHidden(mark != .quiet)
        .onAppear { moving = true }
    }

    private func bars(_ height: @escaping (Int) -> Double) -> some View {
        HStack(spacing: 3) { ForEach(0..<5) { Capsule().frame(width: 3, height: height($0)) } }
    }
}

private struct LiveIndicator: View {
    @ObservedObject var screen: LiveWindow
    var body: some View {
        if screen.isLive {
            Image(systemName: "rectangle.inset.filled.and.cursorarrow").font(.system(size: 11))
                .foregroundStyle(Color.soft)
                .accessibilityLabel("Live window active")
                .help("Reading the active window locally")
        }
    }
}
