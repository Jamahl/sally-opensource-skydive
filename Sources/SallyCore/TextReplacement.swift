import Foundation

/// Exact substring replacement in a focused editor. Ranges are UTF-16 offsets for Accessibility.
public struct TextReplacement: Equatable, Sendable {
    public let source: String
    public let replacement: String
    private let occurrence: Int?

    init?(_ phrase: String) {
        guard let match = phrase.wholeMatch(of: #/(?i)replace (?:the (first|second|third|fourth|fifth|last) (?:occurrence of )?)?(.+?) with (.+)/#),
              !phrase.contains(#/(?i)\b(?:address bar|url|web address|in (?:the |my )?(?:field|document|page|notes))\b/#) else { return nil }
        let quotes = CharacterSet(charactersIn: "“”\"")
        source = String(match.2).trimmingCharacters(in: quotes)
        replacement = String(match.3).trimmingCharacters(in: quotes)
        guard !source.isEmpty, !replacement.isEmpty, source != replacement else { return nil }
        occurrence = match.1.flatMap { ["first":1,"second":2,"third":3,"fourth":4,"fifth":5,"last":-1][$0.lowercased()] }
    }

    public func range(in text: String) throws -> NSRange {
        let matches = text.ranges(of: Regex<Substring>(verbatim: source).ignoresCase())
        guard !matches.isEmpty else { throw SallyError("That text isn't in the focused field.") }
        guard occurrence != nil || matches.count == 1 else {
            throw SallyError("Several matches. Say which one, for example “replace the second Tuesday with Friday”.")
        }
        let rank = occurrence == -1 ? matches.count : occurrence ?? 1
        guard rank <= matches.count else { throw SallyError("There aren't that many matches.") }
        return NSRange(matches[rank - 1], in:text)
    }
}
