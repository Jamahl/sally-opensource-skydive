import AppKit
import Synchronization
#if canImport(SallyCore)
import SallyCore
#endif

/// A number stays with one control for a whole task, so Muse only has to be told what changed.
final class ControlNumbers: Sendable {
    /// Words read from the window's pixels all belong to the window, so only their place tells them apart.
    private struct Key: Hashable, @unchecked Sendable { let element: AXUIElement, place: CGRect? }
    private struct Look {
        var known = [Key: Int]()
        var last = [(name: String, key: Key)]()
        var highest = 0
    }
    private let look = Mutex(Look())

    /// Apps often rebuild a control while redrawing. The only one with its role and name is still the same one.
    /// Look-alikes are not matched up: after a list scrolls, the third checkbox belongs to another row.
    func numbers(for targets: [(label: ControlLabel, element: AXUIElement)]) -> [Int] {
        look.withLock { look in
            let now = targets.map { (name: $0.label.role + "\n" + $0.label.name, key: Key(element: $0.element, place: $0.label.isRead ? $0.label.frame : nil)) }
            let before = Dictionary(grouping: look.last, by: \.name)
            for (name, items) in Dictionary(grouping: now, by: \.name) {
                guard items.count == 1, let old = before[name], old.count == 1, look.known[items[0].key] == nil else { continue }
                look.known[items[0].key] = look.known.removeValue(forKey: old[0].key)
            }
            look.last = now
            return now.map { item in
                if let number = look.known[item.key] { return number }
                look.highest += 1
                look.known[item.key] = look.highest
                return look.highest
            }
        }
    }
}

/// One look at the window. Field contents are never read into it, only whether a field is empty.
struct ObservedWindow: @unchecked Sendable {
    let snapshot: ControlSnapshot
    /// In the same order as the snapshot's targets.
    private let controls: [GoalControl]
    private let states: [Int: Int]
    private let app: String

    /// `lines` are words read from the window's pixels, for an app that describes little of itself.
    init(_ state: ControlSnapshot, lines: [ScreenLayout.Line] = [], controls reader: MacControls, app: String, numbers: ControlNumbers) throws {
        var state = state
        let known = state.targets.compactMap(\.label.frame)
        // Clocks, counts and durations change by themselves and are nothing to press.
        state.targets += lines.filter { line in
            line.text.contains(where: \.isLetter) && !known.contains { $0.contains(CGPoint(x: line.frame.midX, y: line.frame.midY)) }
        }.map { (ControlLabel(name: $0.text, role: ControlLabel.read, frame: $0.frame), state.window.element) }
        var flags = [Int: Int]()
        controls = try zip(state.targets, numbers.numbers(for: state.targets)).map { target, number in
            try Task.checkCancellation()
            let (label, element) = target
            var status = [String]()
            if element == state.focused, !label.isRead { status.append("focused") }
            if let region = label.region, region != .main, region != .page { status.append(region.rawValue) }
            if let expanded = label.expanded { status.append(expanded ? "expanded" : "collapsed") }
            if ["checkbox","switch","radio","tab"].contains(label.role),
               let value = try? reader.taskValue(element, label: label) as? NSNumber {
                flags[number] = value.intValue
                status.append(value.intValue == 0 ? "off" : value.intValue == 1 ? "selected" : "mixed")
            }
            if label.role == "field", let count = element.read("AXNumberOfCharacters") as? Int {
                status.append(count == 0 ? "empty" : "has text")
            }
            let position = label.frame.flatMap { rect -> String? in
                guard abs(rect.midX) < 1_000_000, abs(rect.midY) < 1_000_000 else { return nil }
                return "\(Int(rect.midX)),\(Int(rect.midY))"
            } ?? ""
            return GoalControl(id: number, role: label.role, name: String(label.name.prefix(140)),
                               state: status.joined(separator: " "), position: position)
        }
        snapshot = state
        states = flags
        self.app = app
    }

    /// Everything in the window.
    private var whole: GoalScene {
        GoalScene(app: app, title: String((snapshot.window.title ?? "").prefix(140)), site: snapshot.pageURL?.host ?? "",
                  controls: controls, text: snapshot.excerpts)
    }

    func scene(for goal: String = "", notes: String = "") -> GoalScene { whole.shown(for: goal, notes: notes) }

    func describe(_ element: AXUIElement) -> String? {
        guard let index = snapshot.targets.firstIndex(where: { $0.element == element && !$0.label.isRead }) else { return nil }
        return "\(controls[index].id) \(controls[index].role) \"\(controls[index].name)\""
    }

    func samePage(as other: Self) -> Bool {
        snapshot.window == other.snapshot.window && snapshot.page == other.snapshot.page && snapshot.pageURL == other.snapshot.pageURL
    }

    /// Two looks in a row that match mean the window has finished drawing.
    func matches(_ other: Self) -> Bool {
        samePage(as: other) && controls == other.controls && snapshot.excerpts == other.snapshot.excerpts
    }

    /// Return in a search field only searches.
    var searching: Bool {
        guard let focused = snapshot.focused,
              let label = snapshot.targets.first(where: { $0.element == focused })?.label else { return false }
        return focused.read("AXSubrole") as? String == "AXSearchField" ||
            !ControlLabel.matchingIndices("search", among: [label], fieldOnly: true).isEmpty
    }

    /// The page can search itself. The browser's address bar doesn't count.
    var hasPageSearch: Bool {
        let fields = snapshot.targets.map(\.label).filter { $0.onPage && $0.role == "field" }
        return !ControlLabel.matchingIndices("search", among: fields, fieldOnly: true).isEmpty
    }

    var focusedOnPage: Bool {
        guard let focused = snapshot.focused else { return false }
        return snapshot.page != nil && snapshot.targets.first(where: { $0.element == focused })?.label.onPage != false
    }

    /// Find the very same control again, however many others share its name.
    func validate(_ item: GoalControl, against live: Self) throws -> Int {
        guard samePage(as: live), let old = controls.firstIndex(where: { $0.id == item.id }),
              let index = live.controls.firstIndex(where: { $0.id == item.id }),
              snapshot.targets[old].element == live.snapshot.targets[index].element,
              live.controls[index].role == item.role, live.controls[index].name == item.name,
              states[item.id] == live.states[item.id] else {
            throw SallyError("The control moved or changed. Check the page.")
        }
        return index
    }

    /// Only the current requested field may be read for local comparison.
    func apply(_ move: GoalMove, index: Int, controls: MacControls) throws -> String? {
        let (label, element) = snapshot.targets[index]
        switch move.action {
        case .fill(_, let text):
            guard label.role == "field", let prior = try controls.taskValue(element, label: label) as? String else {
                throw SallyError("Couldn’t verify the current field.")
            }
            if prior == text { return "The field already had that text." }
            try controls.applyTask(snapshot, index: index, text: text, expectedValue: prior as NSString)
            return "The text is in the field."
        case .focus:
            try controls.pressTaskControl(snapshot, index: index)
            return "The cursor is in the field."
        case .click:
            if let value = states[self.controls[index].id] {
                try controls.applyTask(snapshot, index: index, text: nil, expectedValue: NSNumber(value: value))
            } else {
                try controls.pressTaskControl(snapshot, index: index)
            }
            return nil
        default: throw SallyError("Unsupported control operation.")
        }
    }

    func evidence(after move: GoalMove, from before: Self) -> String? {
        if move.requiresStateVerification {
            guard samePage(as: before), move.verified(in: whole) else { return nil }
            return "It is now in the requested state."
        }
        if case .playback(let playing) = move.action {
            let buttons = snapshot.targets.compactMap { AppCommand.operation($0.label) }
            return buttons.filter { $0 == .playback(playing: !playing) }.count == 1 &&
                !buttons.contains(.playback(playing: playing)) ? "It is \(playing ? "playing" : "paused")." : nil
        }
        if case .click = move.action, let item = move.control, let old = before.states[item.id], let current = states[item.id] {
            return current == old ? nil : current == 0 ? "It is now off." : "It is now selected."
        }
        if !samePage(as: before) { return "The page or window changed." }
        if snapshot.focused != before.snapshot.focused { return "The cursor moved." }
        return controls != before.controls || snapshot.excerpts != before.snapshot.excerpts ? "The screen changed." : nil
    }
}
