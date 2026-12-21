import Foundation

/// Only a short, single browser request can be sent to the one-token classifier.
/// The action must also have independent support in the original words.
public struct BrowserRequest: Equatable, Sendable {
    public let phrase: String
    private let words: Set<String>
    private let navigation: Navigation?
    var requiresNavigationRouter: Bool { navigation != nil }

    private static let vocabulary = Set("""
    a the an this it here my me i i'd like want need let's let us can we get have could would you mind
    please for to in on of by at just now current browser page site website within one more new another
    fresh blank clean extra separate additional tab window open opening create creating make add pop bring
    give start show take see find bar toolbar box panel search ready text tool next following prior previous
    preceding right left switch jump advance move forward backwards backward ahead back over single before
    after immediately go up down further farther higher lower above below little bit slightly keep scrolling
    scroll some lines reload reloaded again refresh load
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    public init?(_ text: String) {
        guard text.utf8.count <= 128 else { return nil }
        let raw = text.lowercased().replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
        guard raw.wholeMatch(of: #/[a-z' ]+/#) != nil else { return nil }
        let tokens = raw.split(separator: " ").map(String.init)
        let words = Set(tokens)
        guard (2...13).contains(tokens.count) else { return nil }
        let phrase = tokens.joined(separator: " ")
        navigation = Navigation.match(phrase, words)
        if navigation == nil {
            guard words.isSubset(of: Self.vocabulary),
                  !words.isDisjoint(with: ["tab","window","reload","refresh","reloaded","load","find","search",
                                           "up","down","lower","higher","above","below"]),
                  phrase.contains(#/^(?:(?:can|could|would) (?:you|we|i) |please |i (?:want|need) |i'd like |let's |let (?:me|us) |(?:open|bring|give|create|make|pop|show|get|start|switch|take|jump|move|go|keep|scroll|reload|refresh|load|advance|add) |a (?:bit|little) )/#),
                  !phrase.contains(#/\bmove (?:the |my |this |current )+tab\b/#) else { return nil }
        }
        self.phrase = phrase
        self.words = words
    }

    public func verifiedAction(token: String) -> Action? {
        if let navigation { return token == navigation.rawValue ? .shortcut(navigation.keys) : nil }
        func any(_ terms: String...) -> Bool { !words.isDisjoint(with: terms) }
        let tab = words.contains("tab"), window = words.contains("window")
        let new = any("new","another","fresh","blank","extra","additional","separate","clean") ||
            phrase.contains("one more")
        let forward = any("next","following","right","ahead","forward","after")
        let back = any("left","prior","previous","preceding","before","backward","backwards","back")
        let refresh = any("refresh","reload","reloaded") || (any("load") && any("again"))
        let find = any("find") || (any("search") && any("within") && any("page"))
        let down = any("down","below","lower")
        let up = any("up","above","higher") && !any("bring","pop","open")
        guard [new,forward,back,refresh,find,down,up].filter({ $0 }).count == 1 else { return nil }
        switch token {
        case "1" where new && tab && !window: return .shortcut("command t")
        case "2" where new && window && !tab: return .shortcut("command n")
        case "3" where forward && tab && !window: return .shortcut("control tab")
        case "4" where back && tab && !window: return .shortcut("control shift tab")
        case "5" where refresh && !window: return .shortcut("command r")
        case "6" where down && canScroll: return .scroll("down")
        case "7" where up && canScroll: return .scroll("up")
        case "8" where find && !window: return .shortcut("command f")
        default: return nil
        }
    }

    private var canScroll: Bool {
        words.isDisjoint(with: ["tab","window","open","start","create","bar","box"]) &&
        !words.isDisjoint(with: ["scroll","scrolling","go","move","further","farther","bit","little","lower","higher","below","above"])
    }

    // A vote is actionable only when both the requested object and direction agree.
    // Keep tab switching, pagination, map zoom and copying URLs out of browser history/zoom.
    private enum Navigation: String {
        case address = "9", back = "A", forward = "B", larger = "C", smaller = "D"

        var keys: String {
            switch self {
            case .address: "command l"
            case .back: "command ["
            case .forward: "command ]"
            case .larger: "command ="
            case .smaller: "command -"
            }
        }

        private static let common = Set("""
        a the this here my me i i'd like want need let's let us can we get could would you mind please for
        to on in of by just now current browser one little bit step single
        """.split(whereSeparator: \.isWhitespace).map(String.init))

        static func match(_ phrase: String, _ words: Set<String>) -> Navigation? {
            func any(_ terms: String...) -> Bool { !words.isDisjoint(with: terms) }
            guard any("address","url","location","page","site","webpage","website","history","browser","zoom"),
                  phrase.contains(#/^(?:(?:can|could|would) (?:you|we|i)|please|i (?:want|need)|i'd like|let's|let (?:me|us)|select|highlight|focus|jump|open|put|place|edit|go|move|take|bring|navigate|return|zoom|enlarge|shrink|make|increase|decrease|reduce) /#)
            else { return nil }
            let terms = words.subtracting(common)
            if any("address","url","location") {
                guard terms.isSubset(of: ["address","url","location","bar","field","box","web","focus","select",
                                          "highlight","open","put","place","cursor","jump","go","take","bring","up","edit"]),
                      phrase.contains(#/\b(?:(?:address|url|location) (?:bar|field|box)|web address|current url)\b/#)
                else { return nil }
                return .address
            }
            if any("back","backward","backwards","previous","forward","forwards","ahead") {
                guard terms.isSubset(of: ["page","web","site","webpage","website","history","go","move","take","bring",
                                          "navigate","return","back","backward","backwards","previous","forward","forwards","ahead"]),
                      any("go","move","take","bring","navigate","return"),
                      any("page","webpage","site","website","history") ||
                        phrase.contains(#/\bin (?:the |my )?browser\b/#),
                      !any("ahead") || any("history") else { return nil }
                let back = any("back","backward","backwards","previous")
                let forward = any("forward","forwards","ahead")
                guard back != forward else { return nil }
                return back ? .back : .forward
            }
            guard terms.isSubset(of: ["page","web","site","webpage","website","zoom","out","more","make","bigger",
                                      "larger","smaller","enlarge","shrink","increase","decrease","reduce","slightly"]),
                  any("zoom","page","webpage","site","website") else { return nil }
            let larger = any("bigger","larger","enlarge") || (any("zoom") && any("in","more","increase"))
            let smaller = any("smaller","shrink") || (any("zoom") && any("out","decrease","reduce"))
            guard larger != smaller else { return nil }
            return larger ? .larger : .smaller
        }
    }
}
