import Foundation

extension Commands {
    // Normalize only the spoken host. Paths and query strings can be case-sensitive.
    private static let destination = #/(?i)(?:(?:go to|go on|take me to|navigate to|browse to|visit|open(?: up)?|launch|load|head to) (?:the )?(?:website |site |url )?)?(.+?)(?: website)?(?: (?:in|on|using) (?:my )?(google chrome|chrome|safari|edge|brave))?(?: please)?/#
    private static let sites = ["tech meme":"techmeme.com", "techmeme":"techmeme.com",
        "hacker news":"news.ycombinator.com", "hackernews":"news.ycombinator.com",
        "you tube":"youtube.com", "youtube":"youtube.com", "google":"google.com",
        "reddit":"reddit.com", "wikipedia":"wikipedia.org", "github":"github.com",
        "git hub":"github.com", "gmail":"gmail.com"]

    static func navigation(_ line: String) -> Action? {
        guard let match = line.wholeMatch(of: destination) else { return nil }
        let raw = String(match.1)
        let explicit = raw != line && !line.lowercased().hasPrefix("launch ")
        let site: String
        if explicit, let alias = sites[raw.lowercased()] {
            site = alias
        } else if webURL(raw) != nil {
            site = raw
        } else {
            let spoken = raw.replacing(#/(?i) +slash +/#, with: "/")
            let host = spoken.prefix { !"/?#".contains($0) }
            let normalized = host.lowercased()
                .replacing(#/ +dot +| *\. */#, with: ".")
                .replacing(#/^(www\.)?tech meme(?=\.)/#, with: { ($0.1.map(String.init) ?? "") + "techmeme" })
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
