import Foundation

/// What the speaker called something on screen, in any app. “The Alicia Park article” names no
/// control. It is matched against everything visible that could identify one: its label, the text
/// beside it and where it leads. Only an item already on screen can be chosen.
public struct ScreenReference: Equatable, Sendable {
    public struct Item: Sendable {
        /// The control's own label.
        public var name: String
        /// Text in the same card or row, such as a byline or sender.
        public var nearby: String
        /// Words from the link's address.
        public var address: String
        /// A headline, message or row rather than a short button caption.
        public var titled: Bool

        public init(_ name: String, nearby: String = "", address: String = "", titled: Bool = false) {
            self.name = name
            self.nearby = nearby
            self.address = address
            self.titled = titled
        }
    }

    /// The words that identify the item, without “open”, “the” or “article”.
    let words: [String]
    /// The speaker asked for a piece of content, not a button.
    let content: Bool
    /// “… on Techmeme” can name a place. The caller checks it against open windows.
    public let place: String?
    /// The reference as spoken, for a model that understands descriptions.
    public let phrase: String

    private static let kinds: Set<String> = ["article", "story", "headline", "post", "tweet", "video", "result", "email", "thread",
        "message", "chat", "conversation", "episode", "song", "playlist", "document", "note"]
    private static let filler: Set<String> = kinds.union(["the", "a", "an", "that", "this", "my", "please", "one", "thing", "item", "entry", "row",
        "link", "button", "tab", "icon", "page", "section", "option", "card", "file", "photo", "picture", "image", "channel",
        "called", "named", "titled", "labelled", "labeled", "says", "saying", "about", "by", "from", "with", "of", "on", "in",
        "at", "to", "for", "and", "is", "it", "up", "written", "where", "which"])

    public init?(_ input: String) {
        guard input.utf8.count <= 200,
              let m = input.wholeMatch(of: #/(?i)(?:hey[, ]+sally[, ]+)?(?:(?:can|could|would|will) you )?(?:please )?(?:click(?: on)?|tap(?: on)?|open(?: up)?|go to|take me to|show(?: me)?|bring up|pull up|select|choose|view|read|play|find and click(?: on)?) (.+?)(?:,? please)?[.!?]*/#)
        else { return nil }
        self.init(phrase: String(m.1))
    }

    public init?(phrase: String) {
        // Several steps, corrections, positions and new windows belong to other commands.
        guard !phrase.contains(#/(?i)\b(?:then|or|except|instead|actually|never|cancel|not|don['’]t|without|first|second|third|fourth|fifth|last|next|previous|above|below|(?:new|another|background) (?:tab|window))\b/#) else { return nil }
        let place = phrase.firstMatch(of: #/(?i)^.+ (?:on|in|at) (?:the )?([\p{L}\p{N}][\p{L}\p{N} .&'’-]{1,40})$/#).map { String($0.1) }
        self.init(phrase, place: place)
    }

    private init?(_ phrase: String, place: String?) {
        let spoken = Self.tokens(phrase)
        words = spoken.filter { !Self.filler.contains($0) }
        guard !words.isEmpty else { return nil }
        content = spoken.contains(where: Self.kinds.contains)
        self.place = place
        self.phrase = phrase
    }

    /// A button by its exact caption. “Cancel” and “Not now” are captions here, not corrections.
    public init(button: String) {
        words = Self.tokens(button)
        content = false
        place = nil
        phrase = button
    }

    /// Which words appear in the text, allowing for how speech is transcribed.
    static func found(_ words: [String], in text: String) -> [Bool] {
        let field = Field(text, weight: 1)
        return words.indices.map { field.match(words, $0) > 0 }
    }

    /// Drop a place once a window has matched it, so it isn't also required on the item.
    public var withoutPlace: Self? {
        guard place != nil, let cut = phrase.firstMatch(of: #/(?i)^(.+) (?:on|in|at) .+$/#) else { return nil }
        return Self(String(cut.1), place: nil)
    }

    public static func tokens(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// The best matches in screen order. More than one means they are equally good.
    public func matches(_ items: [Item]) -> [Int] {
        let fields = items.map { [Field($0.name, weight: 1), Field($0.nearby, weight: 0.86), Field($0.address, weight: 0.84)] }
        let found = fields.map { field in words.indices.map { word in field.map { $0.match(words, word) }.max() ?? 0 } }
        // A word that appears everywhere says little about which item was meant.
        let weights = words.indices.map { word in
            log(1 + Double(items.count + 1) / Double(1 + found.count { $0[word] > 0 }))
        }
        let total = weights.reduce(0, +)
        let scores = items.indices.map { index -> Double in
            var score = zip(found[index], weights).reduce(0) { $0 + $1.0 * $1.1 } / total
            // “Settings” is the Settings button before it is a headline that mentions settings.
            score += 0.1 * Double(found[index].count { $0 >= 0.99 }) / Double(max(1, fields[index][0].count))
            if content && !items[index].titled { score -= 0.3 }
            return score
        }
        guard let best = scores.max(), best >= 0.7 else { return [] }
        // Equal matches stay in the order they appear on screen.
        return items.indices.filter { best - scores[$0] < 0.05 }
    }

    /// Which of several equal matches to use. Opening the first story, chat or row is easy to undo, and it often only
    /// shares its name with its own “More options” button. Pressing one of several plain buttons may not be.
    public func first(of matches: [Int], in items: [Item]) -> Int? {
        matches.count == 1 ? matches[0] : matches.first { items[$0].titled }
    }

    /// Speech splits and joins words, so “tech meme” also matches “Techmeme”.
    private struct Field {
        let weight: Double
        let tokens: [String]
        let joined: Set<String>
        var count: Int { tokens.count }

        init(_ text: String, weight: Double) {
            self.weight = weight
            tokens = ScreenReference.tokens(text)
            joined = Set(tokens).union(zip(tokens, tokens.dropFirst()).map { $0 + $1 })
        }

        func match(_ words: [String], _ index: Int) -> Double {
            let word = words[index]
            if joined.contains(word) { return weight }
            if index + 1 < words.count, joined.contains(word + words[index + 1]) { return weight }
            if index > 0, joined.contains(words[index - 1] + word) { return weight }
            return tokens.contains { ScreenReference.sounds(word, like: $0) } ? weight * 0.88 : 0
        }
    }

    /// One slip of the recognizer: a plural, a letter, or a different spelling of the same sounds.
    static func sounds(_ a: String, like b: String) -> Bool {
        if a + "s" == b || b + "s" == a { return min(a.count, b.count) >= 3 }
        guard min(a.count, b.count) >= 4, abs(a.count - b.count) <= 2, a.first == b.first,
              a.allSatisfy(\.isLetter), b.allSatisfy(\.isLetter) else { return false }
        let gap = distance(Array(a), Array(b))
        return (gap <= 1 && min(a.count, b.count) >= 5) || (gap <= max(1, a.count / 3) && soundex(a) == soundex(b))
    }

    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in a.indices {
            var corner = row[0]
            row[0] = i + 1
            for j in b.indices {
                let next = min(row[j] + 1, row[j + 1] + 1, corner + (a[i] == b[j] ? 0 : 1))
                corner = row[j + 1]
                row[j + 1] = next
            }
        }
        return row[b.count]
    }

    private static func soundex(_ word: String) -> String {
        var code = "", previous: Character?
        for letter in word {
            let digit: Character? = switch letter {
            case "b", "f", "p", "v": "1"
            case "c", "g", "j", "k", "q", "s", "x", "z": "2"
            case "d", "t": "3"
            case "l": "4"
            case "m", "n": "5"
            case "r": "6"
            default: nil
            }
            if let digit, digit != previous { code.append(digit) }
            previous = digit
        }
        return code
    }
}
