import Foundation

/// Where the pointer was over the last few seconds, held in memory only while listening.
/// Times are host clock seconds, the clock that also stamps microphone audio.
public struct PointerTrail: Sendable {
    public static let interval: TimeInterval = 0.05
    /// Long enough for a sentence and its transcription.
    static let span: TimeInterval = 20
    private var samples = [(time: TimeInterval, point: CGPoint)]()

    public init() {}

    public mutating func add(_ point: CGPoint, at time: TimeInterval) {
        samples.append((time, point))
        if let old = samples.firstIndex(where: { time - $0.time <= Self.span }), old > 0 { samples.removeFirst(old) }
    }

    /// The closest sample, or nil if the pointer wasn't being followed at that moment.
    public func point(at time: TimeInterval) -> CGPoint? {
        guard let nearest = samples.min(by: { abs($0.time - time) < abs($1.time - time) }),
              abs(nearest.time - time) <= Self.interval * 5 else { return nil }
        return nearest.point
    }
}

/// A gesture aimed by pointing while speaking.
public enum Pointing: String, Sendable {
    case click = "Click", doubleClick = "Double click", rightClick = "Right click"
    case link = "Open the link", window = "Focus the window", drag = "Drag"

    var places: Int { self == .drag ? 2 : 1 }

    private static let thing = "(?: (?:one|button|icon|tab|item|thing|image|photo|picture|row|cell|card|file|folder|message|email|task|event))?"
    private static let spot = "(?:(?:right |just |over )?(?:here|hear))"
    private static let clicks = try! Regex<(Substring, Substring?)>("(?:(double|right|left|single)[ -])?(?:click|tap)(?: on)? (?:\(spot)|(?:this|that)\(thing)(?: \(spot))?)(?: please)?")
    private static let links = #/(?:click(?: on)?|tap(?: on)?|open|follow) (?:this|that)(?: (?:link|hyperlink|headline|article|story|page|one))?(?: (?:right |over )?(?:here|hear))?(?: please)?/#
    private static let files = #/open (?:this|that) (?:file|folder)(?: (?:right |over )?(?:here|hear))?(?: please)?/#
    private static let windows = #/(?:(?:focus(?: on)?|switch to|activate|go to) (?:this|that) window|bring (?:this|that) window (?:forward|to the front|up))(?: (?:here|hear))?(?: please)?/#
    private static let drags = try! Regex<Substring>("(?:drag|move) (?:this|that)\(thing) (?:over )?(?:(?:to|onto|into|on|in) )?(?:\(spot)|(?:this|that)\(thing))(?: please)?")

    static func parse(_ text: String) -> Action? {
        if let match = text.wholeMatch(of: clicks) {
            switch match.output.1 {
            case "double": return .point(.doubleClick)
            case "right": return .point(.rightClick)
            default: return .point(.click)
            }
        }
        if text.wholeMatch(of: files) != nil { return .point(.doubleClick) }
        if text.wholeMatch(of: links) != nil { return .point(.link) }
        if text.wholeMatch(of: windows) != nil { return .point(.window) }
        if text.wholeMatch(of: drags) != nil { return .point(.drag) }
        return nil
    }

    /// Give each gesture the position of its own word. Leave them unaimed when the words and the
    /// gestures don't line up, rather than guess which “this” was which.
    public static func aim(_ actions: [Action], at points: [CGPoint]) -> [Action] {
        let needed = actions.reduce(0) { if case .point(let gesture, _) = $1 { $0 + gesture.places } else { $0 } }
        var rest = points[...]
        // “Click this link here” points once and says so twice.
        if actions.count == 1, needed == 1, points.count > 1 { rest = points.suffix(1) }
        guard needed > 0, rest.count == needed else { return actions }
        return actions.map { action in
            guard case .point(let gesture, _) = action else { return action }
            defer { rest = rest.dropFirst(gesture.places) }
            return .point(gesture, at: Array(rest.prefix(gesture.places)))
        }
    }
}
