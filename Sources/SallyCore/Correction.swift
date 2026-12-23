import Foundation

/// Spoken self-corrections, like “click the first… actually the second link”.
/// Rewrites a command, never typed or dictated text.
enum Correction: Equatable {
    case none
    /// The command the speaker settled on.
    case command(String)
    /// Clearly a correction, but not one the parser can finish. Leave it to the planner.
    case unclear

    // The recognizer usually omits punctuation, so these words can also be part of a title.
    // Without punctuation the replacement must look like the thing it replaces.
    private static let marker = #/(?i)([,.;:…–—-]*) *\b(?:(?:no|oh|sorry|wait|actually),? +)*(?:(i mean|i meant|or rather|scratch that|no,? wait|wait,? no|actually,? no|(?:no|actually),? make (?:that|it))|actually|no|sorry)\b([,….]*) */#
    private static let verbs = #/(?i)^(?:(.*\b(?:then|and),? +))?((?:right|double)[ -]click(?: on)?|click(?: on)?|tap(?: on)?|open(?: up)?|launch|go to|switch to|visit|navigate to|hover over|focus(?: on)?|select|highlight|copy|press|hit|scroll|close|turn|set|go|play|pause|resume)(?: +(.*))?$/#
    private static let laterStep = #/(?i)^(.*?)(,? (?:and )?then .*)$/#
    private static let literal = #/(?i)\b(?:type|dictate|write|enter|fill|say|called|labelled|labeled)\b/#
    private static let search = #/(?i)\b(?:search|google|look up|find)\b/#
    private static let filler = #/(?i)(?:^(?:u[hm]+|er+m?|ah) +| +(?:u[hm]+|er+m?|ah)$)/#
    private static let ordinal = #/(?i)\b(?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|last|top|bottom|\d{1,2}(?:st|nd|rd|th))\b/#
    private static let rankOnly = #/(?i)(?:the )?(first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|last|top|bottom|\d{1,2}(?:st|nd|rd|th))(?: (\w+))?/#
    private static func words(_ list: String) -> Set<String> { Set(list.split(separator: " ").map(String.init)) }
    // These words continue a sentence. A command never pauses on them or restarts with them.
    private static let joining = words("is are was were be been am do does did to of by for in on at with and or that which who what why how when where if as than from not it this about")
    private static let asking = words("who what what's whats why how when where is are does do did can should will if")
    private static let controls = words("button link tab icon menu option checkbox box field article story headline result post paragraph image video row")
    private static let apps = words("safari chrome finder mail notes calendar messages slack spotify music photos reminders terminal settings edge brave firefox arc zoom teams notion figma word excel")

    init(_ text: String, parse: (String) -> [Action]?) {
        self = Self.resolve(text, parse: parse, depth: 0)
    }

    private static func resolve(_ text: String, parse: (String) -> [Action]?, depth: Int) -> Correction {
        guard depth < 3, text.utf8.count <= 300, let mark = text.matches(of: marker).last else { return .none }
        var before = String(text[..<mark.range.lowerBound]).trimmingCharacters(in: .whitespaces).replacing(filler, with: "")
        var repair = String(text[mark.range.upperBound...]), rest = ""
        if let steps = repair.wholeMatch(of: laterStep) { (repair, rest) = (String(steps.1), String(steps.2)) }
        repair = repair.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?…")).replacing(filler, with: "")
        let words = repair.lowercased().split(separator: " ").map(String.init)
        guard !before.isEmpty, !before.contains(literal), !repair.contains(literal) else { return .none }
        let said = text[mark.range].lowercased().split { !$0.isLetter }.joined(separator: " ")
        guard let first = words.first else {
            // “Click Send, wait, no” and “click Send, scratch that” take the command back.
            guard ["scratch that", "wait no"].contains(where: said.hasSuffix), rest.isEmpty, !before.contains(search),
                  let command = before.wholeMatch(of: verbs), let object = command.3?.lowercased(),
                  !["the", "a", "an"].contains(object) else { return .none }
            // “Click Yes, wait, No” names the other button.
            let answers = ["yes", "ok", "okay"].contains(object) && said.hasSuffix("wait no")
            return .command(answers ? before.dropLast(object.count) + "No" : "cancel")
        }

        // “Cancel, no, Save” is a correction. “The best deal, no contract” is a title.
        let negative = text[mark.range].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:…–—-")) == "no"
        let punctuated = !mark.3.isEmpty || (!mark.1.isEmpty && !negative)
        let strong = mark.2 != nil || ["wait no", "no wait", "actually no"].contains(where: said.contains)
        // Stop is also a button: “click Play, no, Stop”.
        let retractions = ["don't", "don’t", "do not", "nothing"] + (before.contains(#/(?i)\b(?:click|tap|press|hit)\b/#) ? [] : ["stop"])
        if strong || punctuated, retractions.contains(repair.lowercased()) { return .command("cancel") }
        guard !joining.contains(first) else { return .none }

        // “The first, no, the second, actually the third link” settles on the last one.
        switch resolve(before, parse: parse, depth: depth + 1) {
        case .command(let earlier): before = earlier
        case .unclear: return .unclear
        case .none: break
        }
        guard let command = before.wholeMatch(of: verbs) else {
            // “New tab, actually new window”
            return parse(before) != nil && parse(repair) != nil ? .command(repair + rest) : .none
        }
        let head = command.1.map(String.init) ?? "", verb = String(command.2)
        let object = (command.3.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
        let spoken = object.lowercased().split(separator: " ").map(String.init)
        let content = spoken.filter { !["the", "a", "an"].contains($0) }
        if let last = spoken.last, joining.contains(last) { return .none }
        if !punctuated, !strong, let opening = spoken.first, asking.contains(opening) { return .none }

        let clicking = verb.lowercased().contains(#/click|tap/#)
        let restarts = repair.wholeMatch(of: verbs)?.2 != nil && words.count > 1
        if restarts || (!clicking && !object.isEmpty && parse(before) != nil), parse(repair) != nil {
            return .command(head + repair + rest)
        }
        // A new request for the planner, not a replacement label.
        if words.count > 1, ["find", "show", "look", "get", "give", "tell", "compare", "describe"].contains(first) {
            return punctuated ? .unclear : .none
        }
        // A search query can contain any of these words. Only a complete new search replaces it.
        // A step after “then” is no longer part of the query.
        if head.contains(search), !head.contains(#/(?i)\bthen,? +$/#) {
            guard first == "search", parse(repair) != nil else { return .none }
            return .command(repair + rest)
        }
        // Keep the rest of the request: “the first article in the sidebar, actually the third article”.
        // “The first link in the second section, actually the third section” changes the section.
        let ranks = object.matches(of: ordinal)
        if let rank = repair.wholeMatch(of: rankOnly), let old = ranks.first(where: { match in
               rank.2.map { object[match.range.upperBound...].lowercased().hasPrefix(" " + $0.lowercased()) } ?? false
           }) ?? ranks.first,
           rank.2 == nil || rank.2 == "one" || spoken.contains(words.last ?? "") {
            return .command(head + verb + " " + object.replacingCharacters(in: old.range, with: rank.1) + rest)
        }
        if words.count == 1, let last = spoken.last, isNumber(first), isNumber(last) {
            return .command(head + verb + " " + (spoken.dropLast() + [first]).joined(separator: " ") + rest)
        }
        let control = controls.contains(words.last ?? "")
        let ranked = repair.contains(ordinal) && (object.contains(ordinal) || (content.isEmpty && control))
        guard ranked || !content.isEmpty else { return .none }
        let alike: Bool
        switch verb.lowercased() {
        case "scroll", "press": alike = content.count == 1 && words.count <= 2
        case "open", "launch", "switch to":
            alike = content.count == 1 && words.count <= 2 && (apps.contains(words.last ?? "") || (!negative && apps.contains(content[0])))
        default: alike = first == "the" && spoken.first == "the" && content.count <= 3 && control
        }
        // “The post I mean business” names a post. Nothing has been chosen yet to correct.
        let unnamed = content.count == 1 && controls.contains(content[0]) && !control
        guard ranked || punctuated || alike || (strong && !unnamed && content.count <= 3 && words.count <= 3) else { return .none }
        let revised = verb + " " + repair
        return parse(revised) == nil ? .unclear : .command(head + revised + rest)
    }

    private static func isNumber(_ word: String) -> Bool {
        Int(word) != nil || Commands.spokenNumbers[word] != nil
    }
}
