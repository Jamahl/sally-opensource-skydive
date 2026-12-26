import Foundation

extension Commands {
    // Reuse compiled patterns between utterances, including in the planner.
    private enum Phrase {
        static let prefix = #/(?i)^(?:(?:can|could|would) you )?(?:please )?/#
        // Strip only lead-ins preceding a command verb. Never rewrite its payload.
        static let leadIn = #/(?i)^(?:(?:hey|okay|ok),? +)?(?:(?:can|could|would) you (?:mind )?)?(?:please )?(?:just |go ahead and )?(?=click|tap|press|open|close|scroll|go |pause|play|resume|switch|refresh|turn|set |search|highlight|select|type|write|enter|dictate|fill|put |copy|paste|don['’]t|do not|not )/#
        static let browserBoundary = #/(?i)^((?:open|launch|switch to) (?:(?:google )?chrome|safari|edge|brave)|(?:open )?(?:a )?new tab) +(?=(?:go to|navigate to|visit|click|scroll|open|search for) )/#
        static let browserSequence = #/(?i)(?:open|launch|switch to) ((?:google )?chrome|safari|edge)(?:[,.;]? (?:and )?(?:then )?)(?:open |create |make )?(?:a )?new (tab|window)[.!?]?/#
        static let browserAction = #/(?i)(?:(?:open(?: up)?|create|make|start|give me) )?(?:a |another |one more )?(?:new )?(?:browser )?(tab|window)(?: (?:in|on) ((?:google )?chrome|safari|edge))?(?: please)?[.!?]?/#
        static let writingPrefix = #/(?i)^(?:i (?:want|need)(?: you)? to |i(?:'|’)d like (?:you )?to )(?=(?:type|enter|write|insert|put|fill|dictate) )/#
        static let boxFirst = #/(?i)(?:in|into) (?:the |this |that )?(?:input box|input field|text ?box|text field|field),? (?:type|enter|write|insert|put)[:,]? (.+)/#
        static let startDictation = #/(?i)(?:start dictat(?:ion|ing)|dictate|(?:type|write|enter|insert|put)(?: +(?:this|this text|something|some text|the following|a message|a few sentences))?(?: +(?:in|into|inside) +(?:(?:the|this|that|my|current|focused) +)?(?:input(?: +(?:box|field))?|text ?(?:box|field|area)|box|field|here))?|i (?:want|need) (?:some )?text (?:entered|typed|written) (?:in|into) (?:the |this )?(?:input box|text box|field))[.!?]?/#
        static let profile = #/(?i)(?:type|enter|put|insert|write|fill(?: in)?|use) my (full name|name|first name|last name|surname|e-?mail(?: address)?|user ?name|phone(?: number)?)(?: (?:here|(?:in|into) (?:the |this |that )?(input box|text box|input field|text field|field|box|name|full name|first name|last name|email|username|phone|search)(?: field| box)?))?(?: please)?[.!?]?/#
        static let playback = #/(?i)(?:hit |press )?(play|resume|unpause|pause)(?: (?:the |this |that |my )?(?:video|movie|show|episode|stream|playback|music|audio|player|podcast|it|this|that))?(?: please)?[.!?]?/#
        static let history = #/(?:(?:go|navigate|move|take me|head) )?(back|forward)(?: (?:one|a) (?:page|screen|step|level))?(?: (?:in|on) (?:the |this )?(?:app|window|browser))?/#
        static let genericValue = #/(?i)(?:type|put|enter|write|insert) +(.+?) +(?:in|into|inside) +(?:(?:the|this|that|my|current|focused) +)?(?:input(?: +(?:box|field))?|text ?(?:box|field|area)|box|field)(?: +please)?[.!?]?/#
        static let fieldFirst = #/(?i)(?:type|put|enter|write|insert|fill(?: in)?) +(?=(?:this|the|that|my|current|focused|in|into|inside|input|text ?(?:box|field|area)|search|user ?name|e-?mail|first name|last name|city|notes|phone)\b)(?:(?:this|the following|this text) +)?(?:(?:in|into|inside) +)?(?:(?:the|this|that|my|current|focused) +)?(?:(search|user ?name|e-?mail|first name|last name|city|notes|phone|message) +)?(?:input(?: +(?:box|field))?|text ?(?:box|field|area)|box|field|bar)(?:[,:]? +(?:with +)?(.+)|[.!?:]?)?/#
        static let destination = #/(?i)(?:type|put|enter|write) (.+?) (?:in|into) (?:the |my )?(search|user ?name|e-?mail|first name|last name|city|notes|phone)(?: (?:box|bar|field|input))?[.!?]?/#
        static let inputFocus = #/(?i)(?:click(?: on| in)?|focus(?: on)?|go to) (?:the |my )?(search|user ?name|e-?mail) (?:box|bar|field|input)[.!?]?/#
        static let search = #/(?i)search(?: the web| online)? for +(.+)/#
        // Keep terms like “copy and paste” and “if then else” together.
        static let searchChain = #/(?i)[,.]? +(?:(?:and +)?then,? +(?=(?:please +)?(?:click|tap|open|launch|visit|go|scroll|search|switch|close|select|copy|highlight|play|pause)\b)|and +(?=(?:click|tap) (?:on )?(?:the )?(?:first|second|third|last|\d+)\b))/#
        static let searchReturn = #/(?i)[,.]? +(?:and (?:then )?|then )(?:press|hit) (?:enter|return)[.!?]?$/#
        static let dictation = #/(?i)(?:type(?: +in)?|dictate) +(.+)/#
        static let enterText = #/(?i)enter +(.+)/#
        static let chain = #/(?i)(?:[,.]? +(?:and +)?then(?:,? +|$)|(?:[,.] +(?:and +)?| +and +)(?=(?:please +)?(?:open|launch|switch to|visit|navigate to|browse to|go to|new tab|next tab|previous tab|close (?:this |the )?(?:current )?tab|scroll|click|tap|press|type|dictate|fill|focus|enter|set|turn|mute|unmute|volume|search for|refresh|go back|next field|previous field|play|pause|resume|cut|copy|paste|highlight|select|undo|redo|bold|italicize|underline)\b))/#
        static let selection = #/(?i)(?:high ?light|select)(?: +(.+?))?(?: +please)?/#
        static let overlay = #/(?:close|dismiss|collapse|minimi[sz]e|hide|remove|clear|get rid of|make) (?:the |this |that )?((?:(?:top|bottom) )?(?:(?:cookies?(?: consent)?|consent|privacy|appeal|donation|fundraising|support|subscription|newsletter|sign[ -]?up|ad|advertising|promo(?:tional)?|website|web ?page) )?(?:banner|pop[ -]?up|overlay|modal|prompt|notice|dialog(?: box)?)(?: (?:on|at|from) (?:the |this )?(?:top|bottom|page|screen)(?: of (?:the |this )?(?:page|screen))?)?)(?: go away| out of the way)?(?: please)?/#
        static let addressSelection = #/(?:select|highlight|focus(?: on)?) (?:the |this |current )?(?:address bar|web address|url bar|browser address bar)(?: for me)?(?: please)?/#
        static let negativeCommand = #/(?i)^(?:(?:can|could|would) you )?(?:please )?(?:don['’]t|do not|not|no need to) (?:open|search|close|scroll|switch|reload|refresh|click|hover|double[ -]click|right[ -]click|drag|rename|create|move|go|press|tap|delete|send|submit|copy|cut|paste|select|highlight|visit|navigate)\b/#
        static let retractable = #/(?i)^(?:(?:can|could|would) (?:you|i|we) )?(?:please )?(?:open|search|close|create|get|scroll|switch|move|refresh|reload|go|click|press|tap|delete|send|submit|copy|cut|paste|select|highlight|visit|navigate|give|i need|i want)\b/#
        static let retraction = #/(?i)\b(?:actually[,.]? (?:don['’]t|do not|cancel that|stop)|no[,]? wait|never ?mind|cancel that)[.!?]*$/#
        static let literal = #/(?i)\b(?:type|dictate|write|enter|fill|say|called|labelled|labeled)\b/#
        static let paragraph = #/(copy|highlight|high light|select) (?:the |that )?(?:(first|opening|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|top|bottom|last|\d{1,2}(?:st|nd|rd|th)?) )?(?:(visible|main) )?paragraph(?: of text)?(?: (?:at|near|on|from) (?:the )?(top|bottom))?(?: (?:of|on|from|in) (?:the |this )?(web ?page|page|screen|(?:news )?article|story|website))?(?: to (?:my |the )?clipboard)?(?: please)?/#
        static let clipboard = #/(?i)(copy|cut|paste)(?: (?:it|that|this|here|selection|(?:the |this |that )?(?:selected |highlighted )?text|(?:the |this |that |my )selection|from (?:the |my )?clipboard|what i copied|into (?:the |this )?(?:input box|field)))?(?: please)?/#
        static let menu = #/(?i)(?:choose|click(?: on)?|select|run) (.+?) (?:from|in|under) (?:the )?(.+?) menu/#
        // “Set a reminder to …” asks for something new. It doesn't name a field that is already there.
        static let fill = #/(?i)(?:fill(?: in)?|set) (?!(?:me |up )?an? )(?:the )?(.+?)(?: field)? (?:with|to) (.+)/#
        static let sentenceEnd = #/[.!?]$/#
        static let put = #/(?i)(?:put|enter) (.+?) (?:in|into) (?:the )?(.+?) field/#
        static let launch = #/(?i)(?:open|launch|switch to|visit|go to) (.+)/#
        static let dot = #/(?i) dot /#
        static let appName = #/[\p{L}\p{N}][\p{L}\p{N} +&'’_-]{0,79}/#
        static let focus = #/(?i)focus (?:on )?(?:the )?(.+?)(?: field)?/#
        static let scroll = #/scroll (?:(?:the |this )?(?:page|browser|web ?page) )?(up|down|left|right)(?: (?:on|in) (?:this |the )?(?:page|browser|web ?page))?(?: please)?/#
        static let cursorLink = #/(?:click(?: on)?|open|follow|select|tap(?: on)?) (?:the |this |that )?(?:link|hyperlink|headline|article) (?:under(?:neath)? (?:the |my )?(?:mouse |mouse's )?(?:cursor|pointer|mouse)|(?:at |where )(?:the |my )?(?:mouse )?(?:cursor|pointer|mouse)(?: is(?: hovering| pointing)?(?: at| over)?)?|(?:that )?(?:i am|i'm|i’m) (?:hovering (?:over|on)|pointing (?:at|to)))(?: please)?/#
        static let pointer = #/(?:(double|right|left|single)[ -])?click(?: (?:the |my )?mouse| (?:on )?(?:right |exactly )?(?:where|at|(?:(?:what|whatever)(?: is|'s|’s) )?under|wherever) (?:the |my |your )?(?:mouse )?(?:pointer|cursor|mouse)(?: is(?: (?:right )?now| pointing(?: at)?| hovering)?)?| (?:on )?(?:where|what) (?:i am|i'm|i’m) (?:pointing|hovering)(?: at)?)?(?: please)?/#
        static let drag = #/drag (.+?) to (.+)/#
        static let grid = #/(zoom|move|click|right click|double click) (?:to |on )?(?:cell )?(.+)/#
        static let ordinal = #/(?i)(?:click(?: on)?|open|follow|select|go to|tap(?: on)?) (?:the )?(?:(main|visible|page) )?([a-z]+|[0-9]+(?:st|nd|rd|th)?) (?:(main|visible|page) )?(?:link|headline|story|article|result)(?: (?:on (?:this|the) page|please))?/#
        static let numbered = #/(?i)(?:click(?: on)?|open|follow|select|go to|tap(?: on)?) (?:the )?(?:(main|visible|page) )?(?:link|headline|story|article|result) (?:number |#)?([a-z]+|[0-9]+)/#
        static let section = #/((?:click|open|follow|select|go to|tap) .+?) (?:in|inside|within|from|on|under|below|beneath|underneath) (?:the )?(?:section (?:called |named )?)?([\p{L}\d][\p{L}\d '&’.-]{0,75}?)(?: section| column| list)?(?: please)?/#
        static let click = #/(?i)(?:click|tap) (?:on )?(?:the )?(?:(?:button|link|tab|icon|menu item) (?:called|labelled|labeled|that says|for) )?(.+?)(?: button| link| tab| icon)?(?: please)?/#
        static let namedButton = #/(?i)(?:press|hit) (?:the )?(.+?) button(?: please)?/#
        static let windowFocus = #/(?i)(?:focus(?: on)?|switch to|bring up|activate|go to) (?:the )?(.+?) window(?: please)?/#
        static let windowSide = #/(?i)(?:focus(?: on)?|switch to|activate|go to|bring up) (?:the )?window (?:(?:that(?: is|['’]s) )?on (?:the )?(left|right)|(?:that(?: is|['’]s) )?(?:under(?:neath)?|at|on|below) (?:the |my )?(?:mouse )?(cursor|curser|mouse|pointer)|(?:where )?(?:the |my )(?:mouse )?(?:cursor|curser|mouse|pointer) is(?: (?:on|over|at))?|(?:that )?(?:i am|i['’]m) (?:pointing (?:at|to)|hovering over))(?: please)?/#
        static let inWindow = #/(?i)(.+?) (?:in|inside|on) (?:the )?(.+?) window/#
        static let onSide = #/(?i)(.+?) (?:in|inside|on) (?:the )?window (?:on (?:the )?(left|right)|under (?:the |my )?(cursor|mouse|pointer))/#
        static let relativeReply = #/(?i)(?:no,? )?(?:i (?:meant|mean) )?(?:the )?(one (?:directly |right |just |immediately )?(?:above|below|underneath|under|over|(?:to the )?(?:left|right) of) (?:that|it|this|that one|the last one|the previous one|the one (?:i|you) (?:clicked|selected)|(?:my |the )?(?:mouse|pointer|cursor)))(?: please)?/#
        static let press = #/(?i)(?:press|hit) (.+)/#
        static let email = #/(?i)\be[- ]?mail\b/#
        static let at = #/(?i) at /#
        static let hyphen = #/(?i) (?:dash|hyphen) /#
        static let underscore = #/(?i) underscore /#
        static let plus = #/(?i) plus /#
        static let period = #/\.$/#
    }

    /// Empty means a standalone wake phrase. Nil means the phrase has no optional prefix.
    public static func afterWake(_ text: String) -> String? {
        guard let wake = text.prefixMatch(of: #/(?i)^hey[, ]+sally\b[,.!?: ]*/#) else { return nil }
        return String(text[wake.range.upperBound...])
    }

    // Capture the whole message before correction and command splitting.
    private static func telegramDraft(_ text: String, spoken: Bool) -> Action? {
        guard text.rangeOfCharacter(from: .controlCharacters) == nil,
              let m = text.wholeMatch(of: #/(?i)(?:(?:can|could|would) you )?(?:please )?(write|type|draft|right)(?: a message)? (?:in|into|on) (?:the )?telegram(?: (?:input(?: box| field)?|message (?:box|field)|text box))?[:,]? +(.+)/#),
              spoken || m.1.lowercased() != "right" else { return nil }
        var body = String(m.2).trimmingCharacters(in: .whitespaces)
        if let quoted = body.wholeMatch(of: #/["“](.+)["”][.!?]?/#) {
            body = String(quoted.1)
        }
        guard !body.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return .telegramDraft(body)
    }

    static func playlistFollowUp(_ line: String) -> Action? {
        guard !line.contains(Phrase.chain), !line.contains(Phrase.retraction),
              let title = DesktopTask.playlistName(line, inSpotify: true) else { return nil }
        return .desktop(.spotifyPlaylist(title))
    }

    // Speech repairs apply only to command slots, never to typed input or free dictation.
    public static func parseSpeech(_ raw: String) -> [Action]? {
        guard raw.utf8.count <= 4096 else { return nil }
        let text: String
        if let prefix = raw.prefixMatch(of: Phrase.leadIn), !prefix.range.isEmpty {
            text = String(raw[prefix.range.upperBound...])
        } else { text = raw }
        if let draft = telegramDraft(text, spoken: true) { return [draft] }
        // A spoken retraction belongs to the entire request. Never inspect the
        // payload of a typing, dictation or field command for these words.
        if text.utf8.count <= 4096,
           text.contains(Phrase.negativeCommand) ||
            (text.contains(Phrase.retractable) && text.contains(Phrase.retraction) && !text.contains(Phrase.literal)) {
            return [.cancel]
        }
        // These complete navigation utterances can otherwise parse as an app
        // launch. Keep literal dictation, typed commands and other URLs intact.
        if text.utf8.count <= 200,
           text.wholeMatch(of: #/(?i)(?:(?:can|could|would) you )?(?:please )?(?:open (?:touch me|tetch meme)|(?:go to|visit|navigate to|open) take meme(?:\.com| dot com))(?: please)?[.?!]?/#) != nil {
            return navigation("open Techmeme").map { [$0] }
        }
        switch Correction(text, parse: { parse($0, spoken: true) }) {
        case .command(let settled): return parse(settled, spoken: true)
        case .unclear: return nil
        case .none: break
        }
        if let direct = parse(text, spoken: true) { return direct }
        guard text.utf8.count <= 4096,
              text.contains(#/(?i)^(?:(?:can|could|would) you )?(?:please )?(?:open (?:google )?chrome|open safari|go to |navigate to |visit )/#)
        else { return nil }
        let corrected = text.replacing(#/(?i)\b((?:go to|navigate to|visit) )touch me(?=(?:\.com| dot com)?(?:[.?!]?$|,? (?:and )?then ))/#,
                                       with: { String($0.1) + "Techmeme" })
        guard corrected != text, let actions = parse(corrected), actions.allSatisfy({ action in
            switch action {
            case .launch, .visit, .webLink, .sectionLink, .scroll: return true
            default: return false
            }
        }) else { return nil }
        return actions
    }

    /// Parse a complete utterance or defer the whole request to the planner.
    /// "Type" stays literal unless it explicitly names a destination. "Dictate" is always literal.
    public static func parse(_ text: String) -> [Action]? {
        parse(text, spoken: false)
    }

    private static func parse(_ text: String, spoken: Bool) -> [Action]? {
        guard text.utf8.count <= 4096, text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let phrase = text.trimmingCharacters(in: .whitespaces)
            .replacing(Phrase.prefix, with: "").replacing(Phrase.writingPrefix, with: "")
        if let draft = telegramDraft(phrase, spoken: spoken) { return [draft] }
        if let scoped = displayActions(phrase, parseOne: { parse($0, spoken: spoken) }) { return scoped }
        if let edit = AddressEdit(phrase, spoken: spoken) { return [.editAddress(edit)] }
        if let tab = existingChromeTab(phrase) { return [tab] }
        if let exact = common[phrase.replacing(Phrase.sentenceEnd, with: "").lowercased()] { return [exact] }
        var remaining = phrase
        if phrase.wholeMatch(of: Phrase.startDictation) != nil { return [.input(field: nil, value: nil)] }
        if let match = phrase.wholeMatch(of: Phrase.browserSequence) {
            if match.2.lowercased() == "window" { return [.desktop(.browserWindow(String(match.1)))] }
            return [.launch(String(match.1)), .shortcut("command t")]
        }
        if let match = phrase.wholeMatch(of: Phrase.browserAction),
           phrase.lowercased().contains(" ") && !phrase.lowercased().hasPrefix("tab ") {
            let key = Action.shortcut(match.1.lowercased() == "tab" ? "command t" : "command n")
            if let browser = match.2 {
                if key == .shortcut("command n") { return [.desktop(.browserWindow(String(browser)))] }
                return [.launch(String(browser)), key]
            }
            return [key]
        }
        var actions = [Action]()
        while actions.count < 12 {
            let line = remaining.replacing(Phrase.prefix, with: "")
                .replacing(#/(?i)^in finder, +/#, with: "in Finder ")
                .replacing(Phrase.browserBoundary, with: { String($0.1) + " then " })
            if spoken, let literal = line.wholeMatch(of: #/(?i)type (?:the words|the phrase|the text)[:,]? (.+)/#) {
                return actions + [.type(String(literal.1))]
            }
            // With the destination first, the remaining prose is literal even across "then".
            if let match = line.wholeMatch(of: Phrase.boxFirst) {
                return actions + [.input(field: nil, value: String(match.1))]
            }
            if let match = line.wholeMatch(of: Phrase.fieldFirst) {
                if let value = match.2 {
                    if let field = match.1 { return actions + [fill(field, value)] }
                    return actions + [.input(field: nil, value: String(value))]
                }
                return actions.isEmpty ? [.input(field: match.1.map(String.init), value: nil)] : nil
            }
            if line.contains(#/(?i)^(?:find|scroll (?:down )?to) and click /#), let goal = adaptiveGoal(line) {
                return actions + [goal]
            }
            let searching = line.wholeMatch(of: Phrase.search) != nil
            let separator = line.firstMatch(of: searching ? Phrase.searchChain : Phrase.chain)
            let head = String(line[..<(separator?.range.lowerBound ?? line.endIndex)])
            let action: Action
            let cleaned = head.replacing(Phrase.sentenceEnd, with: "")
            if let song = cleaned.wholeMatch(of: #/(?i)(?:play|start|put on) (?:the )?([a-z]+|\d+(?:st|nd|rd|th)?) (?:song|track)(?: (?:in|from|on|of) (?:this |the |that |my |current )?(?:spotify )?(?:playlist|album|list))?(?: on spotify)?(?: please)?/#),
               let rank = linkPosition(song.1) {
                action = .desktop(.track(rank))
            } else if let song = cleaned.wholeMatch(of: #/(?i)play (?:song|track) (?:number )?([a-z]+|\d+)(?: (?:in|on|from) (?:this |the )?playlist)?/#),
                      let rank = linkPosition(song.1) {
                action = .desktop(.track(rank))
            } else if let task = DesktopTask.parse(cleaned, inSpotify: actions.last?.opensSpotify == true) {
                action = .desktop(task)
            } else if let site = additionalSite(cleaned) {
                action = site
            } else if requiresObjectLookup(cleaned) {
                return nil
            } else if let edit = TextReplacement(cleaned) {
                action = .replaceText(edit)
            } else if let special = specialTarget(cleaned) {
                action = special
            } else if let effect = linkEffect(cleaned.lowercased()) {
                action = effect
            } else if let match = head.wholeMatch(of: Phrase.search) {
                let query = String(match.1).replacing(Phrase.searchReturn, with: "")
                let terms = (spoken ? query.replacing(Phrase.sentenceEnd, with: "") : query)
                    .trimmingCharacters(in: .whitespaces)
                guard !terms.isEmpty else { return nil }
                action = .search(terms)
            } else if let goal = adaptiveGoal(head) {
                if case .form = goal, separator != nil { return nil }
                action = goal
            } else if let match = head.wholeMatch(of: Phrase.profile) {
                let key: ProfileKey
                switch match.1.lowercased() {
                case "name", "full name": key = .name
                case "first name": key = .first
                case "last name", "surname": key = .last
                case "username", "user name": key = .username
                case "phone", "phone number": key = .phone
                default: key = .email
                }
                let destination = match.2?.lowercased()
                let generic = ["input box", "text box", "input field", "text field", "box", "field"]
                action = .personal(key, field: destination.flatMap { generic.contains($0) ? nil : $0 })
            } else if let match = head.wholeMatch(of: Phrase.genericValue) {
                action = .input(field: nil, value: String(match.1))
            } else if let match = head.wholeMatch(of: Phrase.destination) {
                action = fill(match.2, match.1)
            } else if let match = line.wholeMatch(of: Phrase.genericValue) {
                return actions + [.input(field: nil, value: String(match.1))]
            } else if let match = line.wholeMatch(of: Phrase.destination) {
                return actions + [fill(match.2, match.1)]
            } else if let literal = line.wholeMatch(of: Phrase.dictation) {
                // Free dictation owns the rest, even if it contains command words.
                return actions + [.type(String(literal.1))]
            } else if let parsed = single(head, spoken: spoken) {
                if case .click(let caption) = parsed, let pair = windowClick(caption) {
                    guard actions.count <= 10 else { return nil }
                    if let window = pair.window { actions.append(.focusWindow(window)) }
                    action = .click(pair.control)
                } else { action = parsed }
            } else if let literal = line.wholeMatch(of: Phrase.enterText) {
                // Named fields, saved details and Return take precedence.
                return actions + [.type(String(literal.1))]
            } else { return nil }
            switch action {
            case .stop, .confirm, .cancel, .pressPrompt, .help, .cursorInfo, .describeDisplay, .readNotification, .input(_, nil):
                return actions.isEmpty && separator == nil ? [action] : nil
            default:
                actions.append(action)
            }
            guard let separator else { return actions }
            remaining = String(line[separator.range.upperBound...])
        }
        return nil
    }

    private static let common: [String: Action] = [
        "stop": .stop, "stop listening": .stop, "cancel": .cancel, "confirm": .confirm,
        "help": .help, "show commands": .help, "show grid": .grid("show"), "hide grid": .grid("hide"),
        "next field": .shortcut("tab"), "previous field": .shortcut("shift tab"),
        "switch to the next tab": .shortcut("control tab"), "switch to the previous tab": .shortcut("control shift tab"),
        "go back to the previous tab": .shortcut("control shift tab"),
        "go to the next tab": .shortcut("control tab"), "go to the previous tab": .shortcut("control shift tab"),
        "go to the address bar": .shortcut("command l"), "focus address bar": .shortcut("command l"),
        "reload page": .shortcut("command r"), "refresh the page": .shortcut("command r"),
        "close this tab": .closeTab, "close the tab": .closeTab,
        "next tab": .shortcut("control tab"), "previous tab": .shortcut("control shift tab"),
        "new tab": .shortcut("command t"), "open new tab": .shortcut("command t"),
        "open a new tab": .shortcut("command t"), "open up a new tab": .shortcut("command t"),
        "address bar": .shortcut("command l"),
        "close tab": .closeTab, "reopen tab": .shortcut("command shift t"),
        "new window": .shortcut("command n"), "open new window": .shortcut("command n"),
        "open a new window": .shortcut("command n"),
        "go back": .history(forward: false), "go forward": .history(forward: true),
        "refresh": .shortcut("command r"), "reload": .shortcut("command r"),
        "zoom in": .shortcut("command ="), "zoom out": .shortcut("command -"),
        "select all": .shortcut("command a"), "undo": .shortcut("command z"),
        "redo": .shortcut("command shift z"), "copy": .shortcut("command c"),
        "cut": .shortcut("command x"), "paste": .shortcut("command v"), "save": .shortcut("command s"),
        "undo that": .shortcut("command z"), "redo that": .shortcut("command shift z"),
        "paste and match style": .shortcut("command option shift v"), "paste as plain text": .shortcut("command option shift v"),
        "paste without formatting": .shortcut("command option shift v"),
        "bold": .shortcut("command b"), "bold it": .shortcut("command b"), "make it bold": .shortcut("command b"),
        "italicize": .shortcut("command i"), "italicize it": .shortcut("command i"),
        "underline": .shortcut("command u"), "underline it": .shortcut("command u"),
        "find": .shortcut("command f"), "find next": .shortcut("command g"), "find previous": .shortcut("command shift g"),
        "new document": .shortcut("command n"), "save as": .shortcut("command shift s"), "print": .shortcut("command p"),
        "delete selection": .shortcut("delete"), "delete the selection": .shortcut("delete"), "backspace": .shortcut("delete"),
        "delete previous word": .shortcut("option delete"), "delete last word": .shortcut("option delete"),
        "start of line": .shortcut("command left"), "end of line": .shortcut("command right"),
        "start of document": .shortcut("command up"), "end of document": .shortcut("command down"),
        "minimize window": .shortcut("command m"), "hide app": .shortcut("command h"),
        "toggle full screen": .shortcut("command control f"), "quit app": .shortcut("command q"),
        "take a screenshot": .shortcut("command shift 3"), "show spotlight": .shortcut("command space"),
        "focus the address bar": .shortcut("command l"), "open spotlight": .shortcut("command space"),
        "switch apps": .shortcut("command tab"), "switch to the previous app": .shortcut("command tab"),
        "take a screen shot": .shortcut("command shift 3"),
        "tab": .shortcut("tab"), "enter": .shortcut("return"), "escape": .shortcut("escape")
    ]

    /// A search that could belong to the site in front, or to one opened just before it.
    public static func mayMeanThisSite(_ actions: [Action], said text: String) -> Bool {
        guard !text.contains(#/(?i)\bsearch (?:the web|online) for\b/#),
              let index = actions.firstIndex(where: { if case .search = $0 { true } else { false } }) else { return false }
        guard index > 0 else { return actions.count == 1 }
        return actions[..<index].contains {
            switch $0 {
            case .visit, .newTabVisit, .browserVisit, .chromeTab: true
            default: false
            }
        }
    }

    public static func requiresFillOnly(_ text: String) -> Bool {
        text.contains(#/(?i)\b(?:stop before (?:submi|send)|without (?:submi|send)|do(?:n't|n’t| not) (?:submi|send))/#) &&
        !text.contains(#/(?i)^(?:please )?(?:type|dictate|write) /#)
    }

    public static func isFillOnly(_ actions: [Action]?) -> Bool {
        guard let actions, case .form = actions.last else { return false }
        return actions.dropLast().allSatisfy {
            switch $0 {
            case .visit, .browserVisit, .newTabVisit, .launch: true
            default: false
            }
        }
    }

    private static func adaptiveGoal(_ input: String) -> Action? {
        let text = input.lowercased().replacing(Phrase.sentenceEnd, with: "")
        if text.wholeMatch(of: #/(?:(?:press|hit) )?(?:enter|return)(?: key)? (?:on|in|inside) (?:the |this |that |my |current |focused )?(?:input box|input field|text ?box|text field|field|input)(?: please)?/#) != nil {
            return .fieldReturn
        }
        if let match = text.wholeMatch(of: #/(?:find and click(?: on)?|scroll (?:down )?to and click) (?:the )?(.+?)(?: button| link)?/#) {
            return .findClick(String(match.1))
        }
        if let match = text.wholeMatch(of: #/(check|uncheck) (?:the )?([\p{L}\d][\p{L}\d '-]{0,72}?) (?:checkbox|check box|switch)/#) {
            return .setControl(String(match.2), match.1 == "check")
        }
        guard text.hasPrefix("fill ") || text.hasPrefix("enter my ") || text.hasPrefix("use my ") else { return nil }
        let goal = text.replacing(#/,? (?:and |but )?(?:stop before (?:submitting|submission|you submit)|without submitting|do(?:n't|n’t| not) submit)(?: it| the form)?$/#, with: "")
        if goal.wholeMatch(of: #/fill(?: out| in)? (?:the |this |that )?(?:registration |signup |sign up )?form(?: (?:using|with) my (?:saved )?(?:details|info|information|profile))?/#) != nil ||
           goal.wholeMatch(of: #/(?:enter|fill(?: in)?|use) my (?:saved )?(?:details|information|profile)/#) != nil { return .form([]) }
        guard let match = goal.wholeMatch(of: #/(?:enter|use|fill(?: out| in)?(?: (?:the |this )?(?:registration )?form with)?) my (.+)/#) else { return nil }
        let parts = match.1.split(separator: #/,? and (?:my )?|, (?:my )?/#)
        guard parts.count > 1 || goal != text || goal.contains("form with") else { return nil }
        var keys = [ProfileKey]()
        for part in parts {
            guard let key = ProfileKey.field(String(part)), !keys.contains(key) else { return nil }
            keys.append(key)
        }
        return .form(keys)
    }

    private static func windowClick(_ caption: String) -> (window: String?, control: String)? {
        if let match = caption.wholeMatch(of: Phrase.onSide) {
            return (match.2.map(String.init) ?? "under the cursor", String(match.1))
        }
        if let match = caption.wholeMatch(of: Phrase.inWindow) {
            let name = String(match.2)
            return (["this", "current", "active", "front"].contains(name.lowercased()) ? nil : name, String(match.1))
        }
        return nil
    }

    private static func single(_ input: String, spoken: Bool) -> Action? {
        if let match = input.wholeMatch(of: Phrase.inputFocus) { return .focus(String(match.1)) }
        let line = input.replacing(Phrase.sentenceEnd, with: "")
        let lower = line.lowercased()
        if let match = line.wholeMatch(of: Phrase.relativeReply) { return .click(String(match.1)) }
        if let gesture = Pointing.parse(lower) { return gesture }
        if let match = line.wholeMatch(of: Phrase.windowSide) { return .focusWindow(match.1.map(String.init) ?? "under the cursor") }
        if let match = line.wholeMatch(of: Phrase.windowFocus), !["new", "a new"].contains(match.1.lowercased()) {
            return .focusWindow(String(match.1))
        }
        // An unqualified banner in a browser can be part of the webpage.
        // A named system sender still belongs to Notification Center.
        let scope = pageScope(lower)
        if let overlay = (scope?.command ?? lower).wholeMatch(of: Phrase.overlay),
           !lower.hasPrefix("make ") || lower.contains(" go away") {
            let surface = String(overlay.1).replacing(#/pop[ -]up/#, with: "popup")
            return .dismissOverlay(surface + (scope.map { " on " + $0.site } ?? ""))
        }
        if let action = desktopAction(lower) { return action }
        if let action = followUpShortcut(lower, spoken: spoken) ?? conversationalShortcut(lower) { return action }
        if let system = systemAction(lower) { return system }
        if lower.hasPrefix("set volume to ") { return nil }
        if let match = input.wholeMatch(of: Phrase.fill) {
            return fill(match.1, match.2)
        }
        if lower.wholeMatch(of: #/(?:what am i (?:pointing at|hovering over)|what(?: is|'s|’s) under (?:my |the )?(?:cursor|pointer|mouse)|where is (?:my |the )?(?:cursor|pointer|mouse))/#) != nil { return .cursorInfo }
        if lower.wholeMatch(of: Phrase.cursorLink) != nil { return .cursorLink }
        if let match = lower.wholeMatch(of: #/(cancel|close|dismiss) (?:this |the |that )?(?:pop[ -]?up|dialog(?: box)?|sheet|modal)(?: please)?/#) {
            return .click(String(match.1) + " in the dialog")
        }
        if let match = line.wholeMatch(of: #/(?i)(?:choose|select|click(?: on)?|tap(?: on)?) (?:the )?(.+? (?:in|from|on) (?:the )?(?:open menu|drop[ -]?down(?: menu)?|suggestions|suggestion list|autocomplete)|(?:first|second|third|fourth|fifth|last|[1-9](?:st|nd|rd|th)?) suggestion)(?: please)?/#) {
            return .click(String(match.1))
        }
        if let match = line.wholeMatch(of: Phrase.menu) {
            if ["top", "navigation", "main", "top navigation"].contains(match.2.lowercased()) {
                return .click(String(match.1))
            }
            return .menu(String(match.2), String(match.1))
        }
        if let match = line.wholeMatch(of: Phrase.namedButton) { return .click(String(match.1)) }
        if let match = lower.wholeMatch(of: #/(?:click(?: on)?|tap(?: on)?|open|select) (?:the |that |a )?(?:(link|button) (?:in|inside|within|at) )?(?:the )?grid (?:cell |square )?(?:number |#)?([a-z0-9 -]+?)(?: please)?/#) {
            guard let number = cell(match.2) else { return nil }
            return .grid("\(match.1 ?? "click") \(number)")
        }
        if let match = line.wholeMatch(of: #/(?i)(?:click(?: on)?|tap(?: on)?|open|select) (?:the |that |this |a )?((?:tweet|post|article|story|headline) (?:by|from|written by) .+?)(?: please)?/#) {
            return .click(String(match.1))
        }
        if let link = rankedLink(lower) { return link }
        if lower.contains(#/ in (?:a |the )?(?:new|background|another) (?:tab|window)(?: please)?$/#) { return nil }
        if lower.wholeMatch(of: Phrase.addressSelection) != nil { return .shortcut("command l") }
        if let match = line.wholeMatch(of: Phrase.selection) {
            let target = String(match.1 ?? "this word")
            if target.wholeMatch(of: #/(?i)(?:all(?: (?:the |this |of the )?text)?|everything|the whole (?:document|thing))/#) != nil {
                return .shortcut("command a")
            }
            if target.wholeMatch(of: #/(?i)(?:some text|text|this|that|this text|the text|that text)/#) != nil {
                return .selectText("this word")
            }
            return .selectText(target)
        }
        if let match = line.wholeMatch(of: Phrase.put) {
            return fill(match.2, match.1)
        }
        if let action = common[lower] { return action }
        if let site = navigation(line) { return site }
        if let match = line.wholeMatch(of: Phrase.launch) {
            let target = String(match.1)
            guard !lower.hasPrefix("visit "), !lower.hasPrefix("go to "),
                  target.wholeMatch(of: Phrase.appName) != nil,
                  !target.lowercased().contains(" and ") else { return nil }
            return .launch(target)
        }
        if let match = line.wholeMatch(of: Phrase.focus) {
            return .focus(String(match.1))
        }
        if let match = lower.wholeMatch(of: Phrase.pointer) {
            switch match.1 {
            case "double": return .pointer("double click")
            case "right": return .pointer("right click")
            default: return .pointer("click")
            }
        }
        if let match = lower.wholeMatch(of: Phrase.drag),
           let from = cell(match.1), let to = cell(match.2), from != to {
            return .grid("drag \(from) to \(to)")
        }
        if let match = lower.wholeMatch(of: Phrase.grid) {
            if let number = cell(match.2) { return .grid("\(match.1) \(number)") }
            if match.2.allSatisfy(\.isNumber) { return nil }
        }
        if let match = lower.wholeMatch(of: #/(?:click|tap|press) (?:on )?(?:the |that |this )?([a-z]+ (?:icon|button)(?: (?:on |at )?(?:the )?(?:left|right|top|bottom))?)(?: please)?/#),
           ControlColour(String(match.1)) != nil { return .click(String(match.1)) }
        if let match = line.wholeMatch(of: Phrase.click) {
            return .click(String(match.1))
        }
        if let match = input.wholeMatch(of: Phrase.press) {
            let keys = String(match.1)
            return (normalizeShortcut(keys) ?? normalizeShortcut(keys.replacing(Phrase.sentenceEnd, with: ""))).map(Action.shortcut)
        }
        if lower.contains(" ") || lower.contains("+"), let keys = normalizeShortcut(lower), keys.contains(" ") {
            return .shortcut(keys)
        }
        return nil
    }

    // Only accept the shorter wording for fixed commands. Named controls and literal
    // text still use the original input, and “confirm too” cannot approve a pending action.
    private static func followUpShortcut(_ text: String, spoken: Bool) -> Action? {
        let base = text.replacing(#/^(?:and (?:also )?|also,? )(?:please )?/#, with: "")
            .replacing(#/(?:,? (?:too|as well|for me|please)){1,3}$/#, with: "")
        if spoken {
            // “Tab too” can sound like “tab two”. Require an explicit target to
            // distinguish the current tab from numbered requests like “close tab two”.
            if let match = base.wholeMatch(of: #/((?:close (?:this (?:browser )?|(?:the |my )?(?:current|active) )|open (?:a )?new |reopen (?:the )?(?:last |previous )?closed )tab),? (?:to|two|2)/#) {
                let command = String(match.1)
                return common[command] ?? conversationalShortcut(command)
            }
            if base.wholeMatch(of: #/reopen (?:the )?(?:last |previous )?closed tattoo/#) != nil {
                return common["reopen tab"]
            }
        }
        guard base != text else { return nil }
        if case .shortcut(let keys) = common[base], keys != "return" { return .shortcut(keys) }
        if let match = base.wholeMatch(of: Phrase.browserAction), match.2 == nil, base.contains("new ") {
            return .shortcut(match.1 == "tab" ? "command t" : "command n")
        }
        return conversationalShortcut(base)
    }

    private static func conversationalShortcut(_ text: String) -> Action? {
        if let match = text.wholeMatch(of: Phrase.history) { return .history(forward: match.1 == "forward") }
        if let match = text.wholeMatch(of: #/(?:go|take me|return) to (?:the )?(previous|next) screen/#) {
            return .history(forward: match.1 == "next")
        }
        // Resolve these before the generic "switch to APP" and "open APP" patterns.
        if let match = text.wholeMatch(of: #/switch to (?:my |the )?(next|previous) (?:browser )?tab/#) {
            return .shortcut(match.1 == "next" ? "control tab" : "control shift tab")
        }
        if let match = text.wholeMatch(of: #/(?:switch|go) to (?:the )?(?:browser )?tab (?:right )?(before|after) (?:this(?: one| tab)?|the current (?:one|tab))/#) {
            return .shortcut(match.1 == "after" ? "control tab" : "control shift tab")
        }
        if text.wholeMatch(of: #/open (?:up )?(?:the )?find (?:bar|box|toolbar|on this page)/#) != nil {
            return .shortcut("command f")
        }
        if let match = text.wholeMatch(of: Phrase.playback) { return .playback(playing: match.1 != "pause") }
        if let match = text.wholeMatch(of: Phrase.scroll) { return .scroll(String(match.1)) }
        if let match = text.wholeMatch(of: Phrase.paragraph) {
            let position = match.2 == "opening" ? "first" : match.2 ?? match.4 ?? "first"
            guard let index = ["bottom", "last"].contains(position) ? -1 : linkPosition(position) else { return nil }
            if match.1 == "copy" { return .copyParagraph(index) }
            let page = match.3 != nil || match.5 != nil
            if match.2 != nil || match.4 != nil || page { return .selectParagraph(index, page: page) }
        }
        if let match = text.wholeMatch(of: Phrase.clipboard) { return common[String(match.1)] }
        if text.wholeMatch(of: #/close (?:this |the |my )?(?:current |active )?window/#) != nil { return .closeWindow }
        if text.wholeMatch(of: #/close (?:this |that |the |my )?(?:current |active |browser )?tab/#) != nil { return .closeTab }
        if text.wholeMatch(of: #/reopen (?:the )?(?:last |previous )?(?:closed )?tab/#) != nil { return .shortcut("command shift t") }
        if text.wholeMatch(of: #/(?:refresh|reload) (?:this |the )?(?:page|tab|website)/#) != nil { return .shortcut("command r") }
        if text.wholeMatch(of: #/minimi[sz]e (?:this |the |my )?(?:current |active )?window/#) != nil { return .shortcut("command m") }
        if text.wholeMatch(of: #/hide (?:this |the )?(?:current |active )?(?:app|application)/#) != nil { return .shortcut("command h") }
        if text.wholeMatch(of: #/copy (?:it|that|this|the selection|the selected text) to (?:my |the )?clipboard/#) != nil { return .shortcut("command c") }
        if text.wholeMatch(of: #/paste (?:it|that|this) (?:right )?here/#) != nil { return .shortcut("command v") }
        if text.wholeMatch(of: #/undo (?:the |my )?last (?:action|change|edit)/#) != nil { return .shortcut("command z") }
        if text.wholeMatch(of: #/save (?:this |the )?(?:document|file)/#) != nil { return .shortcut("command s") }
        if text.wholeMatch(of: #/print (?:this |the )?(?:document|page|file)/#) != nil { return .shortcut("command p") }
        if let match = text.wholeMatch(of: #/(?:scroll|go|jump) (?:up |down )?to (?:the )?(top|bottom)(?: of (?:the |this )?(?:page|document|website))?/#) {
            return .shortcut(match.1 == "top" ? "command up" : "command down")
        }
        return nil
    }

    private static func rankedLink(_ lower: String) -> Action? {
        if let match = lower.wholeMatch(of: Phrase.ordinal),
           let position = linkPosition(match.2) {
            return .webLink(position, order: linkOrder(match.1 ?? match.3))
        }
        if let match = lower.wholeMatch(of: Phrase.numbered),
           let position = linkPosition(match.2) {
            return .webLink(position, order: linkOrder(match.1))
        }
        // An opening mode is not a section name. Defer the whole request.
        if lower.contains(#/ in (?:a |the )?(?:new|background|another) (?:tab|window)(?: please)?$/#) { return nil }
        if let scope = lower.wholeMatch(of: Phrase.section),
           let ordinal = scope.1.wholeMatch(of: Phrase.ordinal)?.2 ?? scope.1.wholeMatch(of: Phrase.numbered)?.2,
           let position = linkPosition(ordinal) {
            return .sectionLink(position, String(scope.2))
        }
        return nil
    }

    private static func linkEffect(_ text: String) -> Action? {
        let effect: LinkEffect
        let request: String
        if let m = text.wholeMatch(of: #/((?:open|click(?: on)?|follow) .+?) in (?:a |the )?(?:new )?(background|new|another) tab(?: please)?/#) {
            effect = m.2 == "background" ? .background : .newTab
            request = String(m.1)
        } else if let m = text.wholeMatch(of: #/(right[ -]?click(?: on)?|hover over|command[ -]?click(?: on)?|copy(?: the (?:address|url) (?:of|for))?) (.+?)(?:['’]s)?(?: address| url)?(?: please)?/#) {
            if m.1.hasPrefix("copy") {
                guard m.1 != "copy" || text.contains(" address") || text.contains(" url") || m.2.contains(#/\blink\b/#) else { return nil }
                effect = .copy
            } else if m.1.hasPrefix("right") { effect = .context }
            else if m.1.hasPrefix("hover") { effect = .hover }
            else { effect = .background }
            request = "click " + m.2
        } else { return nil }
        switch rankedLink(request) {
        case .webLink(let index, let order): return .linkEffect(effect, index, order, nil)
        case .sectionLink(let index, let section): return .linkEffect(effect, index, .main, section)
        default: return nil
        }
    }

    private static func linkOrder(_ qualifier: Substring?) -> LinkOrder {
        qualifier.flatMap { LinkOrder(rawValue: $0.lowercased()) } ?? .main
    }

    private static func linkPosition(_ word: Substring) -> Int? {
        if word.lowercased() == "top" { return 1 }
        let names = ["first","second","third","fourth","fifth","sixth","seventh","eighth","ninth","tenth",
                     "eleventh","twelfth","thirteenth","fourteenth","fifteenth","sixteenth","seventeenth",
                     "eighteenth","nineteenth","twentieth"]
        if let index = names.firstIndex(of: word.lowercased()) { return index + 1 }
        // Story ranks can continue on later pages beyond the 36 pointer grid cells.
        let digits = word.prefix(while: { $0.isNumber })
        if let rank = Int(digits) { return (1...9999).contains(rank) ? rank : nil }
        return cell(Substring(word.lowercased()))
    }

    static let spokenNumbers: [String: Int] = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .spellOut
        var numbers = [String: Int]()
        for index in 0...100 {
            if let name = formatter.string(from: index as NSNumber) {
                numbers[name.replacingOccurrences(of: "-", with: " ")] = index
            }
        }
        return numbers
    }()

    private static func cell(_ input: Substring) -> Int? {
        if let value = Int(input) { return (1...36).contains(value) ? value : nil }
        guard let n = spokenNumbers[input.replacingOccurrences(of: "-", with: " ")], (1...36).contains(n) else { return nil }
        return n
    }

    private static func fill(_ field: Substring, _ value: Substring) -> Action {
        let name = String(field).replacing(#/(?i)^(search|user ?name|e-?mail) (?:box|bar|input)$/#, with: { String($0.1) })
        if ["this", "the following", "this text"].contains(value.lowercased()) {
            return .input(field: name, value: nil)
        }
        return .fill(name, formattedInput(String(value), field: name))
    }

    public static func formattedInput(_ value: String, field name: String) -> String {
        var text = value
        if name.contains(Phrase.email) || name.lowercased().replacingOccurrences(of: " ", with: "") == "username" {
            text = text.replacing(Phrase.at, with: "@")
                .replacing(Phrase.dot, with: ".")
                .replacing(Phrase.hyphen, with: "-")
                .replacing(Phrase.underscore, with: "_")
                .replacing(Phrase.plus, with: "+")
                .replacing(Phrase.period, with: "")
        }
        return text
    }
}

private extension Action {
    var opensSpotify: Bool {
        switch self {
        case .launch(let name), .focusWindow(let name): name.lowercased() == "spotify"
        case .desktop(.spotifyPlaylist): true
        default: false
        }
    }
}
