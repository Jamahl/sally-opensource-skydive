import Foundation

/// A number stays with one control for a whole task. Only the Mac adapter holds element references or field values.
public struct GoalControl: Sendable, Equatable {
    public let id: Int
    public let role: String
    public let name: String
    public let state: String
    public let position: String

    public init(id: Int, role: String, name: String, state: String = "", position: String = "") {
        self.id = id
        self.role = role
        self.name = name
        self.state = state
        self.position = position
    }
}

public struct GoalScene: Sendable, Equatable {
    public let app: String
    public let title: String
    public let site: String
    public internal(set) var controls: [GoalControl]
    public internal(set) var text: [String]

    public var menus: [String]?

    public init(app: String, title: String, site: String = "", controls: [GoalControl], text: [String] = []) {
        self.app = app
        self.title = title
        self.site = site
        self.controls = controls
        self.text = text
    }
}

public struct GoalStep: Equatable, Sendable {
    public enum Tool: String, CaseIterable, Sendable {
        case click, fill, focus, key, scroll, menu, open, visit, search, folder, window, tab, settings, system
        case playback, history, article, find, selectParagraph, copyParagraph, selectText, replaceText, editAddress
        case dismiss, hover, rightClick, doubleClick, drag, arrange, file, remind
        case wait, look, ask, done

        /// These act on a numbered control.
        var takesControl: Bool { [.click, .fill, .focus, .hover, .rightClick, .doubleClick, .drag].contains(self) }
    }

    public let tool: Tool
    public let id: Int
    public let value: String

    public init(_ tool: Tool, id: Int = 0, value: String = "") {
        self.tool = tool
        self.id = id
        self.value = value
    }

    /// One line from Muse, such as “fill 12 water the lawn”.
    public init?(line: String) {
        let words = line.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ", maxSplits: 1)
        guard let verb = words.first, let tool = Tool.allCases.first(where: { $0.rawValue.lowercased() == verb.lowercased() })
        else { return nil }
        var value = words.count > 1 ? words[1].trimmingCharacters(in: .whitespaces) : ""
        var id = 0
        if tool.takesControl {
            let parts = value.split(separator: " ", maxSplits: 1)
            // A name instead of a number keeps id 0, which is refused with a reason Muse can act on.
            if let first = parts.first, let number = Int(first) {
                id = number
                value = parts.count > 1 ? String(parts[1]) : ""
            }
        }
        if value.count > 1, let first = value.first, first == value.last, first == "\"" { value = String(value.dropFirst().dropLast()) }
        self.init(tool, id: id, value: value)
    }

    public var line: String {
        [tool.rawValue, id > 0 ? String(id) : "", value].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

public struct GoalMove: Equatable, Sendable {
    public let action: Action
    public let control: GoalControl?
    /// Where a drag ends.
    public var destination: GoalControl? = nil
    /// Muse supplied words or a destination that the person didn't say, so they check it first.
    public var invented = false
    var outcome: ControlOutcome? = nil

    public var requiresStateVerification: Bool { outcome != nil }

    public func verified(in scene: GoalScene) -> Bool {
        guard let outcome else { return false }
        return (try? outcome.satisfied(in: scene)) == true
    }

    /// Keep typed values and web query parameters out of progress messages.
    public var summary: String {
        switch action {
        case .desktop(.file): "Finder operation"
        case .fill(let name, _): "Filled " + name
        case .replaceText: "Replaced text"
        case .selectText: "Selected text"
        case .editAddress: "Edited address"
        case .findInPage: "Used Find on page"
        case .remind: "Set a reminder"
        case .visit(let link): "Opened " + (Commands.webURL(link)?.host ?? "website")
        default: Commands.describe(action)
        }
    }
}

/// What a proposed step is checked against: the person's own words, their saved notes and the current screen.
public struct GoalRequest: Sendable {
    public let goal: String
    public let screen: GoalScene
    public let notes: String

    public init(goal: String, screen: GoalScene, notes: String = "") {
        self.goal = goal
        self.screen = screen
        self.notes = notes
    }

    func mentions(_ text: String) -> Bool {
        let words = { (s: String) in " " + s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " " }
        return words(goal).contains(words(text))
    }

    private func said(_ value: String, field: String) -> Bool {
        goal.localizedCaseInsensitiveContains(value) ||
            Commands.formattedInput(goal, field: field).localizedCaseInsensitiveContains(value)
    }

    /// The host was named, or is in the person's notes. “amazon” covers amazon.com.au but not amazon.example.com.
    func names(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if goal.split(whereSeparator: \.isWhitespace).contains(where: { $0 == url.absoluteString }) { return true }
        guard url.scheme == "https", url.port == nil, url.query == nil, url.fragment == nil, ["", "/"].contains(url.path) else { return false }
        if mentions(host) || notes.localizedCaseInsensitiveContains(host) { return true }
        let parts = host.split(separator: ".").drop { $0 == "www" }
        return parts.first.map { mentions(String($0)) } == true && parts.dropFirst().allSatisfy { $0.count <= 3 }
    }

    /// Convert the proposed step into one locally supported action. Never parse page text as a command.
    /// Whether it needs the person's approval is ActionPolicy's decision, not this one's.
    public func move(for step: GoalStep) throws -> GoalMove {
        let value = step.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.utf8.count <= 1024, value.rangeOfCharacter(from: .controlCharacters) == nil,
              !value.unicodeScalars.contains(where: { $0.properties.isBidiControl }) else {
            throw SallyError("Use one short line of plain text.")
        }
        let move = try step.tool.takesControl ? controlMove(step, value: value) : nativeMove(step.tool, value: value)
        if Commands.requiresFillOnly(goal) {
            switch move.action {
            case .fill, .focus, .scroll, .launch, .visit: break
            default: throw SallyError("The person asked to fill things in without submitting. Do not press or submit anything.")
            }
        }
        return move
    }

    private func controlMove(_ step: GoalStep, value: String) throws -> GoalMove {
        func control(_ id: Int) throws -> GoalControl {
            guard let item = screen.controls.first(where: { $0.id == id }), !item.name.isEmpty,
                  item.name.unicodeScalars.allSatisfy({ !$0.properties.isBidiControl }) else {
                throw SallyError("Use a number from the current list of controls.")
            }
            return item
        }
        let item = try control(step.id)
        if let gesture = Gesture(rawValue: step.tool.rawValue) {
            var destination: GoalControl?
            if gesture == .drag {
                guard let id = Int(value), id != item.id else { throw SallyError("Say where to drop it, like “drag 3 7”.") }
                destination = try control(id)
            }
            return GoalMove(action: .desktop(.gesture(gesture, item.name, destination?.name)), control: item, destination: destination)
        }
        guard item.role == "field" else {
            guard step.tool == .click else {
                throw SallyError("\(item.id) is a \(item.role), not a field. Click it, or choose a field.")
            }
            return GoalMove(action: .click(item.name), control: item)
        }
        guard step.tool == .fill else { return GoalMove(action: .focus(item.name), control: item) }
        guard !value.isEmpty else { throw SallyError("Include the text to put in the field.") }
        let text = Commands.formattedInput(value, field: item.name)
        return GoalMove(action: .fill(item.name, text), control: item,
                        invented: !said(value, field: item.name) && !said(text, field: item.name))
    }
}
