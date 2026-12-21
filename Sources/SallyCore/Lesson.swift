import Foundation

/// Timings are relative to the start of the recording. Coordinates use macOS
/// global display points. A suggested command is never an instruction to run.
public struct Lesson: Identifiable, Codable, Sendable {
    public struct Step: Codable, Sendable {
        public let seconds: Double
        public let app: String
        public let kind: String
        public let label: String?
        public let point: CGPoint?
        public let command: String?
        public init(seconds: Double, app: String, kind: String, label: String? = nil,
                    point: CGPoint? = nil, command: String? = nil) {
            self.seconds = seconds
            self.app = app
            self.kind = kind
            self.label = label
            self.point = point
            self.command = command
        }
    }

    public let id: UUID
    public let seconds: Double
    public let app: String
    public let preview: String
    public let heard: String
    public var intention: String
    public var steps: [Step]
    public var commands: String
    public var screenshot: String?
    public var microphone: String?

    public init(seconds: Double, app: String, preview: String = "", heard: String = "", steps: [Step] = []) {
        id = UUID()
        self.seconds = seconds
        self.app = app
        self.preview = preview
        self.heard = heard
        intention = heard
        self.steps = steps
        commands = ""
    }

    public var workflow: VoiceWorkflow { VoiceWorkflow(phrase: intention, steps: commands) }

    public static func assemble(_ speech: [Lesson], events: [Step]) -> [Lesson] {
        var rows = speech
        var index = 0
        var unpaired = [Lesson]()
        for step in events {
            while index + 1 < speech.count && speech[index + 1].seconds <= step.seconds + 0.6 { index += 1 }
            guard !speech.isEmpty, step.seconds >= speech[index].seconds - 0.6,
                  step.seconds - speech[index].seconds <= 12 else {
                unpaired.append(Lesson(seconds: step.seconds, app: step.app, steps: [step]))
                continue
            }
            rows[index].steps.append(step)
        }
        return (rows + unpaired).sorted { $0.seconds < $1.seconds }.map { row in
            var item = row
            let actions = row.steps.filter { $0.kind != "App switch" }
            let commands = actions.compactMap(\.command)
            if !commands.isEmpty && commands.count == actions.count && commands.count <= 12 {
                item.commands = commands.joined(separator: "\n")
            }
            return item
        }
    }

    public static func save(_ rows: [Lesson], assets: [String: Data], in root: URL) throws -> URL {
        guard !rows.isEmpty else { throw SallyError("Keep at least one example.") }
        let fm = FileManager.default
        let folder = root.appendingPathComponent("Lesson-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            for key in Set(rows.flatMap { [$0.screenshot, $0.microphone].compactMap { $0 } }) {
                guard key.wholeMatch(of: #/[0-9A-Fa-f-]+\.(jpg|wav)/#) != nil, let data = assets[key] else {
                    throw SallyError("Missing attachment. Remove it before saving.")
                }
                try data.write(to: folder.appendingPathComponent(key), options: .atomic)
            }
            try encoder.encode(rows).write(to: folder.appendingPathComponent("examples.json"), options: .atomic)
            return folder
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }
}
