import Foundation

/// IDs belong to a single observation. Only the Mac adapter holds element references or field values.
public struct GoalControl: Codable, Sendable, Equatable {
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

public struct GoalScene: Encodable, Sendable, Equatable {
    public let app: String
    public let title: String
    public let site: String
    public let controls: [GoalControl]
    public let text: [String]

    public var menus: [String]?
    public var preferredTools: [String]?

    public init(app: String, title: String, site: String = "", controls: [GoalControl], text: [String] = []) {
        self.app = app
        self.title = title
        self.site = site
        self.controls = controls
        self.text = text
    }
}

public struct GoalStep: Codable, Equatable, Sendable {
    public enum Tool: String, Codable, CaseIterable, Sendable {
        case click, fill, focus, scroll, open, visit, search, settings, shortcut, system
        case folder, window, chromeTab, playback, history, paragraph, copyParagraph, selectText
        case article, findInPage, overlay, editAddress, replaceText
        case hover, rightClick, doubleClick, drag, menu, arrange, file
        case wait, inspect, done, ask
    }

    public let tool: Tool
    public let id: Int
    public let value: String

    public init(_ tool: Tool, id: Int = 0, value: String = "") {
        self.tool = tool
        self.id = id
        self.value = value
    }
}

public struct GoalRequest: Encodable, Sendable {
    public let goal: String
    public let screen: GoalScene
    public let history: [String]
    public let feedback: String
    public let background: String
    public let date: String
    public var previousAction: String?
    public var recentCommands: [String]?
    public var desktop: [String]?

    public init(goal: String, screen: GoalScene, history: [String] = [], feedback: String = "", background: String = "") {
        self.goal = goal
        self.screen = screen
        self.history = history
        self.feedback = feedback
        self.background = String(background.prefix(2000))
        self.date = Date.now.formatted(date: .complete, time: .omitted)
    }
}

public struct GoalMove: Equatable, Sendable {
    public let action: Action
    public let control: GoalControl?
    var outcome: ControlOutcome? = nil

    public var requiresStateVerification: Bool { outcome != nil }

    public func verified(in scene: GoalScene) -> Bool {
        guard let outcome else { return false }
        return (try? outcome.satisfied(in: scene)) == true
    }

    /// Keep typed values and web query parameters out of the planner's history.
    public var summary: String {
        switch action {
        case .desktop(.file): "Finder operation"
        case .fill(let name, _): "Filled " + name
        case .replaceText: "Replaced text"
        case .selectText: "Selected text"
        case .editAddress: "Edited address"
        case .findInPage: "Used Find on page"
        case .visit(let link): "Opened " + (Commands.webURL(link)?.host ?? "website")
        default: Commands.describe(action)
        }
    }
}

extension GoalRequest {
    private func mentions(_ text: String) -> Bool {
        let words = { (s: String) in " " + s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " " }
        return words(goal).contains(words(text))
    }

    private func sourced(_ value: String, field: String) -> Bool {
        if goal.localizedCaseInsensitiveContains(value) ||
           Commands.formattedInput(goal, field: field).localizedCaseInsensitiveContains(value) { return true }
        if goal.contains(#/(?i)\b(my|saved|context|profile|usual)\b/#), background.localizedCaseInsensitiveContains(value) { return true }
        if goal.contains(#/(?i)\b(copy|transfer|use the selected|from the page)\b/#),
           screen.text.contains(where: { $0.contains(value) }) { return true }
        return false
    }

    private func fieldValue(_ value: String, name: String) throws -> String {
        let formatted = Commands.formattedInput(value, field: name)
        guard !value.isEmpty, sourced(value, field: name) || sourced(formatted, field: name) else {
            throw SallyError("Use only a supplied value or ask for the missing detail.")
        }
        guard ProfileKey.field(name) == .email else { return formatted }
        let address = #/[\p{L}\d_+%-]+(?:\.[\p{L}\d_+%-]+)*@[\p{L}\d-]+(?:\.[\p{L}\d-]+)+/#
        let addresses = Commands.formattedInput(goal, field: "Email").matches(of: address)
        if addresses.count == 1 { return String(addresses[0].output) }
        guard addresses.isEmpty, formatted.wholeMatch(of: address) != nil else {
            throw SallyError("Ask which single email address to use.")
        }
        return formatted
    }

    public var readOnly: Bool {
        goal.contains(#/(?i)^(?:what |where |who |which |how (?:many|much|do|can|to) |describe |summari[sz]e |look .*?\b(?:describe|tell me|summari[sz]e|what|where)\b)/#)
    }

    /// Convert the proposed tool into one locally supported action. Never parse page text as a command.
    public func move(for step: GoalStep) throws -> GoalMove {
        let invalid = SallyError("Choose a single supported action within the user's request.")
        let value = step.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !readOnly, value.utf8.count <= 1024, value.rangeOfCharacter(from: .controlCharacters) == nil,
              !value.unicodeScalars.contains(where: { $0.properties.isBidiControl }) else { throw invalid }
        if pageLookup && step.tool != .findInPage {
            throw SallyError("Use Find on this page. Do not change the page or fill a form.")
        }
        if Commands.requiresObjectLookup(goal), [.fill, .open, .focus].contains(step.tool) {
            throw SallyError("Choose the requested object instead of a text field or app.")
        }
        let action: Action
        var target: GoalControl?
        if let gesture = Gesture(rawValue: step.tool.rawValue) {
            guard !Commands.requiresFillOnly(goal), !playbackRequest,
                  let item = screen.controls.first(where: { $0.id == step.id }), step.id > 0,
                  item.role != "field", !item.name.isEmpty, screen.controls.filter({ $0.name == item.name }).count == 1,
                  availableTools(image: false).contains(step.tool) else { throw invalid }
            let destination: String?
            if gesture == .drag {
                guard let id = Int(value), id != item.id,
                      let other = screen.controls.first(where: { $0.id == id }), other.role != "field",
                      !other.name.isEmpty, screen.controls.filter({ $0.name == other.name }).count == 1 else { throw invalid }
                destination = other.name
            } else { destination = nil }
            return GoalMove(action: .desktop(.gesture(gesture, item.name, destination)), control: item)
        }
        if [.click, .fill, .focus].contains(step.tool) {
            if history.isEmpty, availableTools(image: false).contains(where: { Gesture(rawValue: $0.rawValue) != nil }) {
                throw SallyError("Use the requested gesture. Do not substitute an ordinary click or text entry.")
            }
            guard let item = screen.controls.first(where: { $0.id == step.id }), step.id > 0,
                  !item.name.isEmpty, item.name.unicodeScalars.allSatisfy({ !$0.properties.isBidiControl }) else {
                throw SallyError("Choose an ID from the current controls.")
            }
            if playbackRequest && !mentions(item.name) &&
                !item.name.contains(#/(?i)\b(play|pause|resume|unpause)\b/#) {
                throw SallyError("Unrelated control. Use playback play or pause for the current player.")
            }
            target = item
            if item.role == "field" {
                if step.tool == .fill {
                    action = .fill(item.name, try fieldValue(value, name: item.name))
                } else { action = .focus(item.name) }
            } else {
                guard step.tool == .click else { throw invalid }
                // A displayed instruction is never consent to a consequential action.
                let words = item.name.lowercased().split { !$0.isLetter }.map(String.init)
                let sensitive = ["send","submit","post","publish","pay","buy","purchase","checkout","delete","erase","trash","transfer","install","approve","allow","discard"]
                if let verb = words.first(where: { sensitive.contains($0) }), !mentions(verb) {
                    throw SallyError("The goal did not authorize that action. Stop before it.")
                }
                action = .click(item.name)
            }
        } else {
            // Some local models put the rank into id. This never refers to a UI control.
            if step.id > 0, value.isEmpty || value == String(step.id), [.paragraph, .copyParagraph, .article].contains(step.tool) {
                return try move(for: GoalStep(step.tool, value: String(step.id)))
            }
            guard step.id == 0 else { throw invalid }
            switch step.tool {
            case .scroll:
                guard ["up","down","left","right"].contains(value) else { throw invalid }
                action = .scroll(value)
            case .open:
                guard (mentions(value) || (value.lowercased() == "google chrome" && mentions("chrome"))),
                      let parsed = Commands.parse("open " + value),
                      parsed.count == 1, case .launch(let app) = parsed.first, !ActionPolicy.restrictedApp(app)
                else { throw SallyError("Only open an app named by the user.") }
                action = .launch(app)
            case .visit:
                guard let url = Commands.webURL(value), let host = url.host,
                      goal.split(whereSeparator: \.isWhitespace).contains(where: { $0 == value || $0 == url.absoluteString }) ||
                        (url.scheme == "https" && url.port == nil && url.query == nil && url.fragment == nil &&
                         ["","/"].contains(url.path) && (mentions(host) ||
                         (background.localizedCaseInsensitiveContains(host) && goal.contains(#/(?i)\b(my|usual|site|website)\b/#)) ||
                         (["google.com","youtube.com","github.com","reddit.com","techmeme.com","wikipedia.org"].contains(host)
                          && mentions(String(host.split(separator: ".")[0])))))
                else { throw SallyError("Use a user-specified website or search for the requested topic.") }
                action = .visit(url.absoluteString)
            case .search:
                let words = value.split { !$0.isLetter && !$0.isNumber }
                guard goal.contains(#/(?i)\b(find|compare|look up|search|research|google|web|online|look for)\b/#),
                      !goal.contains(#/(?i)\b(password|passcode|secret|api key|credit card|my files|my documents|my email|this page|this window|on my mac)\b/#),
                      !words.isEmpty, words.count <= 32, words.allSatisfy({ mentions(String($0)) }),
                      var url = URLComponents(string: "https://www.google.com/search") else {
                    throw SallyError("Web search requires a search goal and words from the original request.")
                }
                url.queryItems = [URLQueryItem(name: "q", value: words.joined(separator: " "))]
                guard let link = url.url?.absoluteString else { throw invalid }
                action = .visit(link)
            case .settings:
                guard let parsed = Commands.parse("open " + value + " settings"), parsed.count == 1, case .settings(let pane) = parsed.first,
                      mentions(value) || mentions("settings") else { throw invalid }
                action = .settings(pane)
            case .shortcut:
                guard let key = Commands.normalizeShortcut(value),
                      ["command t","command n","command f","command [","command ]","command r","tab","shift tab","escape","return","control tab","control shift tab"].contains(key) ||
                      (Commands.parseSpeech(goal)?.contains(.shortcut(key)) == true && !["command q","command w"].contains(key)) ||
                      (["command c","command a","command z","command shift z","command v","command x"].contains(key) &&
                       ["command c":"copy","command a":"select all","command z":"undo","command shift z":"redo","command v":"paste","command x":"cut"][key].map(mentions) == true)
                else { throw invalid }
                if key == "return", !goal.contains(#/(?i)\b(enter|return|submit|search|send)\b/#) { throw invalid }
                action = .shortcut(key)
            case .system:
                guard let parsed = Commands.parse(value), parsed.count == 1, let first = parsed.first else { throw invalid }
                switch first {
                case .volume where goal.contains(#/(?i)\b(volume|mute|unmute|sound|quieter|louder)\b/#): action = first
                case .bluetooth where mentions("Bluetooth"): action = first
                default: throw invalid
                }
            default: action = try nativeAction(step.tool, value: value)
            }
        }
        if Commands.requiresFillOnly(goal) {
            switch action {
            case .fill, .focus, .scroll, .launch, .visit: break
            default: throw SallyError("The user requested filling only. Do not click or submit.")
            }
        }
        var move = GoalMove(action: action, control: target)
        if step.tool == .click, let target, let desired = ControlOutcome.State(rawValue: value) {
            guard let option = ControlOutcome.Option(target), option.next == desired else {
                throw SallyError("That click would not produce the requested state. Check the control again.")
            }
            move.outcome = ControlOutcome(subject: option.subject, desired: desired)
        }
        return move
    }
}
