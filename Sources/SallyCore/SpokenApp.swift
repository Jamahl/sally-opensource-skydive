import Foundation

public enum SpokenApp {
    public static var installed: [URL] {
        let fm = FileManager.default
        let paths = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                     fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        return paths.flatMap { path -> [URL] in
            (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)) ?? []
        }.filter { $0.pathExtension.lowercased() == "app" }
    }

    // Preserve punctuation in actual app names, including C++ and .app aliases.
    static func key(_ name: String) -> String {
        name.lowercased().filter { !$0.isWhitespace && $0 != "-" }
    }

    static func launchName(_ raw: String) -> String {
        let name = raw.replacing(#/(?i)^(?:up )?(?:the |my )?/#, with: "")
            .replacing(#/(?i)(?: (?:app|application))?(?: for me)?(?: please)?$/#, with: "")
        if ["spotify", "spotifi"].contains(key(name)) { return "Spotify" }
        return raw
    }

    // Only use a vowel correction for a named dismissal after exact lookup failed.
    // Never use this to launch an executable or rewrite a dictated value.
    public static func correction(_ query: String, among names: [String]) -> String? {
        let name = key(query)
        guard name.count >= 5, name.allSatisfy(\.isLetter) else { return nil }
        let vowels = "aeiou"
        var result: String?
        for candidate in Set(names) {
            let other = key(candidate)
            guard name != other else { return nil }
            guard name.count == other.count, name.first == other.first, name.last == other.last else { continue }
            let differences = zip(name, other).filter { $0 != $1 }
            guard differences.count == 1, let (a, b) = differences.first,
                  vowels.contains(a), vowels.contains(b) else { continue }
            guard result == nil else { return nil }
            result = candidate
        }
        return result
    }
}
