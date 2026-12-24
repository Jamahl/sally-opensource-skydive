import Foundation

/// A requested state is independent of the button that happens to produce it.
/// IDs belong to one observation. Re-find the subject after every redraw.
struct ControlOutcome: Equatable {
    enum State: String {
        case on, off, expanded, collapsed, visible, hidden, selected

        init?(word: String) {
            switch word {
            case "on", "enabled", "enable", "checked": self = .on
            case "off", "disabled", "disable", "unchecked": self = .off
            case "expand", "expanded": self = .expanded
            case "collapse", "collapsed": self = .collapsed
            case "show", "visible": self = .visible
            case "hide", "hidden": self = .hidden
            case "selected": self = .selected
            default: return nil
            }
        }
    }

    let subject: String
    let desired: State
    var message: String { "Verified · \(subject.capitalized) \(desired.rawValue)" }

    struct Option {
        let control: GoalControl
        let subject: String
        let current: State?
        let next: State?

        init?(_ item: GoalControl) {
            control = item
            let flags = item.state.split(separator: " ")
            let name = ControlOutcome.normalize(item.name)
            guard !name.isEmpty else { return nil }
            switch item.role {
            case "switch", "checkbox", "tab", "radio":
                guard flags.contains("selected") != flags.contains("off") else { return nil }
                let active = flags.contains("selected")
                subject = name
                if item.role == "tab" || item.role == "radio" {
                    current = active ? .selected : nil
                    next = active ? nil : .selected
                } else {
                    current = active ? .on : .off
                    next = active ? .off : .on
                }
            case "button":
                let pair = name.split(separator: " ", maxSplits: 1)
                let verb = String(pair[0])
                let directional = pair.count == 2 && ["show","hide","expand","collapse","enable","disable"].contains(verb)
                subject = directional ? ControlOutcome.normalize(String(pair[1])) : name
                if !directional, flags.contains("expanded") || flags.contains("collapsed") {
                    let open = flags.contains("expanded")
                    current = open ? .expanded : .collapsed
                    next = open ? .collapsed : .expanded
                } else {
                    guard directional else { return nil }
                    next = State(word: verb)
                    switch next {
                    case .visible: current = .hidden
                    case .hidden: current = .visible
                    case .expanded: current = .collapsed
                    case .collapsed: current = .expanded
                    case .on: current = .off
                    case .off: current = .on
                    default: return nil
                    }
                }
            default: return nil
            }
        }
    }

    static func normalize(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacing(#/^(?:the|this|that) /#, with: "")
    }

    init(subject: String, desired: State) {
        self.subject = subject
        self.desired = desired
    }

    init?(_ goal: String) {
        guard goal.utf8.count < 180 else { return nil }
        let line = Self.normalize(goal)
        guard line.contains(#/^(?:(?:can|could|would) you )?(?:please )?(?:turn|switch|enable|disable|expand|collapse|hide|show|make|ensure|i want|i need|set) /#) else { return nil }
        let text = line
            .replacing(#/^(?:(?:can|could|would) you )?(?:please )?(?:make sure |ensure |i want |i need |make |set )?/#, with: "")
            .replacing(#/(?: please)?[.!?]?$/#, with: "")
        guard !text.contains(#/\b(and|then|or|except|unless|if|never|not|don.t|without|instead|actually|type|write|enter|search|dictate|say|click|press|find|before|after)\b/#) else { return nil }
        let raw: String
        let word: String
        if let match = text.wholeMatch(of: #/(?:turn |switch )?(.+?) (?:is |are |to be |to |turned |switched )?(on|off|enabled|disabled|checked|unchecked|expanded|collapsed|visible|hidden|selected)/#) {
            raw = String(match.1)
            word = String(match.2)
        } else if let match = text.wholeMatch(of: #/(?:(?:turn|switch) )?(on|off|enable|disable|expand|collapse|hide|show) (.+)/#) {
            raw = String(match.2)
            word = String(match.1)
        } else { return nil }
        let name = Self.normalize(raw).replacing(#/ (?:checkbox|switch|toggle)$/#, with: "")
        guard name.wholeMatch(of: #/[\p{L}\d][\p{L}\d -]{0,70}/#) != nil, let state = State(word: word) else { return nil }
        self.init(subject: name, desired: state)
    }

    func resolve(in scene: GoalScene) throws -> Option? {
        let matches = scene.controls.compactMap(Option.init).filter { $0.subject == subject }
        guard matches.count <= 1 else { throw SallyError("Several controls match “\(subject)”. Name the one you want.") }
        return matches.first
    }

    func satisfied(in scene: GoalScene) throws -> Bool {
        try resolve(in: scene)?.current == desired
    }
}
