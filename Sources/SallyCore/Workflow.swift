import Foundation

/// A user-defined phrase expands once into validated native actions. No model calls or recursion.
public struct VoiceWorkflow: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var phrase: String
    public var steps: String
    public static let preference = "voiceWorkflows"
    public static let contextKey = "localContextNotes"

    public init(id: UUID = UUID(), phrase: String = "", steps: String = "") {
        self.id = id
        self.phrase = phrase
        self.steps = steps
    }

    private static func key(_ text: String) -> String {
        text.lowercased().split(whereSeparator: { $0.isWhitespace || ",.!?".contains($0) }).joined(separator: " ")
    }

    public static func load(from defaults: UserDefaults = .standard) -> [Self] {
        guard let data = defaults.data(forKey: preference) else { return [] }
        return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
    }

    public static func save(_ flows: [Self], to defaults: UserDefaults = .standard) throws {
        var keys = Set<String>()
        for flow in flows {
            let key = key(flow.phrase)
            guard key.contains(where: { $0.isLetter }), flow.phrase.count <= 100, keys.insert(key).inserted else {
                throw SallyError("Choose a unique phrase of up to 100 characters.")
            }
            guard RecentCommands.control(flow.phrase) == nil, !key.hasPrefix("hey sally "), key != "hey sally", !key.hasPrefix("sally "),
                  !["stop","stop listening","help","cancel","confirm","done","show commands"].contains(key),
                  !key.hasPrefix("type "), !key.hasPrefix("dictate ") else {
                throw SallyError("Choose a phrase without a wake word, dictation prefix or session command.")
            }
            if let actions = Commands.parseSpeech(flow.phrase), actions.contains(where: { action in
                switch action {
                case .stop, .confirm, .cancel, .cancelPrompt, .help, .type, .input: return true
                default: return false
                }
            }) { throw SallyError("This phrase is reserved for dictation or session commands.") }
            _ = try flow.actions()
        }
        defaults.set(try JSONEncoder().encode(flows), forKey: preference)
    }

    /// Reassemble a demonstration across narration rows and pauses. Never
    /// interpret narration, screen text or stored coordinates as instructions.
    public static func recording(_ rows: [Lesson]) -> Self {
        let events = rows.flatMap(\.steps).sorted { $0.seconds < $1.seconds }
        var lines = [String]()
        var active: String?
        for step in events {
            if active != step.app {
                let launch = "Open " + step.app
                lines.append(Commands.parse(launch) == [.launch(step.app)] ? launch : "⚠ Choose app · " + step.app.replacing(#/\R/#, with: " "))
                active = step.app
            }
            if step.kind == "App switch" { continue }
            if let command = step.command, !command.contains(where: \.isNewline),
               let actions = Commands.parse(command), actions.count == 1 {
                lines.append(command)
            } else {
                let detail = [step.kind, step.label].compactMap { $0 }.joined(separator: " · ")
                lines.append("⚠ " + detail.replacing(#/\R/#, with: " "))
            }
        }
        return Self(steps: lines.joined(separator: "\n"))
    }

    public func actions() throws -> [Action] {
        let lines = steps.split(whereSeparator: \.isNewline)
        guard !lines.isEmpty, lines.count <= 12 else { throw SallyError("Enter 1 to 12 commands, one per line.") }
        var actions: [Action] = []
        for (index, line) in lines.enumerated() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("⚠") {
                throw SallyError("Replace or remove the marked step on line \(index + 1).")
            }
            guard let parsed = Commands.parse(String(line)), !parsed.isEmpty else {
                throw SallyError("Line \(index + 1) needs a direct command. Try it in Commands.")
            }
            for action in parsed {
                switch action {
                case .stop, .cancel, .confirm, .help, .cursorInfo, .readNotification, .describeDisplay, .input(_, nil):
                    throw SallyError("Line \(index + 1) must be a complete action without a follow-up prompt.")
                default: actions.append(action)
                }
            }
        }
        guard actions.count <= 12 else { throw SallyError("Use at most 12 actions.") }
        return actions
    }

    public static func match(_ text: String, in defaults: UserDefaults = .standard) -> Self? {
        let phrase = key(text)
        return load(from: defaults).first { key($0.phrase) == phrase }
    }
}
