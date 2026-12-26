import Foundation

/// Decides when a transcript is too uncertain to act on, and whether a second hearing may replace it.
public enum SecondOpinion {
    /// Chosen on 192 clips and confirmed on 128 others. Rechecking confident words too broke commands Apple had right.
    private static let sure = 0.85

    /// True when the words make no sense, or the recognizer wasn't sure of one of them.
    public static func isNeeded(_ text: String, confidence: Double, apps: () -> [String]) -> Bool {
        confidence < sure || isDoubtful(text, apps: apps)
    }

    /// True when the words are no direct command, or name an app this Mac doesn't have.
    static func isDoubtful(_ text: String, apps: () -> [String]) -> Bool {
        let parsed = Commands.parseSpeech(text)
        if let parsed, !parsed.contains(where: { if case .launch = $0 { true } else { false } }) { return parsed.isEmpty }
        let names = apps()
        do {
            guard let actions = try SpokenApp.bind(parsed, input: text, spoken: true, names: { names }), !actions.isEmpty else { return true }
            return actions.contains {
                guard case .launch(let app) = $0 else { return false }
                return !names.contains { $0.caseInsensitiveCompare(app) == .orderedSame }
            }
        } catch { return false } // Sally has a question about it, so she understood it.
    }

    /// A second hearing must make sense, sound like the first, keep its “don't” and never approve anything.
    public static func prefers(_ second: String, over first: String, apps: () -> [String]) -> Bool {
        guard !isDoubtful(second, apps: apps), Commands.parseSpeech(second)?.contains(.confirm) != true else { return false }
        let refusal = #/(?i)\b(?:not|never|without|cancel|stop|\w+n['’]t)\b/#
        guard !first.contains(refusal) || second.contains(refusal) else { return false }
        let a = first.lowercased().filter { $0.isLetter || $0.isNumber }, b = second.lowercased().filter { $0.isLetter || $0.isNumber }
        // Apple can lose the end of a word, so missing letters count less than different ones.
        let short = min(a.count, b.count), long = max(a.count, b.count)
        return long <= short * 2 && ScreenReference.distance(Array(a), Array(b)) - (long - short) <= short / 2
    }
}
