import Foundation

/// Spoken self-corrections, like “click the first… actually the second link”.
/// Rewrites a command, never typed or dictated text.
enum Correction: Equatable {
    case none
    /// The command the speaker settled on.
    case command(String)
    /// Clearly a correction, but not one the parser can finish. Leave it to the planner.
    case unclear

    // Apple's recognizer often omits punctuation, so a bare “actually” can also be part of a headline.
    private static let marker = #/(?i)([,.;:…–—-]*) *\b(?:(?:no|oh|sorry|wait|actually),? +)*(?:(i mean|i meant|or rather|scratch that|no,? wait|wait,? no|actually,? no|(?:no|actually),? make (?:that|it))|actually|no|sorry)\b([,….]*) */#
    private static let verbs = #/(?i)^(?:(.*\b(?:then|and),? +))?((?:right|double)[ -]click(?: on)?|click(?: on)?|tap(?: on)?|open(?: up)?|launch|go to|switch to|visit|navigate to|hover over|focus(?: on)?|select|highlight|copy|press|hit|scroll|close|turn|set|go|play|pause|resume)(?: +(.*))?$/#
    private static let search = #/(?i)\b(?:search|google|look up|find)\b/#
    private static let ordinal = #/(?i)\b(?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|last|top|bottom|\d{1,2}(?:st|nd|rd|th))\b/#
    private static let rankOnly = #/(?i)(?:the )?(first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|last|top|bottom|\d{1,2}(?:st|nd|rd|th))(?: (\w+))?/#
    // These words continue a sentence. A command never pauses on them or restarts with them.
    private static let joining = Set("is are was were be been am do does did to of by for in on at with and or that which who what why how when where if as than from not".split(separator: " ").map(String.init))
    private static let asking = Set("who what what's whats why how when where is are does do did can should will if".split(separator: " ").map(String.init))

    init(_ text: String, parse: (String) -> [Action]?) {
        self = Self.resolve(text, parse: parse, depth: 0)
    }

    private static func resolve(_ text: String, parse: (String) -> [Action]?, depth: Int) -> Correction {
        guard depth < 3, text.utf8.count <= 300, let mark = text.matches(of: marker).last else { return .none }
        var before = String(text[..<mark.range.lowerBound]).trimmingCharacters(in: .whitespaces)
        let repair = String(text[mark.range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?…"))
        let words = repair.lowercased().split(separator: " ").map(String.init)
        guard !before.isEmpty, let first = words.first, !joining.contains(first) else { return .none }
        // “The first, no, the second, actually the third link” settles on the last one.
        switch resolve(before, parse: parse, depth: depth + 1) {
        case .command(let earlier): before = earlier
        case .unclear: return .unclear
        case .none: break
        }
        // “The best deal, no contract” is a title. “Cancel, no, Save” is a correction.
        let negative = text[mark.range].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:…–—-")) == "no"
        let certain = mark.2 != nil || !mark.3.isEmpty || (!mark.1.isEmpty && !negative)
        guard let command = before.wholeMatch(of: verbs) else {
            // “New tab, actually new window”
            return parse(before) != nil && parse(repair) != nil ? .command(repair) : .none
        }
        let head = command.1.map(String.init) ?? "", verb = String(command.2)
        let object = (command.3.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
        let spoken = object.lowercased().split(separator: " ").map(String.init)
        if let last = spoken.last, joining.contains(last) { return .none }
        if !certain, let opening = spoken.first, asking.contains(opening) { return .none }

        let clicking = verb.lowercased().contains(#/click|tap/#)
        let restarts = repair.wholeMatch(of: verbs)?.2 != nil && words.count > 1
        if restarts || (!clicking && !object.isEmpty && parse(before) != nil), parse(repair) != nil {
            return .command(head + repair)
        }
        // A new request for the planner, not a replacement label.
        if words.count > 1, ["find", "show", "look", "get", "give", "tell", "compare", "describe"].contains(first) {
            return certain ? .unclear : .none
        }
        // A search query can contain any of these words. Only a complete new command replaces it.
        if before.contains(search) {
            guard words.first == "search", parse(repair) != nil, !before.contains(#/(?i)\bthen\b/#) else {
                return certain && words.first == "search" ? .unclear : .none
            }
            return .command(repair)
        }
        // Keep the rest of the request: “the first article in the sidebar, actually the third article”.
        if let rank = repair.wholeMatch(of: rankOnly), let old = object.matches(of: ordinal).last,
           rank.2 == nil || rank.2 == "one" || spoken.contains(words.last ?? "") {
            return .command(head + verb + " " + object.replacingCharacters(in: old.range, with: rank.1))
        }
        if words.count == 1, let last = spoken.last, isNumber(first), isNumber(last) {
            return .command(head + verb + " " + (spoken.dropLast() + [first]).joined(separator: " "))
        }
        let replaces = first == "the" &&
            (repair.contains(ordinal) || (spoken.first == "the" && spoken.count <= 4))
        guard !object.isEmpty || repair.contains(ordinal) else { return .none }
        guard certain || replaces || (["open", "launch", "switch to", "scroll", "press"].contains(verb.lowercased()) && spoken.count == 1 && words.count <= 2) else { return .none }
        let revised = verb + " " + repair
        return parse(revised) == nil ? .unclear : .command(head + revised)
    }

    private static func isNumber(_ word: String) -> Bool {
        Int(word) != nil || Commands.spokenNumbers[word] != nil
    }
}
