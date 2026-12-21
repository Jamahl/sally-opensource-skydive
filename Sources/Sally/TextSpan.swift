import Foundation

/// A range inside an optional paragraph. All offsets are UTF-16 units, as
/// used by both native Accessibility fields and browser text runs.
struct TextSpan {
    let paragraph: Int?
    let pageOnly: Bool
    let sentence: Int?
    let endpoints: (String, String)?

    private static func ordinal(_ token: Substring) -> Int? {
        if token == "last" { return -1 }
        let names = ["first","second","third","fourth","fifth","sixth","seventh","eighth","ninth","tenth"]
        let numbers = ["one","two","three","four","five","six","seven","eight","nine","ten"]
        if let i = names.firstIndex(of: String(token)) ?? numbers.firstIndex(of: String(token)) { return i + 1 }
        guard token.wholeMatch(of: #/[1-9]\d?(?:st|nd|rd|th)?/#) != nil else { return nil }
        return Int(token.prefix(while: \.isNumber))
    }

    init?(_ request: String) {
        let raw = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        var target = raw.replacing(#/ (?:on|of|in|from) (?:the |this )?(?:web ?page|page|(?:news )?article|story)$/#, with: "")
        pageOnly = target != raw
        if let m = target.firstMatch(of: #/ (?:in|of|from|within) (?:the )?(?:(\w+) paragraph|paragraph (?:number )?(\w+))$/#) {
            guard let token = m.1 ?? m.2, let index = Self.ordinal(token) else { return nil }
            paragraph = index
            target.removeSubrange(m.range)
        } else { paragraph = nil }
        if let m = target.wholeMatch(of: #/(?:(.+?) (?:in|of|within) )?(?:the )?(?:(\w+) sentence|sentence (?:number )?(\w+))/#),
           let token = m.2 ?? m.3, let index = Self.ordinal(token) {
            sentence = index
            target = String(m.1 ?? "")
        } else { sentence = nil }
        if let m = target.wholeMatch(of: #/(?:(?:the )?(?:text|words|part) )?(?:from|starting (?:at|with)) (.+?) (?:to|through|until|ending (?:at|with)) (.+)/#) {
            let quotes = CharacterSet(charactersIn: "“”‘’\"' ")
            let first = String(m.1).trimmingCharacters(in: quotes)
            let last = String(m.2).trimmingCharacters(in: quotes)
            guard !first.isEmpty, !last.isEmpty else { return nil }
            endpoints = (first, last)
        } else {
            guard sentence != nil, target.isEmpty else { return nil }
            endpoints = nil
        }
    }

    func range(in text: String, scope: NSRange? = nil) throws -> NSRange? {
        let source = text as NSString
        var range = scope ?? NSRange(location: 0, length: source.length)
        if let sentence {
            var number = 0
            var found: NSRange?
            source.enumerateSubstrings(in: range, options: .bySentences) { value, span, _, stop in
                guard let clean = value?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else { return }
                number += 1
                if sentence == -1 || sentence == number { found = source.range(of: clean, options: .literal, range: span) }
                if number == sentence { stop.pointee = true }
            }
            guard let found, found.location != NSNotFound else { return nil }
            range = found
        }
        guard let (first, last) = endpoints else { return range }
        func matches(_ phrase: String) throws -> [NSTextCheckingResult] {
            let words = phrase.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
            let pattern = #"(?<![\p{L}\p{N}])"# + words.joined(separator: #"\s+"#) + #"(?![\p{L}\p{N}])"#
            return try NSRegularExpression(pattern: pattern, options: .caseInsensitive).matches(in: text, range: range)
        }
        let starts = try matches(first), ends = try matches(last)
        guard let start = starts.first?.range, let end = ends.first?.range else { return nil }
        guard starts.count == 1, ends.count == 1 else {
            throw ControlError("Those words repeat. Include more words or specify the sentence.")
        }
        guard start.location <= end.location, NSMaxRange(start) <= NSMaxRange(end) else { return nil }
        return NSUnionRange(start, end)
    }
}
