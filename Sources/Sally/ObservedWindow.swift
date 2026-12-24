import AppKit
#if canImport(SallyCore)
import SallyCore
#endif

/// A control ID refers only to an element in this snapshot. No raw AX values enter the prompt.
struct ObservedWindow: @unchecked Sendable {
    let snapshot: ControlSnapshot
    var scene: GoalScene
    private let states: [Int: Int]
    private let pointed: AXUIElement?

    init(controls: MacControls, app: String, goal: String, previous: ClickAnchor? = nil) throws {
        let state = try controls.taskSnapshot(forPlanner: true)
        // Attach context to existing IDs only. Neither pointer coordinates nor
        // a prior page's labels are carried over as new target candidates.
        let prior = (try? previous?.resolve(in: state)) == nil ? nil : previous?.element
        let pointed = goal.contains(#/(?i)\b(mouse|cursor|pointer|hovering|pointing|here|this one)\b/#)
            ? CGEvent(source: nil).flatMap { controls.atPoint($0.location, systemWide: true)?.element } : nil
        self.pointed = pointed
        let terms = Set(goal.lowercased().split { !$0.isLetter && !$0.isNumber }.filter { $0.count >= 3 })
        let ranked = state.targets.indices.map { index in
            let (label, element) = state.targets[index]
            let relevant = label.name.lowercased().split { !$0.isLetter && !$0.isNumber }.contains { terms.contains($0) }
            let score = (element == state.focused ? 8 : 0) + (relevant ? 4 : 0) + (label.role == "field" ? 2 : 0)
            return (index, score + (element == prior || element == pointed ? 16 : 0))
        }.sorted { $0.1 > $1.1 }
        var flags = [Int:Int]()
        var items = [GoalControl]()
        for (index, _) in ranked.prefix(60) {
            try Task.checkCancellation()
            let (label, element) = state.targets[index]
            var status = element == state.focused ? "focused" : ""
            if element == pointed { status += " under-pointer" }
            if element == prior { status += " last-clicked" }
            status = status.trimmingCharacters(in: .whitespaces)
            if let region = label.region { status += (status.isEmpty ? "" : " ") + region.rawValue }
            if let expanded = label.expanded { status += expanded ? " expanded" : " collapsed" }
            if ["checkbox","switch","radio","tab"].contains(label.role),
               let number = try? controls.taskValue(element, label: label) as? NSNumber {
                flags[index] = number.intValue
                status += number.intValue == 0 ? " off" : number.intValue == 1 ? " selected" : " mixed"
            }
            let position = label.frame.flatMap { rect -> String? in
                guard abs(rect.midX) < 1_000_000, abs(rect.midY) < 1_000_000 else { return nil }
                return "\(Int(rect.midX)),\(Int(rect.midY))"
            } ?? ""
            items.append(GoalControl(id: index + 1, role: label.role, name: String(label.name.prefix(140)),
                                     state: status, position: position))
        }
        snapshot = state
        states = flags
        scene = GoalScene(app: app, title: String((state.window.title ?? "").prefix(140)), site: state.pageURL?.host ?? "",
                          controls: items, text: state.excerpts)
    }

    func samePage(as other: Self) -> Bool {
        snapshot.window == other.snapshot.window && snapshot.page == other.snapshot.page && snapshot.pageURL == other.snapshot.pageURL
    }

    func validate(_ item: GoalControl, against live: Self) throws -> Int {
        let previous = item.id - 1
        guard pointed == live.pointed, samePage(as: live), snapshot.targets.indices.contains(previous) else { throw SallyError("The page changed.") }
        let original = snapshot.targets[previous]
        let matches = live.snapshot.targets.indices.filter {
            let candidate = live.snapshot.targets[$0].label
            return candidate.role == original.label.role && candidate.name == original.label.name
        }
        guard matches.count == 1, let index = matches.first,
              original.element == live.snapshot.targets[index].element, original.label == live.snapshot.targets[index].label,
              states[previous] == live.states[index] else {
            throw SallyError("The control moved, changed or has several matches. Check the page.")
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
            if prior == text { return "value already matched" }
            try controls.applyTask(snapshot, index: index, text: text, expectedValue: prior as NSString)
            return "value verified"
        case .focus:
            try controls.pressTaskControl(snapshot, index: index)
            return "focus verified"
        case .click:
            if let value = states[index] {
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
            guard samePage(as: before), move.verified(in: scene) else { return nil }
            return "requested control state verified"
        }
        if case .playback(let playing) = move.action {
            let controls = snapshot.targets.compactMap { AppCommand.operation($0.label) }
            return controls.filter { $0 == .playback(playing: !playing) }.count == 1 &&
                !controls.contains(.playback(playing: playing)) ? "playback state verified" : nil
        }
        if case .click = move.action, let item = move.control, let old = before.states[item.id - 1] {
            if let index = snapshot.targets.firstIndex(where: { $0.element == before.snapshot.targets[item.id - 1].element }) {
                guard let current = states[index], current != old else { return nil }
                return current == 0 ? "off" : "selected"
            }
        }
        if !samePage(as: before) { return "now in " + scene.app + " " + scene.title }
        if case .shortcut = move.action, snapshot.focused != before.snapshot.focused { return "focus changed" }
        // Focus alone does not prove a click, navigation or scroll succeeded.
        let labels = snapshot.targets.map(\.label)
        if labels != before.snapshot.targets.map(\.label) || scene.text != before.scene.text || states != before.states {
            return "visible content changed"
        }
        return nil
    }
}
