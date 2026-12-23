import Foundation

/// Resolve relative words at execution time, before switching focus.
public struct DisplayReference: Sendable {
    public let display: WindowPlacement.Display
    public let subject: String
    public let label: String

    public init?(_ phrase: String) {
        guard let match = phrase.wholeMatch(of: #/(?i)(?:(.+?) (?:on |in |of )?)?(?:the |my )?(other|another|second|external|built[ -]in|macbook|laptop|left|right)(?:[ -]hand)? (?:monitor|display|screen)(?: please)?[?.!]?/#) else { return nil }
        let value = match.2.lowercased()
        display = WindowPlacement.Display(rawValue: value) ?? (["second","another"].contains(value) ? .other : .laptop)
        subject = String(match.1 ?? "")
        label = value + " display"
    }
}

extension Commands {
    static func displayActions(_ phrase: String, parseOne: (String) -> [Action]?) -> [Action]? {
        guard phrase.utf8.count <= 256 else { return nil }
        if phrase.wholeMatch(of: #/(?i)(?:where is |where['’]s |which (?:screen|display|monitor) is )[\w .'-]+[?]?/#) != nil {
            // Pointer questions belong to the cursor inspector in the single-action parser.
            if phrase.wholeMatch(of: #/(?i)where is (?:my |the )?(?:cursor|pointer|mouse)[?]?/#) != nil { return nil }
            return [.describeDisplay(phrase)]
        }
        guard phrase.contains(#/(?i)\b(?:monitor|display|screen)\b/#) else { return nil }
        var text = phrase
        if let prefix = phrase.wholeMatch(of: #/(?i)on ((?:the |my )?[\w -]+? (?:display|screen|monitor)),? (.+)/#),
           DisplayReference(String(prefix.1)) != nil {
            text = String(prefix.2) + " on " + prefix.1
        }
        guard let ref = DisplayReference(text), !ref.subject.isEmpty else { return nil }
        let subject = ref.subject
        if subject.contains(#/(?i)^(?:what(?:'s|’s| is| apps| windows| can| do)|describe|look at|is |can you see )/#) {
            return [.describeDisplay(text)]
        }
        if let m = subject.wholeMatch(of: #/(?i)(?:switch to|go to|focus(?: on)?|activate|bring up|show me)(?: (.+))?/#) {
            let name = String(m.1 ?? "").replacing(#/(?i)^the | window$/#, with: "")
            return [.focusWindow(name.isEmpty || name.lowercased() == "window" ? ref.label : name + " on " + ref.label)]
        }
        guard subject.contains(#/(?i)^(?:click|tap|scroll|pause|play|resume|go back|go forward|highlight|select|copy|refresh|reload|zoom|close this tab|open a new tab)\b/#) else { return nil }
        var command = subject
        var window = ref.label
        if !subject.contains(#/(?i)\b(?:link|article|story|paragraph)\b/#), let m = subject.wholeMatch(of: #/(?i)(.+?) in (?:the )?([\w .'-]+?)(?: window)?/#) {
            command = String(m.1)
            window = String(m.2) + " on " + ref.label
        }
        return scopedAction(command, window: window, parseOne: parseOne)
    }

    /// Only a currently visible app may disambiguate “in X” from a control caption.
    public static func namedWindow(_ input: String, apps: () -> [String]) -> [Action]? {
        guard input.utf8.count <= 256 else { return nil }
        let text = input.replacing(#/(?i)^(?:(?:can|would|could) you )?(?:please )?/#, with: "")
            .replacing(#/[.!?]$/#, with: "")
        let command: String
        let name: String
        if let m = text.wholeMatch(of: #/(?i)(.+) (?:in|on) ([\w .'-]{1,64})/#) {
            command = String(m.1)
            name = String(m.2)
        } else if let m = text.wholeMatch(of: #/(?i)in ([\w .'-]{1,64}?),? ((?:click|tap|scroll|pause|resume|play|go back|refresh) .+)/#) {
            command = String(m.2)
            name = String(m.1)
        } else { return nil }
        guard command.contains(#/(?i)^(?:click|tap|scroll|pause|resume|play|go back|go forward|highlight|refresh|reload)\b/#),
              !command.contains(#/(?i)\b(?:and|then|type|dictate)\b/#),
              let app = apps().first(where: {
                  $0.caseInsensitiveCompare(name) == .orderedSame ||
                  (name.lowercased() == "chrome" && $0 == "Google Chrome")
              }) else { return nil }
        return scopedAction(command, window: app, parseOne: parseSpeech)
    }

    private static func scopedAction(_ command: String, window: String, parseOne: (String) -> [Action]?) -> [Action]? {
        guard let parsed = parseOne(command), parsed.count == 1, let action = parsed.first else { return nil }
        switch action {
        case .desktop(.player): return [action]
        case .desktop(.track), .click, .scroll, .playback, .history, .selectParagraph, .copyParagraph, .selectText,
             .webLink, .sectionLink, .closeTab, .shortcut("command r"), .shortcut("command t"):
            return [.focusWindow(window), action]
        default: return nil
        }
    }
}
