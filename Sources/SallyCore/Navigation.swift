import Foundation

public enum GuardianEdition: String, CaseIterable {
    public static let preference = "guardianEdition"
    case automatic = "", uk = "uk", australia = "au", us = "us", international = "international"

    var site: String { self == .automatic ? "theguardian.com" : "theguardian.com/" + rawValue }
}

extension Commands {
    // Normalize only the spoken host. Paths and query strings can be case-sensitive.
    private static let destination = #/(?i)(?:(?:go to|go on|take me to|navigate to|browse to|visit|open(?: up)?|launch|load|head to) (?:the )?(?:website |site |url )?)?(.+?)(?: website)?(?: (?:in|on|using) (?:my )?(google chrome|chrome|safari|edge|brave))?(?: please)?/#
    private static let sites = ["tech meme":"techmeme.com", "techmeme":"techmeme.com",
        "hacker news":"news.ycombinator.com", "hackernews":"news.ycombinator.com",
        "you tube":"youtube.com", "youtube":"youtube.com", "google":"google.com",
        "reddit":"reddit.com", "wikipedia":"wikipedia.org", "github":"github.com",
        "git hub":"github.com", "gmail":"gmail.com",
        "guardian uk":GuardianEdition.uk.site, "guardian australia":GuardianEdition.australia.site,
        "guardian us":GuardianEdition.us.site, "guardian international":GuardianEdition.international.site]

    // An additive request preserves the current page. Reuse strict destination
    // parsing rather than guessing a domain from an arbitrary app or topic.
    static func additionalSite(_ input: String, continuing: Bool = false) -> Action? {
        guard input.utf8.count <= 512 else { return nil }
        let line = input.replacing(#/(?i)^(?:(?:can|could|would) you )?(?:please )?/#, with: "")
            .replacing(#/(?i)(?:,? please)?[.!?]?$/#, with: "")
        let body = line.replacing(#/(?i)^(?:and |now )?(?:also )?/#, with: "")
            .replacing(#/(?i),? (?:as well|too|also|in (?:a |another )?new tab|in another tab)$/#, with: "")
        guard body != line else { return nil }
        let verb = body.contains(#/(?i)^(?:open(?: up)?|visit|load|navigate to|go to|browse to|head to|take me to) /#)
        guard verb || continuing, case .visit(let link) = navigation(verb ? body : "open " + body) else { return nil }
        return .newTabVisit(link)
    }

    public static func addressMatches(_ address: String, requested: URL) -> Bool {
        guard let actual = URL(string: address), let host = actual.host, let wanted = requested.host,
              actual.scheme == requested.scheme || (requested.scheme == "http" && actual.scheme == "https"),
              host.lowercased().replacing(#/^www\./#, with: "") == wanted.lowercased().replacing(#/^www\./#, with: ""),
              actual.port == requested.port else { return false }
        return requested.path.isEmpty || requested.path == "/" || actual.path == requested.path
    }

    static func navigation(_ line: String, defaults: UserDefaults = .standard) -> Action? {
        guard let match = line.wholeMatch(of: destination) else { return nil }
        let raw = String(match.1)
        let explicit = raw != line && !line.lowercased().hasPrefix("launch ")
        let site: String
        if explicit, ["guardian", "the guardian"].contains(raw.lowercased()) {
            let edition = GuardianEdition(rawValue: defaults.string(forKey: GuardianEdition.preference) ?? "")
            site = (edition ?? .automatic).site
        } else if explicit, let alias = sites[raw.lowercased()] {
            site = alias
        } else if webURL(raw) != nil {
            site = raw
        } else {
            let spoken = raw.replacing(#/(?i) +slash +/#, with: "/")
            let host = spoken.prefix { !"/?#".contains($0) }
            let normalized = host.lowercased()
                .replacing(#/ +dot +| *\. */#, with: ".")
                .replacing(#/^(www\.)?tech meme(?=\.)/#, with: { ($0.1.map(String.init) ?? "") + "techmeme" })
                .replacing(#/^the guardian(?=\.)/#, with: "theguardian")
                .replacing(#/^you tube(?=\.)/#, with: "youtube")
                .replacing(#/^hacker news(?=\.)/#, with: "hackernews")
                .replacing(#/^git hub(?=\.)/#, with: "github")
            site = normalized + String(spoken.dropFirst(host.count))
        }
        guard let url = webURL(site) else { return nil }
        if let browser = match.2 {
            return .browserVisit(url.absoluteString, browser.lowercased())
        }
        return .visit(url.absoluteString)
    }
}

extension Commands {
    /// Resolve an existing tab before the general app launcher or website opener.
    static func existingChromeTab(_ phrase: String) -> Action? {
        guard phrase.utf8.count <= 280, phrase.localizedCaseInsensitiveContains("tab") else { return nil }
        let text = phrase.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
            .replacing(#/,? please$/#, with: "")
            .replacing(#/ (?:in|on) (?:my )?(?:google )?chrome\b/#, with: "")
            .replacing(#/^(?:we|i) (?:have|have got) (?:an? )?open tab (?:with|for|on) (.+?)[,.]? (?:can|could|would) you (?:find it|switch to it|bring it up)$/#, with: { "find the " + $0.1 + " tab" })
        guard let m = text.wholeMatch(of: #/(?:find|locate|show(?: me)?|bring up|switch (?:back )?to|go (?:back )?to|take me (?:back )?to) (?:my |the |an? )?(?:existing |open )?(?:(first|second|third|fourth|fifth|[1-9]\d?)(?:st|nd|rd|th)? )?(?:([a-z0-9][a-z0-9 .-]{0,76}?) (?:chrome )?tab|(?:chrome )?tab (?:with|for|on|called|named|showing) ([a-z0-9][a-z0-9 .-]{0,76}))(?: (?:that )?(?:is |i have )?open)?/#) else { return nil }
        let raw = String(m.2 ?? m.3 ?? "").trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty, !raw.contains(#/\b(?:next|previous|last|new|current|another|this|that|other|first|second|third|and|then|except|not|don't|safari|firefox|brave|edge)\b/#) else { return nil }
        let position = m.1.flatMap { Int($0) ?? ["first":1, "second":2, "third":3, "fourth":4, "fifth":5][String($0)] }
        if ["x","twitter","ex dot com"].contains(raw) { return .chromeTab("x.com", position) }
        if case .visit(let site) = navigation("go to " + raw), let host = URL(string: site)?.host {
            return .chromeTab(host, position)
        }
        guard !raw.contains("."), !raw.contains(" dot ") else { return nil }
        return .chromeTab(raw, position)
    }

    public static func tabMatches(_ query: String, address: String, title: String) -> Bool {
        guard let url = URL(string: address), ["http","https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host?.lowercased() else { return false }
        if query.contains(".") {
            let domain = query.replacing(#/^www\./#, with: "")
            return host == domain || host.hasSuffix("." + domain)
        }
        let words = title.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        return (" " + words + " ").contains(" " + query + " ")
    }
}
