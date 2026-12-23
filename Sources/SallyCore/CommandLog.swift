import Foundation

/// How long one command took and how it ended. Never holds what was said, seen, typed or clicked.
public struct CommandRecord: Codable, Equatable, Sendable {
    public enum Route: String, Codable, Sendable { case direct, workflow, router, planner }
    public enum Outcome: String, Codable, Sendable { case done, failed, cancelled, asked }
    public enum Stage: String, Codable, Sendable { case understanding, review, acting }

    public var date: Date
    public var route: Route?
    /// The kind of the first action, such as “click”. Never its target or text.
    public var action: String?
    public var steps: Int
    public var outcome: Outcome
    /// Where the command was when it ended.
    public var stage: Stage
    public var spoken: Bool
    /// A control list was ready when speech ended.
    public var prepared: Bool
    /// Silence and transcription after the last word, in milliseconds.
    public var listening: Int?
    public var understanding: Int?
    public var acting: Int?
    /// From the last word, or from Return for typed commands, without time spent waiting for “confirm”.
    public var total: Int
}

public struct CommandTimer: Sendable {
    public typealias Instant = ContinuousClock.Instant
    private let date = Date()
    private let heard: Instant?
    private let start: Instant
    private var decided: Instant?
    private var waitedFirst = Duration.zero
    private var paused: Instant?
    private var waited = Duration.zero
    private var route: CommandRecord.Route?
    private var action: String?
    private var steps = 0
    public var prepared = false

    /// Heard is the last voiced audio. Leave it nil for typed or queued commands.
    public init(heard: Instant? = nil, start: Instant = .now) {
        self.heard = heard.flatMap { $0 <= start && start - $0 < .seconds(10) ? $0 : nil }
        self.start = start
    }

    public var undecided: Bool { decided == nil }

    /// Hand the command to another route, which then makes its own decision.
    public mutating func choose(_ route: CommandRecord.Route) {
        self.route = route
        decided = nil
        action = nil
        steps = 0
    }

    /// The first decision counts. Later planner steps are part of acting.
    public mutating func decide(_ route: CommandRecord.Route, _ actions: [Action], at now: Instant = .now) {
        guard undecided else { return }
        waitedFirst = waited + (paused.map { now - $0 } ?? .zero)
        self.route = route
        action = actions.first.map(Self.kind)
        steps = actions.count
        decided = now
    }

    public mutating func count(steps: Int) { self.steps = steps }
    public mutating func pause(at now: Instant = .now) { if paused == nil { paused = now } }
    public mutating func resume(at now: Instant = .now) {
        if let paused { waited += now - paused }
        paused = nil
    }

    public func finish(_ outcome: CommandRecord.Outcome, at end: Instant = .now) -> CommandRecord {
        let waiting = waited + (paused.map { end - $0 } ?? .zero)
        let active = end - start - waiting
        let understanding = decided.map { $0 - start - waitedFirst }
        return CommandRecord(date: date, route: route, action: action, steps: steps, outcome: outcome,
                             stage: paused != nil ? .review : decided == nil ? .understanding : .acting,
                             spoken: heard != nil, prepared: prepared,
                             listening: heard.map { Self.milliseconds(start - $0) },
                             understanding: understanding.map(Self.milliseconds),
                             acting: understanding.map { Self.milliseconds(active - $0) },
                             total: Self.milliseconds(active + (heard.map { start - $0 } ?? .zero)))
    }

    /// The case name alone. Associated values can hold private text.
    static func kind(_ action: Action) -> String {
        Mirror(reflecting: action).children.first?.label ?? String(describing: action)
    }

    private static func milliseconds(_ duration: Duration) -> Int {
        let parts = duration.components
        return max(0, Int(parts.seconds) * 1000 + Int(parts.attoseconds / 1_000_000_000_000_000))
    }
}

/// A small local file, one JSON record per line. The oldest half goes once it is full.
public actor CommandLog {
    public static let preference = "commandLog"
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Sally/commands.jsonl")
    }
    private let url: URL
    private let limit: Int

    public init(url: URL = CommandLog.defaultURL, limit: Int = 512 * 1024) {
        self.url = url
        self.limit = limit
    }

    public func append(_ record: CommandRecord) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        let files = FileManager.default
        // Never replace a history that exists but can't be read.
        var data = files.fileExists(atPath: url.path) ? try Data(contentsOf: url) : Data()
        if data.count > limit {
            let half = data.dropFirst(data.count / 2)
            data = half.firstIndex(of: 10).map { Data(half[half.index(after: $0)...]) } ?? Data()
        }
        if let last = data.last, last != 10 { data.append(10) }
        data.append(try encoder.encode(record))
        data.append(10)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public static func load(from url: URL = CommandLog.defaultURL) -> [CommandRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url) else { return [] }
        return data.split(separator: 10).compactMap { try? decoder.decode(CommandRecord.self, from: Data($0)) }
    }

    /// Counts and times by route. Times cover completed commands only.
    public static func summary(_ records: [CommandRecord]) -> String {
        guard !records.isEmpty else { return "No commands recorded yet." }
        func percentile(_ values: [Int], _ p: Double) -> String {
            guard !values.isEmpty else { return "–" }
            let sorted = values.sorted(), middle = sorted.count / 2
            if p == 0.5, sorted.count.isMultiple(of: 2) { return String(sorted[middle - 1] + (sorted[middle] - sorted[middle - 1]) / 2) }
            return String(sorted[Int((Double(sorted.count - 1) * p).rounded())])
        }
        func row(_ cells: [String]) -> String {
            zip(cells, [18, 8, 6, 8, 11, 7, 12, 12, 9]).map { $0.padding(toLength: $1, withPad: " ", startingAt: 0) }
                .joined(separator: " ").trimmingCharacters(in: .whitespaces)
        }
        var lines = [row(["Route", "Commands", "Done", "Failed", "Cancelled", "Asked", "Median ms", "Slowest 5%", "Prepared"])]
        let groups = Dictionary(grouping: records) { $0.route?.rawValue ?? "not understood" }
        for (name, items) in groups.sorted(by: { $0.key < $1.key }) + [("all", records)] {
            func count(_ outcome: CommandRecord.Outcome) -> String { String(items.filter { $0.outcome == outcome }.count) }
            let times = items.filter { $0.outcome == .done }.map(\.total)
            let named = items.filter { ["click", "fill", "focus"].contains($0.action ?? "") }
            let ready = named.isEmpty ? "–" : "\(named.filter(\.prepared).count)/\(named.count)"
            lines.append(row([name, String(items.count), count(.done), count(.failed), count(.cancelled), count(.asked),
                              percentile(times, 0.5), percentile(times, 0.95), ready]))
        }
        let failed = Dictionary(grouping: records.filter { $0.outcome == .failed }) { $0.stage.rawValue + " · " + ($0.action ?? "no action") }
        if !failed.isEmpty {
            lines += ["", "Failures by stage"] + failed.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.map { "  \($0.value.count)  \($0.key)" }
        }
        return lines.joined(separator: "\n")
    }
}
