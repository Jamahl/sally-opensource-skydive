import Foundation

public struct AddressEdit: Equatable, Sendable {
    public let from: String
    public let to: String
    public let submit: Bool
    public let atEnd: Bool
    private let possibleSpelling: String?

    // Scope can precede the verb, separate the two fragments or follow both.
    private static let scope = #/(?i)\b(?:(at (?:the )?end of|in|on|of) (?:the |my |this )?(?:current |browser )?(?:address bar|url(?: address)?(?: bar)?|web address))\b/#
    private static let operation = #/(?i)(?:replace|change|swap|switch) (?:the )?(.+?) (?:with|to|for) (.+)/#

    init?(_ phrase: String, spoken: Bool = false) {
        guard phrase.contains(#/(?i)^(?:replace|change|swap|switch|in|on|at) /#) else { return nil }
        var text = phrase.replacing(#/(?i)(?: please)?[.?!]?$/#, with: "")
        if spoken {
            text = text.replacing(#/(?i)\bu[. ]+r[. ]+l\.?\b/#, with: "URL")
            // "and press Enter" can be joined into a single word by SpeechAnalyzer.
            text = text.replacing(#/(?i) and presenter$/#, with: " and press enter")
        }
        let end = #/(?i)[,.]? (?:and (?:then )?|then )(?:(?:press|hit) (?:enter|return)|go there|load it)$/#
        submit = text.contains(end)
        text = text.replacing(end, with: "")
        guard let scope = text.firstMatch(of: Self.scope) else { return nil }
        atEnd = scope.1.lowercased().hasPrefix("at ")
        let trim = CharacterSet(charactersIn: " ,")
        let before = text[..<scope.range.lowerBound].trimmingCharacters(in: trim)
        let after = text[scope.range.upperBound...].trimmingCharacters(in: trim)
        let command = [before, after].filter { !$0.isEmpty }.joined(separator: " ")
        guard let match = command.wholeMatch(of: Self.operation),
              let source = Self.fragment(match.1, spoken: spoken),
              let replacement = Self.fragment(match.2, spoken: spoken) else { return nil }
        from = source
        to = replacement
        // Prioritize the literal token. SpeechAnalyzer sometimes drops a letter or
        // renders two spoken letters as a word, especially with Australian voices.
        let heardAU = ["you", "iu", "a"].contains(source.lowercased())
        possibleSpelling = spoken && heardAU && replacement.lowercased() == "uk" ? "au" : nil
    }

    private static func fragment(_ value: Substring, spoken: Bool) -> String? {
        var text = String(value).trimmingCharacters(in: CharacterSet(charactersIn: "‘’“”'\""))
        if spoken {
            text = text.replacing(#/(?i)^(?:a|are) you$/#, with: "au").replacing(#/(?i)^you k(?:ay)?$/#, with: "uk")
        }
        let spaced = text.wholeMatch(of: #/[A-Za-z](?: +[A-Za-z]){1,9}/#) != nil
        let initials = spoken && text.wholeMatch(of: #/[A-Za-z](?:[. ]+[A-Za-z]){1,9}\.?/#) != nil
        if spaced || initials { text = text.filter(\.isLetter) }
        guard text.wholeMatch(of: #/[A-Za-z0-9._~-]{1,128}/#) != nil else { return nil }
        return text
    }

    public func applying(to address: String) throws -> String {
        guard address.utf8.count <= 8192, Commands.webURL(address) != nil else {
            throw SallyError("Focus a web address in the browser first.")
        }
        let start = address.prefixMatch(of: #/(?i)https?:\/\//#)?.range.upperBound ?? address.startIndex
        let body = address[start...]
        var path = body.prefix { $0 != "?" && $0 != "#" }
        while path.last == "/" { path = path.dropLast() }
        let escapes = body.ranges(of: #/%[a-fA-F0-9]{2}/#)
        let matches = body.ranges(of: Regex<Substring>(verbatim: from).ignoresCase()).filter { range in
            (!atEnd || range.upperBound == path.endIndex) && !escapes.contains(where: { $0.overlaps(range) })
        }
        // Prefer /au/ or .au over the letters inside a word like “author”.
        let tokens = matches.filter { range in
            let left = body[..<range.lowerBound].last
            let right = body[range.upperBound...].first
            return ![left, right].compactMap { $0 }.contains { $0.isLetter || $0.isNumber }
        }
        var choices = tokens.isEmpty ? matches : tokens
        // A speech-only alternative must be backed by the entire last path segment.
        // Never guess inside a host, query or partial word.
        if tokens.isEmpty, let possibleSpelling,
           path.lowercased().hasSuffix("/" + possibleSpelling) {
            choices = [path.suffix(possibleSpelling.count).startIndex..<path.endIndex]
        }
        guard let range = choices.first else { throw SallyError("I couldn’t find “\(from)” in the requested part of the address.") }
        guard choices.count == 1 else { throw SallyError("“\(from)” appears more than once. Say which part, such as “at the end of the URL”.") }
        let matched = String(body[range])
        let replacement = to == to.uppercased() && matched == matched.lowercased() ? to.lowercased() : to
        let result = address.replacingCharacters(in: range, with: replacement)
        guard result != address, Commands.webURL(result) != nil else {
            throw SallyError("That change wouldn’t produce a new web address.")
        }
        return result
    }
}
