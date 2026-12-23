import Foundation

/// Only application names are indexed. Do not descend into app bundles or scan documents.
public enum SpokenApp {
    private static let cache = Cache()
    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var urls = [URL]()
        var expires = ContinuousClock.now
    }

    public static var installed: [URL] {
        cache.lock.withLock {
            if .now >= cache.expires {
                cache.urls = scan()
                cache.expires = .now + .seconds(15)
            }
            return cache.urls
        }
    }

    private static func scan() -> [URL] {
        let fm = FileManager.default
        let roots = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
                     fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        var results = Set<URL>()
        func collect(_ folder: URL, depth: Int) {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
            guard let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                         options: [.skipsHiddenFiles]) else { return }
            for url in urls {
                guard let info = try? url.resourceValues(forKeys: keys), info.isDirectory == true,
                      info.isSymbolicLink != true else { continue }
                if url.pathExtension.lowercased() == "app" { results.insert(url) }
                else if depth > 0 && info.isPackage != true { collect(url, depth: depth - 1) }
            }
        }
        for root in roots { collect(root, depth: 2) }
        return results.sorted { $0.path < $1.path }
    }

    private static func key(_ name: String) -> String {
        name.lowercased().filter { !$0.isWhitespace && $0 != "-" }
    }

    private static let aliases = ["chrome": "Google Chrome", "edge": "Microsoft Edge", "safaribrowser": "Safari",
        "word": "Microsoft Word", "excel": "Microsoft Excel", "powerpoint": "Microsoft PowerPoint",
        "settings": "System Settings", "vscode": "Visual Studio Code", "outlook": "Microsoft Outlook",
        "teams": "Microsoft Teams", "applemusic": "Music"]

    public static func alias(_ name: String) -> String? { aliases[key(name)] }

    /// Resolve only launch arguments, before approval and execution. Recognized non-launch
    /// commands, including dictated text, search queries and URLs, are opaque here.
    public static func bind(_ actions: [Action]?, input: String, spoken: Bool,
                            names: () -> [String]) throws -> [Action]? {
        var result = actions ?? []
        if actions == nil {
            guard input.utf8.count < 180,
                  let request = input.wholeMatch(of: #/(?i)(?:(?:can|could|would) you )?(?:please )?(?:bring up|pull up|start|show me|go to|open|launch|switch to|bring) ([\p{L}\p{N} +&'’_-]+?)(?: to the front| forward)?(?:,? please)?[.?!]?/#),
                  !request.1.contains(#/(?i)\b(?:then|instead|except|don't|never|cancel|actually|not|wait|and)\b/#)
            else { return nil }
            result = [.launch(String(request.1))]
        }
        lazy var available = Array(Set(names())).sorted()
        for (i, action) in result.enumerated() {
            guard case .launch(let raw) = action else { continue }
            let allowCorrection = spoken && result.count == 1
            if let name = try resolve(raw, among: available, allowCorrection: allowCorrection) {
                result[i] = .launch(name)
            } else if actions == nil { return nil }
        }
        return result
    }

    static func resolve(_ raw: String, among names: [String], allowCorrection: Bool) throws -> String? {
        func unique(_ matches: [String]) throws -> String? {
            if matches.count > 1 {
                throw SallyError("Which app? Say the full name of " + matches.prefix(3).joined(separator: " or ") + ".")
            }
            return matches.first
        }
        // Try complete names before peeling conversational words. "The
        // Unarchiver" and the spoken "Whats App" both contain such words.
        let polite = raw.replacing(#/(?i)(?: for me)?(?: please)?$/#, with: "")
        let subject = polite.replacing(#/(?i)^(?:up )?(?:the |my )?/#, with: "")
        let stripped = subject.replacing(#/(?i) (?:app|application)$/#, with: "")
        var seen = Set<String>()
        for phrase in [raw, polite, subject, polite.replacing(#/(?i) (?:app|application)$/#, with: ""), stripped]
            where seen.insert(phrase).inserted {
            if let exact = try unique(names.filter { $0.caseInsensitiveCompare(phrase) == .orderedSame }) { return exact }
            let lookup = key(phrase)
            guard !lookup.isEmpty else { continue }
            if let joined = try unique(names.filter { key($0) == lookup }) { return joined }
            if let alias = alias(phrase), let name = try unique(names.filter { $0.caseInsensitiveCompare(alias) == .orderedSame }) {
                return name
            }
        }
        guard allowCorrection else { return nil }
        let query = key(stripped)
        let pronunciation = ["allama": "ollama", "spotifi": "spotify"][query]
        let candidates = names.filter { near(query, key($0)) || key($0) == pronunciation }
        guard let match = try unique(candidates) else { return nil }
        guard !ActionPolicy.restrictedApp(match) else { throw SallyError("Say the exact app name “\(match)” to open it.") }
        return match
    }

    // Limit near matches to one internal edit. Short names need a vowel-only
    // difference. Never match prefixes, arbitrary substrings or digits.
    private static func near(_ a: String, _ b: String) -> Bool {
        guard a.first == b.first, a.last == b.last, min(a.count, b.count) >= 5,
              abs(a.count - b.count) <= 1, a.allSatisfy(\.isLetter), b.allSatisfy(\.isLetter) else { return false }
        var x = a[...], y = b[...]
        while let first = x.first, first == y.first { x.removeFirst(); y.removeFirst() }
        guard let left = x.first, let right = y.first else { return false }
        if x.dropFirst() == y.dropFirst() {
            return a.count >= 7 || ("aeiou".contains(left) && "aeiou".contains(right))
        }
        return x.dropFirst() == y || x == y.dropFirst() ||
            (x.dropFirst().first == right && y.dropFirst().first == left && x.dropFirst(2) == y.dropFirst(2))
    }

    // A notification can only be corrected to a single installed name and
    // still requires an independently verified visible dialog or banner.
    public static func correction(_ query: String, among names: [String]) -> String? {
        let name = key(query)
        var result: String?
        for candidate in Set(names) {
            let other = key(candidate)
            guard name != other else { return nil }
            guard name.count == other.count, near(name, other) else { continue }
            let differences = zip(name, other).filter { $0 != $1 }
            guard differences.count == 1, let (a, b) = differences.first,
                  "aeiou".contains(a), "aeiou".contains(b) else { continue }
            guard result == nil else { return nil }
            result = candidate
        }
        return result
    }
}
