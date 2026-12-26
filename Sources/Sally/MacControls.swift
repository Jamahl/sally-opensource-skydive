import AppKit
import ApplicationServices
import Carbon
import Synchronization
#if canImport(SallyCore)
import SallyCore
#endif

struct WebContext: Equatable, Sendable {
    var techmeme = false
    var excluded = false
    var primary = false
    var nested = false
    var navigation = false
    var heading = false
    var sectionPath = [Int]()
    var logo: String?
    var story = false
    var byline = false
    var item: Int?
    var list: Int?
    var row: Int?
    var url: URL?

    private static let secondary: Set<String> = [
        "sidebar", "side-bar", "nav", "navbar", "breadcrumb", "breadcrumbs", "pagination", "footer",
        "sponsored", "advertisement", "byline", "author", "post-meta", "article-meta",
        "comments", "share", "related-stories", "related-posts", "votelinks"
    ]
    private static let bylineClasses: Set<String> = ["author", "byline", "author-name", "post-author"]
    private static let cards: Set<String> = [
        "article", "story", "post", "entry", "card", "story-card", "article-card",
        "news-item", "feed-item", "search-result", "result-item", "product-card"
    ]
    private static let titles: Set<String> = [
        "headline", "story-title", "article-title", "entry-title", "post-title",
        "card-title", "result-title", "product-title", "titleline"
    ]

    fileprivate mutating func visit(_ node: Node, id: Int) {
        let classes = node.classes
        if !Self.bylineClasses.isDisjoint(with: classes) { byline = true }
        if node.subrole == "AXLandmarkNavigation" || node.rawRole == "AXToolbar" { navigation = true }
        if ["AXLandmarkNavigation", "AXLandmarkBanner", "AXLandmarkComplementary",
            "AXLandmarkContentInfo", "AXLandmarkSearch"].contains(node.subrole) ||
            !Self.secondary.isDisjoint(with: classes) { excluded = true }
        if node.subrole == "AXLandmarkMain" { primary = true }
        if node.rawRole == "AXTable" || node.rawRole == "AXList" {
            list = id
            row = nil
        }
        if node.rawRole == "AXRow" || node.rawRole == "AXListItem" || classes.contains("athing") { row = id }
        if item == nil, node.subrole == "AXDocumentArticle" || node.rawRole == "AXListItem" ||
            (list != nil && row == nil && node.rawRole == "AXGroup") || !Self.cards.isDisjoint(with: classes) {
            item = id
        }
        if node.rawRole == "AXHeading" || !Self.titles.isDisjoint(with: classes) { heading = true }
        if techmeme {
            if classes.contains("item") { item = id }
            if classes.contains("shrtbl") { byline = true }
            // Both the main feed and the news sidebar mark their titles as "ourh".
            if classes.contains("nfdl") { excluded = true }
            if classes.contains("ii") || classes.contains("ourh") { story = true }
        }
    }
}

struct ControlLabel: Equatable, Sendable {
    /// The role of words with a place in the window but no control behind them, such as those read from pixels.
    static let read = "text"
    var isRead: Bool { role == Self.read }

    let name: String
    let role: String
    var web: WebContext? = nil
    var fieldNames: [String] = []
    var aliases: [String] = []
    var onPage = false
    var region: ScreenRegion?
    var expanded: Bool? = nil
    let frame: CGRect?  // Global display points, origin at the upper left.

    // Voice recognition varies punctuation and spacing. Never choose by substring or proximity.
    private static func key(_ name: String) -> String {
        let text = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return String(text.filter { $0.isLetter || $0.isNumber })
    }

    var isAddressBar: Bool {
        role == "field" && fieldNames.map(Self.key).contains {
            $0.contains("addressandsearch") || $0.contains("searchorenter") ||
            $0.contains("searchgoogleortypeaurl") || $0.contains("orenteraddress") ||
            ["addressbar", "omnibox", "smartsearchfield", "searchorenterwebsitename"].contains($0)
        }
    }

    private static let navigationPrefix = #/(?i)(?:go to|view|open) +/#
    private static let spokenPosition = #/(?i) +(?:in|on|at) (?:the )?(?:top|bottom|left|right)(?: (?:menu|navigation|nav|menu bar|bar|of the page))?$/#
    private static let spokenRole = #/(?i) +(?:link|tab|icon|button|menu item)$/#
    private static let detail = #/(?i)(?:[ ,·–-]+(?:opens? in (?:a )?new tab|selected|current page|button|link|tab)| +\(\d+\))$/#
    private static let position = #/(?i) +(?:in|on|at) (?:the )?(top|bottom|left|right)\b/#

    static func navigationMatch(_ label: String, requested: String) -> Bool {
        navigationMatch(label, target: key(requested))
    }

    private static func navigationMatch(_ label: String, target b: String) -> Bool {
        var a = key(label)
        if a == b { return !b.isEmpty }
        if let prefix = label.prefixMatch(of: navigationPrefix) { a = key(String(label[prefix.range.upperBound...])) }
        if a == b { return !a.isEmpty }
        // Apple Dictation can hear "leaderboards" as "letter boards". Only use
        // this alternative after exact labels fail, and only on a real control.
        if ["letterboard", "letterboards"].contains(b) && ["leaderboard", "leaderboards"].contains(a) { return true }
        return min(a.count, b.count) >= 5 && (a + "s" == b || b + "s" == a)
    }

    static func requestedLabel(_ name: String) -> String {
        name.replacing(spokenPosition, with: "").replacing(spokenRole, with: "")
    }

    // A header wordmark often exposes a destination, e.g. “Brand – Back to home
    // Brand” (the second name comes from an SVG title). Keep this separate from
    // ordinary text matching so a headline mentioning the brand cannot win.
    static func logoRequest(_ name: String) -> String? {
        guard name.contains(#/(?i)\b(?:logo|wordmark|masthead)\b/#),
              let m = requestedLabel(name).wholeMatch(of: #/(?i)(?:(?:the |that )?(.+?) )?(?:logo|wordmark|masthead)/#) else { return nil }
        return key(String(m.1 ?? "").replacing(#/(?i)^the /#, with: ""))
    }

    private static let homeLabel = #/(?i)(.+?)[\s:|·,–—-]+(?:(?:go |return |back )?to (?:the )?|back )?home(?: ?page)?(?:[\s:|·,–—-]+(.+))?/#

    static func logoBrand(_ text: String, url: URL?, header: Bool) -> String? {
        guard text.count <= 110 else { return nil }
        let label = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacing(#/^(?:go to |visit )?(?:the )?/#, with: "")
        if label != "back to home", let m = label.wholeMatch(of: homeLabel) {
            let brand = key(String(m.1))
            if let suffix = m.2, key(String(suffix).replacing(#/^the /#, with: "")) != brand { return nil }
            return brand
        }
        if let named = logoRequest(label), !named.isEmpty { return named }
        guard header, let url, ["", "/", "/home"].contains(url.path),
              let host = url.host?.lowercased().split(separator: ".").first(where: { !["www", "m"].contains($0) }) else { return nil }
        let site = String(host)
        let brand = key(label)
        if ["home", "homepage", "logo", "backtohome"].contains(brand) { return site }
        return site == brand || site == "the" + brand ? brand : nil
    }

    private static let disclosure = #/(?i)(?:show|see|read|view|load) (?:more|less)/#

    static func isDisclosure(_ text: String) -> Bool {
        text.wholeMatch(of: disclosure) != nil
    }

    // Vision can read a trailing down-chevron as a letter. Keep this repair
    // confined to complete disclosure captions, never arbitrary link names.
    static func printedMatch(_ text: String, requested: String) -> Bool {
        if navigationMatch(text, requested: requested) { return true }
        if let brand = logoRequest(requested), !brand.isEmpty {
            return key(text.replacing(#/(?i)^the /#, with: "")) == brand
        }
        guard isDisclosure(requested), text.last == "v" || text.last == "V" else { return false }
        return key(String(text.dropLast())) == key(requested)
    }

    // Prepare the spoken phrase once, even on pages with hundreds of controls.
    private struct Query {
        let target: String
        let disclosure: Bool
        let phrase: String?

        init(_ request: String) {
            let cleaned = requestedLabel(request)
            target = key(cleaned)
            disclosure = isDisclosure(cleaned)
            let words = cleaned.lowercased().split { !$0.isLetter && !$0.isNumber }
            phrase = cleaned.count >= 8 && words.count >= 2 ? " " + words.joined(separator: " ") + " " : nil
        }
    }

    private func matches(_ query: Query) -> Bool {
        return ([name] + aliases).contains { label in
            let plain = label.replacing(Self.detail, with: "")
            if Self.navigationMatch(plain, target: query.target) { return true }
            // A disclosure's accessible name can include the section it expands.
            // A headline that merely mentions "show more" is not a disclosure.
            if onPage, query.disclosure {
                guard role == "button",
                      let prefix = plain.prefixMatch(of: Self.disclosure),
                      Self.key(String(prefix.output)) == query.target else { return false }
                return plain[prefix.range.upperBound...].first.map { !$0.isLetter && !$0.isNumber } ?? true
            }
            guard role == "link", onPage, let phrase = query.phrase else { return false }
            let title = plain.lowercased().split { !$0.isLetter && !$0.isNumber }
            return (" " + title.joined(separator: " ") + " ").contains(phrase)
        }
    }

    static func index(of name: String, among labels: [Self], fieldOnly: Bool) throws -> Int {
        let matches = matchingIndices(name, among: labels, fieldOnly: fieldOnly)
        guard let match = matches.first else {
            throw ControlNotFound(name: name)
        }
        guard matches.count == 1 else { throw ControlError("Several controls match “\(name)”. Name a location.", matches: matches) }
        return match
    }

    static func matchingIndices(_ name: String, among labels: [Self], fieldOnly: Bool) -> [Int] {
        let target = key(name)
        guard !target.isEmpty else { return [] }
        var matches: [Int]
        if !fieldOnly {
            if let brand = logoRequest(name) {
                let logos = labels.indices.filter { index in
                    guard let logo = labels[index].web?.logo else { return false }
                    return brand.isEmpty || logo == brand || logo == "the" + brand
                }
                let header = logos.filter { labels[$0].region == .header }
                if !logos.isEmpty { return header.isEmpty ? logos : header }
            }
            matches = labels.indices.filter { key(labels[$0].name) == target }
            if matches.isEmpty {
                let query = Query(name)
                matches = labels.indices.filter { labels[$0].role != "field" && labels[$0].matches(query) }
            }
            if matches.isEmpty, let glyph = IconGlyph.named(name) {
                matches = labels.indices.filter { index in
                    let label = labels[index]
                    return label.role == "button" && ([label.name] + label.aliases).contains { IconGlyph.named($0) == glyph }
                }
            }
            let page = matches.filter { labels[$0].onPage }
            if !page.isEmpty { matches = page }
            if matches.count > 1, let position = name.firstMatch(of: Self.position) {
                let direction = position.1.lowercased()
                let axis = matches.compactMap { i -> (Int, CGFloat)? in
                    guard let frame = labels[i].frame else { return nil }
                    switch direction {
                    case "bottom": return (i, -frame.midY)
                    case "left": return (i, frame.midX)
                    case "right": return (i, -frame.midX)
                    default: return (i, frame.midY)
                    }
                }.sorted { $0.1 < $1.1 }
                if axis.count == matches.count, axis[1].1 - axis[0].1 > 8 { return [axis[0].0] }
            }
            let navigation = matches.filter { labels[$0].onPage && labels[$0].web?.navigation == true }
            if navigation.count == 1, !isDisclosure(requestedLabel(name)) { return navigation }
        } else {
            // Prefer page controls over a browser toolbar. Never use the omnibox for site search.
            let fields = labels.indices.filter { labels[$0].role == "field" }
            let page = fields.filter { labels[$0].onPage }
            let pool = page.isEmpty ? fields : page
            let eligible = pool.filter { !labels[$0].isAddressBar }
            matches = eligible.filter { labels[$0].fieldNames.map(key).contains(target) }
            if matches.isEmpty {
                matches = eligible.filter { index in
                    labels[index].fieldNames.contains { name in
                        let id = key(name)
                        switch target {
                        case "search", "searchbox", "searchfield", "searchbar":
                            return name.lowercased().hasPrefix("search ") || ["search","searchbox","sitesearch","searchinput","searchbar","searchfield","searchquery"].contains(id)
                        case "username", "userid", "loginid":
                            return ["username","enterusername","enteryourusername","emailorusername","usernameoremail","usernameoremailaddress","userid","loginid","loginname","screenname","usernameinput","userlogin"].contains(id)
                        case "email", "emailaddress":
                            return ["email","emailaddress","youremail","enteryouremail","emailorusername","usernameoremail","usernameoremailaddress"].contains(id)
                        default: return false
                        }
                    }
                }
            }
        }
        return matches
    }
}

struct WindowIdentity: Equatable, @unchecked Sendable {
    // A process-local fingerprint lets short-term memory discard the title and URL.
    var contextKey: Int {
        var hash = Hasher()
        hash.combine(CFHash(element))
        hash.combine(title)
        hash.combine(document)
        return hash.finalize()
    }

    let element: AXUIElement
    let title: String?
    let document: String?
}

struct VisualLookup: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Thrown before anything is touched, so Muse can still work out what was meant.
struct ControlNotFound: LocalizedError {
    let name: String
    var errorDescription: String? { "No visible control called “\(name)”. Use its exact label or focus it manually." }
}

struct ControlError: LocalizedError {
    let errorDescription: String?
    let matches: [Int]
    init(_ message: String, matches: [Int] = []) {
        errorDescription = message
        self.matches = matches
    }
}

/// A printed rank identifies a row even when titles wrap, URLs repeat or rows scroll away.
/// Keep the marker itself so the rank and the destination can both be checked before pressing.
private struct NumberedLinks {
    struct Marker {
        let number: Int
        let frame: CGRect
        let element: AXUIElement
        let context: WebContext

        func verify() throws {
            guard let live = Node(element), ["AXStaticText", "AXListMarker"].contains(live.rawRole), live.frame == frame,
                  NumberedLinks.number(element) == number else {
                throw ControlError("The list changed. Ask again to use the current numbers.")
            }
        }
    }

    private var markers = [Marker]()
    private var hackerNews = false
    var detected: Bool { hackerNews || !markers.isEmpty }

    mutating func beginPage(_ url: URL?) {
        guard let url, Self.isHackerNews(url) else { return }
        hackerNews = ["", "/", "/news", "/newest", "/front", "/best", "/ask", "/show", "/jobs",
                      "/shownew", "/asknew", "/from", "/submitted", "/active", "/classic"].contains(url.path)
    }

    static func isHackerNews(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return ["news.ycombinator.com", "hackernews.com", "www.hackernews.com"].contains(host)
    }

    private static func number(_ element: AXUIElement) -> Int? {
        guard let text = element.read("AXValue") as? String, text.utf8.count <= 16,
              let match = text.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: #/([1-9][0-9]{0,3})[.)]/#)
        else { return nil }
        return Int(match.1)
    }

    mutating func observe(_ element: AXUIElement, node: Node, context: WebContext, bounds: CGRect) {
        guard !context.excluded, !context.techmeme,
              node.rawRole == "AXListMarker" || (node.rawRole == "AXStaticText" && (hackerNews || context.row != nil)),
              let frame = node.frame, !frame.isEmpty, frame.width <= 5 * frame.height,
              bounds.contains(CGPoint(x: frame.midX, y: frame.midY)), node.allowed,
              let rank = Self.number(element) else { return }
        markers.append(Marker(number: rank, frame: frame, element: element, context: context))
    }

    func match(_ position: Int, visible: Bool, links: [ControlLabel]) throws -> (Int, Marker)? {
        // Ignore unrelated numbered prose, for example instructions beside a results list.
        let hasMain = links.contains { $0.web?.primary == true }
        let linkedLists = Set(links.compactMap { $0.web?.list })
        let rows = markers.filter {
            hackerNews || ((!hasMain || $0.context.primary) && $0.context.list.map(linkedLists.contains) == true)
        }.sorted { $0.frame.midY < $1.frame.midY }
        if !hackerNews && rows.isEmpty { return nil }
        guard position > 0, !rows.isEmpty else {
            throw ControlError("No story numbers in view. Scroll the list into view.")
        }
        guard Set(rows.map { $0.context.list }).count == 1,
              Set(rows.map(\.number)).count == rows.count else {
            throw ControlError("Several numbered lists are visible. Say the headline or point to it.")
        }
        guard let marker = visible ? rows.dropFirst(position - 1).first : rows.first(where: { $0.number == position }) else {
            throw ControlError(visible ? "Only \(rows.count) numbered rows are visible." :
                "Number \(position) isn’t in view. Scroll to it or say “open visible link \(position)”.")
        }
        // The first text link beside the number is the headline. Ignore voting,
        // domain filters and metadata, including when a browser flattens the table.
        let row = marker.frame
        let matches = links.indices.filter { index in
            guard let web = links[index].web, web.list == marker.context.list, web.row == marker.context.row,
                  let url = web.url, let rect = links[index].frame, rect.minX >= row.maxX - 1,
                  rect.minX - row.maxX <= 6 * row.height, rect.minY <= row.midY, rect.maxY > row.midY,
                  rect.minY >= row.minY - row.height * 0.6 else { return false }
            if hackerNews, Self.isHackerNews(url) { return url.path == "/item" }
            return true
        }
        let left = matches.compactMap { links[$0].frame?.minX }.min()
        let leading = matches.filter { links[$0].frame?.minX == left }
        guard leading.count == 1, let index = leading.first else {
            throw ControlError("I can’t verify the headline beside \(marker.number). Scroll it fully into view.")
        }
        return (index, marker)
    }
}

/// Section boundaries are collected only for a named-section request, during
/// the same accessibility walk that discovers links. A sidebar can be the goal.
private struct SectionHeading {
    let element: AXUIElement
    let frame: CGRect
    let path: [Int]
    let offset: Int
    let name: String

    static func key(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func title(_ element: AXUIElement, node: Node) -> String {
        for key in ["AXTitle", "AXDescription"] {
            if let title = element.read(key) as? String, !title.isEmpty { return self.key(title) }
        }
        guard node.rawRole == "AXHeading" else { return "" }
        let words = node.children.prefix(8).compactMap { child -> String? in
            guard child.read("AXRole") as? String == "AXStaticText" else { return nil }
            return (child.read("AXValue") ?? child.read("AXTitle")) as? String
        }
        return key(words.joined())
    }

    static func links(_ targets: [(ControlLabel, AXUIElement)], under name: String,
                      headings: [Self]) throws -> [(ControlLabel, AXUIElement)] {
        let key = Self.key(name)
        // A region labelled by its own heading is one section, not two.
        let matches = headings.indices.filter { i in
            let heading = headings[i]
            guard heading.name == key else { return false }
            return !headings.dropFirst(i + 1).prefix(1).contains {
                $0.name == key && $0.path == heading.path && $0.offset == heading.offset &&
                heading.frame.contains($0.frame)
            }
        }
        guard !key.isEmpty, let index = matches.first else {
            throw ControlError("I can’t see a section titled “\(name)”. Bring its heading into view.")
        }
        guard matches.count == 1 else { throw ControlError("Two sections have that name. Show just the one you mean.") }
        let heading = headings[index]
        let limit = headings.dropFirst(index + 1).first { $0.path == heading.path }?.offset ?? targets.count
        guard let live = Node(heading.element), live.frame == heading.frame,
              title(heading.element, node: live) == key else { throw ControlError("The section changed. Try again.") }
        // Stay inside the heading's own column and stop at a sibling heading.
        // Linked headings are story titles, not section dividers.
        return targets[heading.offset..<limit].filter { label, _ in
            guard let web = label.web, web.sectionPath.starts(with: heading.path),
                  !web.navigation, let frame = label.frame else { return false }
            return frame.minY >= heading.frame.minY && !["find","more","readmore","viewall","seeall","share","comments"].contains(Self.key(label.name))
        }
    }
}

// Only collect byline evidence for explicit author requests, never during background scans.
struct AuthorLookup {
    let author: String
    let post: Bool
    private var matches = [(context: WebContext, frame: CGRect, profile: URL?)]()

    init?(_ name: String) {
        guard let m = name.wholeMatch(of: #/(?i)(tweet|post|article|story|headline) (?:by|from|written by) (.+)/#) else { return nil }
        author = Self.words(String(m.2))
        guard !author.isEmpty else { return nil }
        post = ["post", "tweet"].contains(m.1.lowercased())
    }

    private static func words(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split { !$0.isLetter && !$0.isNumber && $0 != "_" }.joined(separator: " ")
    }

    mutating func observe(_ node: Node, element: AXUIElement, context: WebContext, bounds: CGRect) {
        guard !context.navigation, node.allowed, node.role == "link" || node.rawRole == "AXStaticText",
              let frame = node.frame, frame.intersection(bounds).height > 2,
              let text = node.label?.name ?? (element.read("AXValue") as? String) ?? (element.read("AXTitle") as? String),
              text.count <= 120 else { return }
        let parts = text.split(whereSeparator: { "/·|:".contains($0) })
        guard let first = parts.first else { return }
        let line = Self.words(String(first))
        let name = line.replacing(#/^(?:written by|by) /#, with: "")
        guard name == author || name.hasPrefix(author + " "), name.split(separator: " ").count <= 6 else { return }
        let profile = node.role == "link" ? node.url : nil
        guard context.byline || line != name || (context.techmeme && text.contains("/")) ||
              (profile != nil && !context.heading && !context.story && (post || context.item != nil)) else { return }
        matches.append((context, frame, profile))
    }

    func select(_ labels: [ControlLabel]) throws -> Int {
        var found = [URL: Int]()
        for (index, label) in labels.enumerated() {
            guard let web = label.web, !web.navigation, !web.byline, let url = web.url,
                  let frame = label.frame else { continue }
            let path = url.pathComponents
            let status = path.count == 4 && ["status","statuses","posts"].contains(path[2])
            if post {
                guard status || (web.heading && web.item != nil) else { continue }
            } else if !(web.story || web.heading || (web.item != nil && !web.excluded && label.name.count > 25)) { continue }
            for mark in matches where mark.profile != url {
                if let profile = mark.profile, status {
                    guard profile.host == url.host, profile.pathComponents == Array(path.prefix(2)) else { continue }
                }
                if web.item != nil || mark.context.item != nil {
                    guard web.item == mark.context.item else { continue }
                } else {
                    guard frame.maxX > mark.frame.minX, frame.minX < mark.frame.maxX,
                          frame.minY >= mark.frame.minY - 6, frame.minY - mark.frame.maxY < 35 else { continue }
                }
                found[url] = index
            }
        }
        guard let index = found.values.first else {
            throw VisualLookup("I couldn’t match a visible \(post ? "post" : "article") to \(author). Try the full name or show grid.")
        }
        guard found.count == 1 else { throw ControlError("Several items match \(author). Say the headline or use the grid.") }
        return index
    }
}

struct ControlSnapshot: @unchecked Sendable {
    let window: WindowIdentity
    var targets: [(label: ControlLabel, element: AXUIElement)]
    let complete: Bool
    var page: AXUIElement?
    var pageURL: URL?
    var forPlanning = false
    var prefetched = false
    var excerpts = [String]()
    var focused: AXUIElement?
    var panels = [ScreenRegion: Int]()
    var icons = [(label: ControlLabel, element: AXUIElement)]()
    fileprivate var numbered = NumberedLinks()
    let created = ContinuousClock.now
}

struct MacControls {
    private let cached: ControlSnapshot?
    let app: AXUIElement
    let bundleID: String
    private let expected: WindowIdentity?
    private let chromium: Bool
    let browser: Bool

    init(pid: pid_t, expected: WindowIdentity? = nil, cached: ControlSnapshot? = nil) {
        self.cached = cached
        app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        self.expected = expected
        let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        bundleID = bundle
        chromium = ["com.google.Chrome", "com.microsoft.edgemac", "org.chromium.Chromium",
                    "company.thebrowser.Browser", "com.brave.Browser"].contains(bundle)
        browser = chromium || ["com.apple.Safari", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox"].contains(bundle)
    }

    func windowIdentity() throws -> WindowIdentity {
        try Task.checkCancellation()
        guard AXIsProcessTrusted() else { throw ControlError("Allow Accessibility in System Settings first.") }
        guard app.read("AXFrontmost") as? Bool == true,
              let window = asElement(app.read("AXFocusedWindow")) else {
            throw ControlError("Focus a window in the target app and try again.")
        }
        AXUIElementSetMessagingTimeout(window, 0.25)
        let identity = WindowIdentity(element: window, title: window.read("AXTitle") as? String,
                                      document: window.read("AXDocument") as? String)
        guard expected == nil || expected == identity else { throw ControlError("The active window or tab changed.") }
        return identity
    }

    func snapshot() throws -> ControlSnapshot {
        let window = try windowIdentity()
        return try scan(in: window)
    }

    func discover() throws -> [ControlLabel] {
        try snapshot().targets.map(\.label)
    }

    // Native Telegram exposes its composer as an unnamed multiline editor.
    // Search boxes, dialogs and the chat transcript are not draft destinations.
    func telegramComposer() throws -> AXUIElement {
        let window = try windowIdentity().element
        guard bundleID == "ru.keepcoder.Telegram", !IsSecureEventInputEnabled(),
              let root = Node(window), let bounds = root.frame, root.subrole == "AXStandardWindow",
              (window.read("AXSheets") as? [AXUIElement] ?? []).isEmpty else {
            throw ControlError("Open a conversation in Telegram for Mac first.")
        }
        var pending = root.children
        var matches = [AXUIElement]()
        var remaining = 1200
        while let element = pending.popLast() {
            try Task.checkCancellation()
            guard remaining > 0 else { throw ControlError("I couldn’t isolate the Telegram message box.") }
            remaining -= 1
            guard let node = Node(element) else { continue }
            if node.rawRole == "AXTextArea", node.allowed, node.subrole != "AXSearchField",
               let frame = node.frame, bounds.contains(frame), frame.width >= 100,
               bounds.maxY - frame.maxY < 65, frame.height < bounds.height * 0.45,
               asElement(element.read("AXWindow")) == window {
                matches.append(element)
            }
            if !["AXTable", "AXOutline", "AXList", "AXWebArea"].contains(node.rawRole) {
                pending.append(contentsOf: node.children)
            }
        }
        guard matches.count == 1, let field = matches.first else {
            throw ControlError("Open one chat with a visible Telegram message box.")
        }
        return field
    }

    @discardableResult func checkTypingTarget() throws -> AXUIElement {
        let window = try windowIdentity()
        guard !IsSecureEventInputEnabled() else { throw ControlError("Secure keyboard input is on.") }
        guard let field = asElement(app.read("AXFocusedUIElement")),
              let node = Node(field), node.role == "field" else {
            throw ControlError("No text box has focus. Click the field or name it.")
        }
        guard node.allowed else { throw ControlError("This field is protected or read-only.") }
        if bundleID == "com.apple.Spotlight" {
            guard node.subrole == "AXSearchField", field.read("AXFocused") as? Bool == true,
                  asElement(field.read("AXWindow")) == window.element else {
                throw ControlError("Spotlight’s search box lost focus.")
            }
        }
        return field
    }

    // Command-W may close a document. Only fall back to it in a known browser.
    func closeTabUsingMenu() throws -> Bool {
        _ = try windowIdentity()
        guard !IsSecureEventInputEnabled() else { throw ControlError("Secure keyboard input is on.") }
        if try pressFileCommand("command w") { return true }
        guard browser else { throw ControlError("This app has no available Close Tab command.") }
        return false
    }

    func closeWindow() throws {
        let window = try windowIdentity()
        guard let button = asElement(window.element.read("AXCloseButton")),
              button.read("AXEnabled") as? Bool != false, try windowIdentity() == window else {
            throw ControlError("This window has no available close button.")
        }
        try Task.checkCancellation()
        guard AXUIElementPerformAction(button, "AXPress" as CFString) == .success else {
            throw ControlError("Couldn’t confirm the window closed.")
        }
    }

    func clickInside(_ cell: CGRect, role: String, validate: (ControlLabel) throws -> Void) throws {
        let state = try scan(in: windowIdentity(), useCache: false)
        guard state.complete else { throw ControlError("I couldn’t check the whole cell. Zoom in and try again.") }
        let candidates = state.targets.filter { target in
            guard target.label.role == role, let frame = target.label.frame else { return false }
            let area = frame.intersection(cell)
            return area.width > 2 && area.height > 2
        }
        guard candidates.count == 1, let target = candidates.first else {
            throw ControlError(candidates.isEmpty ? "No visible \(role) in that cell." : "Several \(role)s in that cell. Zoom in or name one.")
        }
        try clickVisible(target, inside: cell, window: state.window, validate: validate)
    }

    func clickVisible(_ target: (label: ControlLabel, element: AXUIElement), inside cell: CGRect,
                              window: WindowIdentity, validate: (ControlLabel) throws -> Void) throws {
        guard let frame = target.label.frame else { throw ControlError("That target has no visible position.") }
        let area = frame.intersection(cell)
        let center = CGPoint(x: area.midX, y: area.midY)
        let firstLine = CGPoint(x: area.minX + min(10, area.width/2), y: area.minY + min(8, area.height/2))
        for (index, point) in [center, firstLine].enumerated() {
            if index > 0 && chromium {
                Thread.sleep(forTimeInterval: 0.025)
                try Task.checkCancellation()
            }
            guard let hit = atPoint(point, systemWide: true), hit.element == target.element,
                  hit.label.frame == frame, hit.label.name == target.label.name, hit.label.role == target.label.role,
                  target.label.web?.url == nil || hit.url == target.label.web?.url,
                  try windowIdentity() == window else { continue }
            try validate(hit.label)
            return try pressVerified(hit)
        }
        throw ControlError("The target moved or is covered. Try again.")
    }

    @discardableResult
    func click(_ name: String, reply: ClickChoices.Reply? = nil, after previous: ClickAnchor? = nil,
               validate: (ControlLabel) throws -> Void = { _ in }) throws -> ClickAnchor {
        func pointer() -> AXUIElement? {
            CGEvent(source: nil).flatMap { atPoint($0.location, systemWide: true)?.element }
        }
        if reply == nil, let author = AuthorLookup(name) {
            let state = try scan(in: windowIdentity(), linksOnly: true, author: author)
            guard state.complete, let target = state.targets.first else { throw ControlError("Couldn’t check all visible bylines. Try the grid.") }
            let anchor = ClickAnchor(target.label, target.element, in: state)
            try clickVisible(target, inside: .infinite, window: state.window, validate: validate)
            return anchor
        }
        if let spatial = SpatialClick(name), reply == nil {
            let state = try scan(in: windowIdentity(), useCache: false)
            let index = try spatial.select(in: state, previous: previous, pointer: pointer)
            let (label, element) = state.targets[index]
            let anchor = ClickAnchor(label, element, in: state)
            try applyScoped(label, element: element, in: state, request: ClickRequest(name), text: nil, validate: validate)
            return anchor
        }
        guard let reply else {
            return try perform(name, fieldOnly: false, validate: validate)
        }
        // A new page can contain exactly the same words in exactly the same places.
        let original = reply.choices
        let window = try windowIdentity()
        let changed = ControlError("The choices changed. Name the control again.")
        guard name == original.name, window == original.window, original.expires > .now else { throw changed }
        let state = try scan(in: window, useCache: false)
        guard state.complete, state.page == original.page, state.pageURL == original.pageURL,
              state.panels.isEmpty else { throw changed }
        let indices = ControlLabel.matchingIndices(name, among: state.targets.map(\.label), fieldOnly: false)
        guard let current = ClickChoices(name, matches: indices, in: state),
              current.options == original.options else { throw changed }
        var request = ClickRequest(name)
        let choice: ClickChoices.Option
        switch reply.reference {
        case .position(let index):
            guard current.options.indices.contains(index) else { throw changed }
            choice = current.options[index]
        case .beside(let caption):
            let rows = current.options.filter { RowReference.matches(caption, beside: $0.element) }
            guard rows.count == 1 else { throw ControlError("I couldn’t verify one matching row. Name the control again.") }
            request.beside = caption
            choice = rows[0]
        case .relative(let phrase):
            guard let spatial = SpatialClick(phrase) else { throw changed }
            let index = try spatial.select(in: state, previous: previous, choices: indices, pointer: pointer)
            guard let selected = current.options.first(where: { $0.element == state.targets[index].element }) else { throw changed }
            choice = selected
        }
        let anchor = ClickAnchor(choice.label, choice.element, in: state)
        try applyScoped(choice.label, element: choice.element, in: state, request: request,
                        text: nil, validate: validate)
        return anchor
    }

    /// Count anchors in the visible document, never toolbar controls. Use a fresh
    /// scan for positional requests because a scroll can change the ordinal.
    @discardableResult func clickLink(_ position: Int, all: Bool, visible: Bool = false, section: String? = nil) throws -> URL? {
        let window = try windowIdentity()
        let target = try rankedLink(position, all: all, visible: visible, section: section, in: window)
        try pressLink(target, in: window)
        return target.label.web?.url
    }

    private func rankedLink(_ position: Int, all: Bool, visible: Bool, section: String?,
                            in window: WindowIdentity) throws -> LinkTarget {
        let result = try scan(in: window, linksOnly: true, section: section)
        guard result.complete else {
            if section != nil { throw ControlError("I couldn’t verify the whole section. Bring its heading and stories into view.") }
            if result.numbered.detected { throw ControlError("The numbered list is still loading. Try again.") }
            throw VisualLookup(all ? "I couldn’t verify the page order. Try a link name." :
                "Enable Screen Recording in Sally Setup to locate headlines on long pages.")
        }
        let targets = result.targets
        if let section {
            let titles = targets.filter { $0.label.web?.heading == true || $0.label.web?.story == true }
            let links = titles.isEmpty ? targets.filter(Self.prominent) : titles
            var seen = Set<URL>()
            let ordered = links.sorted(by: Self.pageOrder).filter { link in
                link.label.web?.url.map { seen.insert($0).inserted } == true
            }
            guard position > 0, position <= ordered.count else {
                throw ControlError("I found \(ordered.count) visible headlines in “\(section)”.")
            }
            return ordered[position - 1]
        }
        let ordered = targets.filter { all || $0.label.web?.excluded == false }.sorted(by: Self.pageOrder)
        if !all && result.numbered.detected,
           let (index, marker) = try result.numbered.match(position, visible: visible, links: ordered.map(\.label)) {
            try marker.verify()
            return ordered[index]
        }
        let candidates = all ? ordered : try mainLinks(targets.filter { $0.label.web?.excluded == false })
        guard position > 0, position <= candidates.count else {
            throw ControlError("Found \(candidates.count) visible \(all ? "page" : "main") links. Scroll or say “show grid”.")
        }
        return candidates[position - 1]
    }

    private typealias LinkTarget = (label: ControlLabel, element: AXUIElement)

    // Native reading order preserves the lead story when headlines are in columns
    // at different heights. Use geometry for flat links without semantic structure.
    private func mainLinks(_ links: [LinkTarget]) throws -> [LinkTarget] {
        let main = links.filter { $0.label.web?.primary == true }
        let content = main.isEmpty ? links : main
        let headings = content.filter { $0.label.web?.heading == true }
        let titles: [LinkTarget]
        if content.contains(where: { $0.label.web?.techmeme == true }) {
            titles = content.filter { $0.label.web?.story == true }.sorted(by: Self.pageOrder)
        } else if headings.count >= 2 {
            titles = headings
        } else if let features = featureLinks(in: main) {
            titles = features
        } else if let cards = cardTitles(in: links, before: main.first?.label.frame?.minY) {
            titles = cards
        } else if !headings.isEmpty {
            titles = headings
        } else {
            let ordered = content.sorted(by: Self.pageOrder)
            let prominent = ordered.filter(Self.prominent)
            let column = prominent.count >= 2 ? prominent : ordered
            let frames = column.compactMap { $0.label.frame }
            guard let first = frames.first, !main.isEmpty || prominent.count >= 2,
                  frames.allSatisfy({ abs($0.minX - first.minX) < 18 }),
                  zip(frames, frames.dropFirst()).allSatisfy({ $0.maxY <= $1.minY }) else {
                throw VisualLookup("No clear headline order. Enable Screen Recording in Sally Setup.")
            }
            titles = column
        }
        var seen = Set<URL>()
        return titles.filter { $0.label.web?.url.map { seen.insert($0).inserted } ?? false }
    }

    private static func pageOrder(_ lhs: LinkTarget, _ rhs: LinkTarget) -> Bool {
        guard let a = lhs.label.frame, let b = rhs.label.frame else { return false }
        return a.minY == b.minY ? a.minX < b.minX : a.minY < b.minY
    }

    private static func prominent(_ link: LinkTarget) -> Bool {
        guard let frame = link.label.frame else { return false }
        return link.label.name.count >= 20 && frame.width >= 140 && frame.height >= 12
    }

    // A linked card can wrap several other links. Only its outer destination
    // belongs in the feed, even when a snippet includes another long title.
    private func featureLinks(in main: [LinkTarget]) -> [LinkTarget]? {
        let large = main.filter { Self.prominent($0) && ($0.label.frame?.height ?? 0) >= 32 }
        guard (2...64).contains(large.count) else { return nil }
        let outer = large.filter { link in
            guard let frame = link.label.frame else { return false }
            return !large.contains { other in
                guard other.element != link.element, let enclosing = other.label.frame,
                      enclosing.height > frame.height * 1.5 else { return false }
                return enclosing.insetBy(dx: -1, dy: -1).contains(frame)
            }
        }
        return outer.count >= 2 && outer.count < large.count ? outer : nil
    }

    private func cardTitles(in links: [LinkTarget], before mainTop: CGFloat?) -> [LinkTarget]? {
        // Prefer repeated image/title pairs or a single prominent title per card.
        // A list of menu entries or related tags alone is insufficient evidence.
        let items = links.filter { $0.label.web?.item != nil }
        let groups = Dictionary(grouping: items, by: { $0.label.web?.item })
        var selected = Set<AXUIElement>()
        for group in groups.values {
            let marked = group.filter { $0.label.web?.heading == true }
            let prominent = group.filter(Self.prominent)
            let choices = marked.isEmpty ? prominent : marked
            guard let first = choices.first, let url = first.label.web?.url else { continue }
            if let mainTop, first.label.web?.primary != true {
                guard let frame = first.label.frame, frame.minY < mainTop,
                      group.filter({ $0.label.web?.url == url }).count > 1 else { continue }
            }
            guard choices.allSatisfy({ $0.label.web?.url == url }) else { return nil }
            selected.insert(first.element)
        }
        guard selected.count >= 2 else { return nil }
        return items.filter { selected.contains($0.element) }
    }

    private func pressLink(_ target: (ControlLabel, AXUIElement), in window: WindowIdentity) throws {
        let (label, element) = target
        guard try windowIdentity() == window, let live = Node(element), live.role == "link",
              live.label?.name == label.name, live.frame == label.frame, live.url == label.web?.url else {
            throw ControlError("The page changed. Ask again to use the current order.")
        }
        try activateLink(element, label: label, url: live.url, in: window)
    }

    // Chromium can acknowledge AXPress even when it does not implement that action.
    // Choose one dispatch method before acting. Never retry an attempted press.
    private func activateLink(_ element: AXUIElement, label: ControlLabel, url: URL?,
                              in window: WindowIdentity, point: CGPoint? = nil) throws {
        try Task.checkCancellation()
        var names: CFArray?
        if !browser || (AXUIElementCopyActionNames(element, &names) == .success &&
                        (names as? [String])?.contains("AXPress") == true) {
            guard AXUIElementPerformAction(element, "AXPress" as CFString) == .success else {
                throw ControlError("Couldn’t verify that link. Check the page before retrying.")
            }
            return
        }
        try postClick(at: linkPoint(element, label: label, url: url, in: window, point: point))
    }

    // Resolve a fresh link and check the topmost element before any alternative gesture.
    func linkLocation(_ position: Int, all: Bool, visible: Bool, section: String?) throws -> (CGPoint, URL) {
        guard browser else { throw ControlError("Focus a web browser first.") }
        let window = try windowIdentity()
        let target = try rankedLink(position, all: all, visible: visible, section: section, in: window)
        guard let url = target.label.web?.url, ["http","https"].contains(url.scheme?.lowercased()),
              url.host != nil, url.user == nil, url.password == nil else {
            throw ControlError("Choose a visible web link with an address.")
        }
        return (try linkPoint(target.element, label: target.label, url: url, in: window, point: nil), url)
    }

    private func linkPoint(_ element: AXUIElement, label: ControlLabel, url: URL?,
                           in window: WindowIdentity, point: CGPoint?) throws -> CGPoint {
        guard let frame = label.frame, !frame.isEmpty else { throw ControlError("The link has no visible position.") }
        // A wrapped link's bounding box includes the gaps between its lines.
        // Chromium can report the link at that midpoint but deliver the click
        // to the surrounding paragraph. Prefer a point inside the first line.
        let points = point.map { [$0] } ?? [
            CGPoint(x: frame.minX + min(16, frame.width / 2), y: frame.minY + min(10, frame.height / 2)),
            CGPoint(x: frame.midX, y: frame.minY + min(10, frame.height / 2)),
            CGPoint(x: frame.midX, y: frame.midY)
        ]
        for p in points {
            guard let hit = atPoint(p, systemWide: true), hit.element == element, hit.url == url,
                  hit.label.name == label.name, hit.label.frame == frame, try windowIdentity() == window else { continue }
            return p
        }
        throw ControlError("The link moved or is covered. Bring it into view and try again.")
    }

    func postClick(at point: CGPoint, count: Int = 1, right: Bool = false, flags: CGEventFlags = []) throws {
        try Task.checkCancellation()
        guard !IsSecureEventInputEnabled(),
              let down = CGEvent(mouseEventSource: nil, mouseType: right ? .rightMouseDown : .leftMouseDown, mouseCursorPosition: point, mouseButton: right ? .right : .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: right ? .rightMouseUp : .leftMouseUp, mouseCursorPosition: point, mouseButton: right ? .right : .left)
        else { throw ControlError("Can’t click safely right now.") }
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            event.setIntegerValueField(.eventSourceUserData, value: 0x53414C59)
            event.post(tap: .cghidEventTap)
        }
    }

    private static func isTechmeme(_ host: String?) -> Bool {
        host == "techmeme.com" || host?.hasSuffix(".techmeme.com") == true
    }

    func focus(_ name: String) throws {
        try perform(name, fieldOnly: true)
    }

    func fill(_ name: String, with value: String) throws {
        try perform(name, fieldOnly: true, text: value)
    }

    @discardableResult
    private func perform(_ name: String, fieldOnly: Bool, text: String? = nil,
                         validate: (ControlLabel) throws -> Void = { _ in }) throws -> ClickAnchor {
        let window = try windowIdentity()
        let request = ClickRequest(name)
        // A dialog may have appeared since a partial transcript prefetched the page.
        let dialogAction = ["cancel", "close", "ok", "continue", "save", "dismiss"].contains(name.lowercased())
        var result = try scan(in: window, useCache: !request.scoped && (!dialogAction || cached?.panels[.dialog] != nil))
        // A partial transcript can precede a redraw, overlay or replaced control.
        // Refresh before dispatch only. Never repeat a possibly delivered action.
        if result.prefetched {
            let candidates = result.targets.filter { !fieldOnly || !browser || $0.label.onPage }
            let match = try? ControlLabel.index(of: name, among: candidates.map(\.label), fieldOnly: fieldOnly)
            let current = match.map { candidates[$0] }
            // A new dialog or menu can leave the old control uncovered, but it takes keyboard focus.
            let refocused = asElement(app.read("AXFocusedUIElement")) != result.focused
            if refocused || !result.complete || !result.panels.isEmpty || current.map({ candidate in
                guard let frame = candidate.label.frame, !frame.isEmpty,
                      let hit = atPoint(CGPoint(x: frame.midX, y: frame.midY),
                                        fieldOnly: candidate.label.role == "field", systemWide: true) else { return false }
                return hit.element == candidate.element && hit.label.frame == frame && hit.label.name == candidate.label.name
            }) != true {
                result = try scan(in: window, useCache: false)
            }
        }
        if !fieldOnly, ControlColour(request.name) != nil {
            guard let lookup = IconLookup(request, state: result) else {
                throw ControlError("I couldn’t isolate the coloured controls. Name the panel or use the grid.")
            }
            throw lookup
        }
        if !fieldOnly, !result.icons.isEmpty, let lookup = IconLookup(request, state: result) {
            throw lookup
        }
        if request.scoped || result.panels[.dialog] != nil || (!fieldOnly && result.panels[.dropdown] != nil) {
            return try performScoped(request, in: result, fieldOnly: fieldOnly, text: text, validate: validate)
        }
        let targets = result.targets.filter { !fieldOnly || !browser || $0.label.onPage }
        let index: Int
        do { index = try ControlLabel.index(of: name, among: targets.map(\.label), fieldOnly: fieldOnly) }
        catch where !result.complete {
            throw VisualLookup("I couldn’t isolate “\(name)” in the visible area. Scroll it into view or enable Screen Recording.")
        }
        catch let error as ControlError where !fieldOnly && !error.matches.isEmpty {
            if let choices = ClickChoices(name, matches: error.matches, in: result) { throw choices }
            throw error
        }
        catch where !fieldOnly { throw VisualLookup(error.localizedDescription) }
        let (label, element) = targets[index]
        try validate(label)
        let anchor = ClickAnchor(label, element, in: result)

        if !fieldOnly, label.web?.logo != nil, ControlLabel.logoRequest(name) != nil {
            try clickVisible(targets[index], inside: .infinite, window: window, validate: validate)
            return anchor
        }
        if browser, !fieldOnly, label.onPage, ControlLabel.isDisclosure(ControlLabel.requestedLabel(name)) {
            guard ["button", "link"].contains(label.role) else { throw ControlError("That caption isn’t a button or link.") }
            guard result.complete, let frame = label.frame,
                  let hit = atPoint(CGPoint(x: frame.midX, y: frame.midY), systemWide: true),
                  hit.element == element, hit.label.name == label.name, hit.label.frame == frame else {
                throw VisualLookup("I couldn’t verify the visible button. Enable Screen Recording to check its caption.")
            }
            try pressVerified(hit)
            return anchor
        }

        // Incomplete name results can only drive an independently verified navigation
        // control or a field that already has focus. Never infer an ordinal from them.
        if !result.complete {
            if label.role == "field" {
                guard asElement(app.read("AXFocusedUIElement")) == element else {
                    throw VisualLookup("I couldn’t verify the field. Enable Screen Recording or focus it first.")
                }
            } else {
                guard let frame = label.frame, label.onPage, label.web?.navigation == true,
                      let hit = atPoint(CGPoint(x: frame.midX, y: frame.midY)),
                      hit.element == element, hit.label.name == label.name else {
                    throw VisualLookup("Enable Screen Recording in Sally Setup to find this control on long pages.")
                }
                try pressVerified(hit)
                return anchor
            }
        }
        try apply(label, element: element, window: window, name: name, text: text)
        return anchor
    }

    private func performScoped(_ request: ClickRequest, in result: ControlSnapshot, fieldOnly: Bool,
                               text: String?, validate: (ControlLabel) throws -> Void) throws -> ClickAnchor {
        guard result.complete else { throw ControlError("I couldn’t check the whole panel. Point at the control and say “click here”.") }
        var candidates = result.targets
        if fieldOnly { candidates.removeAll { $0.label.role != "field" || (browser && !$0.label.onPage) } }
        if let caption = request.beside {
            guard !fieldOnly else { throw ControlError("Please name the field directly.") }
            candidates = candidates.filter { ControlLabel.navigationMatch($0.label.name, requested: request.name) }
            guard candidates.count <= 24 else { throw ControlError("Too many matching rows. Scroll to a smaller list.") }
            candidates = candidates.filter { RowReference.matches(caption, beside: $0.element) }
            guard candidates.count == 1 else { throw ControlError("I couldn’t verify one matching row. Point at the button and say “click here”.") }
        }
        let index = try request.select(candidates.map(\.label), panels: result.panels, fieldOnly: fieldOnly)
        let (label, element) = candidates[index]
        let anchor = ClickAnchor(label, element, in: result)
        try applyScoped(label, element: element, in: result, request: request, text: text, validate: validate)
        return anchor
    }

    private func applyScoped(_ label: ControlLabel, element: AXUIElement, in result: ControlSnapshot,
                             request: ClickRequest, text: String?, validate: (ControlLabel) throws -> Void) throws {
        try validate(label)
        guard let frame = label.frame, frame.width > 1, frame.height > 1,
              let hit = atPoint(CGPoint(x: frame.midX, y: frame.midY), fieldOnly: label.role == "field", systemWide: true),
              hit.element == element, hit.label.name == label.name, hit.label.role == label.role,
              hit.label.aliases == label.aliases, hit.label.frame == frame,
              try windowIdentity() == result.window else {
            throw ControlError("That control moved or is covered. Bring the panel into view and try again.")
        }
        let region = label.region ?? (label.onPage ? .page : nil)
        if label.role == "field" {
            guard region != nil, currentRegion(of: element, in: result.window.element) == region else {
                throw ControlError("The field changed panels. Try again.")
            }
            try apply(label, element: element, window: result.window, name: request.name, text: text)
        } else {
            try pressVerified(hit, region: region, beside: request.beside)
        }
    }

    func taskSnapshot(forPlanner: Bool = false) throws -> ControlSnapshot {
        if forPlanner, let cached, cached.forPlanning, ContinuousClock.now - cached.created < .milliseconds(450),
           try cached.window == windowIdentity() { return cached }
        var state = try forPlanner ? scan(in: windowIdentity(), planning: true) : snapshot()
        guard forPlanner || state.complete else { throw ControlError("Show a smaller section of the form and try again.") }
        if browser || state.page != nil {
            state.targets = state.targets.filter { $0.label.onPage && $0.label.web?.nested != true }
        }
        if state.panels[.dialog] != nil, !reachesPage(state) { state.targets.removeAll { $0.label.region != .dialog } }
        if forPlanner {
            state.forPlanning = true
            state.focused = asElement(app.read("AXFocusedUIElement"))
            guard try windowIdentity() == state.window else { throw ControlError("The window changed during the scan.") }
        }
        return state
    }

    /// A web page can show a popup, such as a delivery notice, that leaves the rest of the page usable.
    /// The page counts as covered when none of a few controls spread across it can be reached.
    private func reachesPage(_ state: ControlSnapshot) -> Bool {
        guard state.targets.contains(where: { $0.label.region == .dialog && $0.label.onPage }) else { return false }
        let behind = state.targets.filter {
            $0.label.region != .dialog && $0.label.onPage && ["link", "button"].contains($0.label.role) && $0.label.frame?.isEmpty == false
        }
        return stride(from: 0, to: behind.count, by: max(1, behind.count / 8)).contains { index in
            let (label, element) = behind[index]
            return label.frame.map { atPoint(CGPoint(x: $0.midX, y: $0.midY))?.element == element } ?? false
        }
    }

    func taskValue(_ element: AXUIElement, label: ControlLabel) throws -> AnyObject? {
        guard let current = Node(element), current.allowed, current.label?.name == label.name,
              current.role == label.role, current.label?.fieldNames == label.fieldNames else {
            throw ControlError("The target changed. Check the page before continuing.")
        }
        return element.read("AXValue")
    }

    func applyTask(_ state: ControlSnapshot, index: Int, text: String?, expectedValue: AnyObject?) throws {
        let (label, element) = state.targets[index]
        let live = try taskValue(element, label: label)
        guard (live as? NSObject) == (expectedValue as? NSObject) else {
            throw ControlError("The page or field changed. Stopped before acting.")
        }
        try pressTaskControl(state, index: index, text: text)
    }

    func pressTaskControl(_ state: ControlSnapshot, index: Int, text: String? = nil) throws {
        let (label, element) = state.targets[index]
        if let page = state.page {
            guard let node = Node(page), node.url == state.pageURL else { throw ControlError("Page changed.") }
        }
        try apply(label, element: element, window: state.window, name: label.name, text: text)
    }

    func apply(_ label: ControlLabel, element: AXUIElement, window: WindowIdentity,
                       name: String, text: String?) throws {
        func validate() throws {
            guard try windowIdentity() == window, let live = Node(element),
                  live.label?.name == label.name, live.label?.aliases == label.aliases, live.label?.expanded == label.expanded, live.role == label.role else {
                throw ControlError("The control changed while preparing this command.")
            }
            try Task.checkCancellation()
        }

        try validate()
        if label.role == "link" {
            return try activateLink(element, label: label, url: label.web?.url ?? Node(element)?.url, in: window)
        }
        if label.role != "field" {
            return try pressOnce(element, label: label)
        }
        if asElement(app.read("AXFocusedUIElement")) != element {
            try Task.checkCancellation()
            guard AXUIElementSetAttributeValue(element, "AXFocused" as CFString, kCFBooleanTrue) == .success else {
                throw ControlError("This app did not allow focus on “\(name)”.")
            }
        }
        guard try awaitChange({ asElement(app.read("AXFocusedUIElement")) == element }),
              !IsSecureEventInputEnabled() else {
            throw ControlError("Could not verify focus on “\(name)”.")
        }
        guard let text else { return }
        try validate()
        guard asElement(app.read("AXFocusedUIElement")) == element, !IsSecureEventInputEnabled(),
              AXUIElementSetAttributeValue(element, "AXValue" as CFString, text as CFString) == .success,
              try awaitChange({ element.read("AXValue") as? String == text }) else {
            throw ControlError("Could not verify “\(name)”. Check the field before continuing.")
        }
    }

    // Browser renderers can acknowledge a mutation before the updated tree arrives.
    func awaitChange(timeout: TimeInterval = 0.15, _ isReady: () -> Bool) throws -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while !isReady() {
            try Task.checkCancellation()
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return true
    }

    // Chromium exposes page contents on demand to assistive clients.
    func enablePageAccess() throws {
        guard chromium else { return wakeElectron() }
        // Ask for the application role so Chromium exposes its native accessibility tree.
        _ = app.read("AXRole")
        if app.read("AXEnhancedUserInterface") as? Bool != true {
            try Task.checkCancellation()
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    private static let awake = Mutex(Set<pid_t>())

    /// Slack and other Electron apps describe only an empty frame until asked. The content takes
    /// about two seconds to appear, so ask when listening starts. The flag never reads back as set.
    private func wakeElectron() {
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success, Self.awake.withLock({ $0.insert(pid).inserted }),
              let bundle = NSRunningApplication(processIdentifier: pid)?.bundleURL,
              FileManager.default.fileExists(atPath: bundle.path + "/Contents/Frameworks/Electron Framework.framework") else { return }
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    func scan(in window: WindowIdentity, linksOnly: Bool = false, planning: Bool = false, useCache: Bool = true,
              section: String? = nil, budget: TimeInterval = 1.2, author: AuthorLookup? = nil, overlaysOnly: Bool = false) throws -> ControlSnapshot {
        var author = author
        if useCache, !planning, !linksOnly, let cached, !cached.forPlanning, cached.window == window, ContinuousClock.now - cached.created < .milliseconds(1200) {
            return cached
        }
        try enablePageAccess()
        var pending = [(window.element, CGRect.infinite, WebContext?.none, ScreenRegion?.none)]
        var panels = [ScreenRegion: Int]()
        var seen = Set<AXUIElement>()
        var targets = [(ControlLabel, AXUIElement)]()
        var icons = [(ControlLabel, AXUIElement)]()
        var page: AXUIElement?
        var pageURL: URL?
        var excerpts = [String]()
        var thumbnailURLs = Set<URL>()
        var numbered = NumberedLinks()
        var headings = [SectionHeading]()
        if linksOnly { numbered.beginPage(window.document.flatMap(URL.init(string:))) }
        var pruned = 0
        let deadline = ProcessInfo.processInfo.systemUptime + budget
        while let (element, bounds, parent, inherited) = pending.popLast() {
            try Task.checkCancellation()
            guard seen.count - pruned < 2000, ProcessInfo.processInfo.systemUptime < deadline else {
                return ControlSnapshot(window: window, targets: targets, complete: false, page: page, pageURL: pageURL, excerpts: excerpts, panels: panels, numbered: numbered)
            }
            guard seen.insert(element).inserted, let node = Node(element) else { continue }
            // Long news pages expose thousands of descendants clamped to a
            // one-pixel edge. Skip those branches before they exhaust the scan.
            if overlaysOnly, parent != nil {
                if ["AXStaticText","AXImage","AXLink","AXLineBreak"].contains(node.rawRole) || node.role == "field" { continue }
                if let rect = node.frame, rect.width > 0, rect.height <= 1,
                   rect.minY >= bounds.maxY - 1 || rect.maxY <= bounds.minY + 1 {
                    pruned += 1
                    continue
                }
            }
            // Browser trees contain entire articles and virtualized lists below the viewport.
            // Skip their descendants for every scan, including speech prefetch and form entry.
            if let frame = node.frame, !frame.isEmpty, !bounds.intersects(frame),
               ["AXGroup","AXLink","AXHeading","AXListItem","AXRow","AXCell","AXList","AXTable"].contains(node.rawRole) {
                continue
            }
            // Chrome clamps offscreen descendants to one-pixel strips along the viewport.
            if parent != nil, (linksOnly || node.role == "button" || node.role == "link"),
               let frame = node.frame, frame.width > 0, frame.height <= 1,
               frame.minY >= bounds.maxY - 1 || frame.maxY <= bounds.minY + 1 { continue }
            var context = parent
            var region = inherited
            if linksOnly {
                if node.rawRole == "AXWebArea" {
                    if parent != nil { continue }
                    numbered.beginPage(node.url)
                    let host = node.url?.host ?? window.document.flatMap { URL(string: $0)?.host }
                    context = WebContext(techmeme: Self.isTechmeme(host) || (host == nil && window.title?.hasPrefix("Techmeme") == true))
                }
                context?.visit(node, id: seen.count)
                if let context { author?.observe(node, element: element, context: context, bounds: bounds) }
                if let section, context != nil {
                    if node.rawRole == "AXGroup" { context?.sectionPath.append(seen.count) }
                    if node.rawRole == "AXHeading" || node.subrole == "AXLandmarkRegion",
                       let frame = node.frame, frame.intersection(bounds).height > 2,
                       node.rawRole != "AXHeading" || !node.children.prefix(4).contains(where: { $0.read("AXRole") as? String == "AXLink" }) {
                        let name = SectionHeading.title(element, node: node)
                        if !name.isEmpty, node.rawRole == "AXHeading" || name == SectionHeading.key(section) {
                            headings.append(SectionHeading(element: element, frame: frame,
                                path: context?.sectionPath ?? [], offset: targets.count, name: name))
                        }
                    }
                }
                if let context { numbered.observe(element, node: node, context: context, bounds: bounds) }
                // Chrome can flatten HTML class information. Techmeme's story
                // thumbnail and headline share a destination, unlike source and social links.
                if context?.techmeme == true, node.role == "link", let url = node.url,
                   let first = node.children.first, node.label == nil || (node.frame?.width ?? 0) <= 170,
                   first.read("AXRole") as? String == "AXImage" {
                    thumbnailURLs.insert(url)
                    continue
                }
                if node.role == "link", var web = context, var label = node.label, let frame = label.frame,
                   frame.width > 1, frame.height > 1, bounds.contains(CGPoint(x: frame.midX, y: frame.midY)),
                   let url = node.url, ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                    web.url = url
                    if web.techmeme {
                        let paired = thumbnailURLs.contains(url) && label.name.count > 30
                        web.story = !Self.isTechmeme(url.host) && (web.story || paired)
                    } else if !web.heading, node.children.prefix(3).contains(where: { $0.read("AXRole") as? String == "AXHeading" }) {
                        web.heading = true
                    }
                    label.web = web
                    targets.append((label, element))
                }
            } else {
                // Chromium exposes its nonmodal toolbar infobar as an alert dialog.
                // It is outside the page and must not hide every web control.
                if chromium, parent == nil, node.subrole == "AXApplicationAlertDialog",
                   element.read("AXTitle") as? String == "Infobar",
                   element.read("AXModal") as? Bool != true {
                    region = .toolbar
                } else if let area = ScreenRegion.container(node) {
                    if area.transient, let frame = node.frame, frame.isEmpty || !bounds.intersects(frame) { continue }
                    if area.transient { panels[area, default: 0] += 1 }
                    if inherited?.transient != true || area == .dialog { region = area }
                }
                if node.rawRole == "AXWebArea" {
                    if page == nil { page = element; pageURL = node.url }
                    context = WebContext(nested: parent != nil || page != element)
                }
                if ["AXLandmarkNavigation", "AXLandmarkBanner", "AXTabGroup", "AXMenuBar"].contains(node.subrole) {
                    context?.navigation = true
                }
                if var label = node.label, label.frame.map({ !$0.isEmpty && bounds.intersects($0) }) ?? true {
                    label.onPage = context != nil
                    label.region = region
                    label.web = context
                    if label.role == "link", context?.nested == false, let url = node.url {
                        if planning { label.web?.url = url }
                        let header = region == .header || context?.navigation == true
                        if header || label.name.localizedCaseInsensitiveContains("home") ||
                            label.name.localizedCaseInsensitiveContains("logo") {
                            if let brand = ControlLabel.logoBrand(label.name, url: url, header: header) {
                                label.web?.logo = brand
                                label.web?.url = url
                            }
                        }
                    }
                    targets.append((label, element))
                } else if !planning, context?.nested != true, node.unnamedButton,
                          let frame = node.frame, bounds.contains(frame) {
                    icons.append((ControlLabel(name: "", role: "button", web: context,
                                               onPage: context != nil, region: region, frame: frame), element))
                }
            }
            if planning {
                // Never descend into editors or protected fields to extract their contents.
                if node.role == "field" || !node.allowed { continue }
                if node.rawRole == "AXStaticText", excerpts.count < 36,
                   (!browser || context != nil), context?.nested != true,
                   let frame = node.frame, !frame.isEmpty, bounds.intersects(frame),
                   let text = (element.read("AXValue") ?? element.read("AXTitle")) as? String,
                   !text.isEmpty { excerpts.append(String(text.prefix(160))) }
            }
            if ["AXStaticText", "AXImage", "AXLineBreak", "AXScrollBar"].contains(node.rawRole) { continue }
            if linksOnly && (node.role == "link" || node.role == "field") { continue }
            var clip = bounds
            if ["AXWindow", "AXScrollArea", "AXWebArea"].contains(node.rawRole),
               let frame = node.frame, !frame.isEmpty {
                clip = bounds.intersection(frame)
            }
            guard !clip.isEmpty else { continue }
            pending.append(contentsOf: node.children.reversed().map { ($0, clip, context, region) })
        }
        if let author {
            let index = try author.select(targets.map { $0.0 })
            targets = [targets[index]]
        }
        if let section { targets = try SectionHeading.links(targets, under: section, headings: headings) }
        return ControlSnapshot(window: window, targets: targets, complete: true, page: page, pageURL: pageURL, excerpts: excerpts, panels: panels, icons: icons, numbered: numbered)
    }
}

func asElement(_ value: AnyObject?) -> AXUIElement? {
    guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

extension AXUIElement {
    func read(_ name: String) -> AnyObject? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &result) == .success else { return nil }
        return result
    }
}

/// Fetch metadata in one round trip per node. Never include field contents in discovery.
struct Node {
    private static let attributes = ["AXRole", "AXSubrole", "AXEnabled", "AXTitle", "AXDescription",
                                "AXPlaceholderValue", "AXTitleUIElement", "AXPosition", "AXSize", "AXChildren",
                                "AXProtectedContent", "AXVisibleChildren", "AXURL", "AXDOMClassList", "AXDOMIdentifier", "AXReadOnly", "AXHelp", "AXExpanded"]
    private let values: [String: AnyObject]
    private let groupButton: Bool
    private let element: AXUIElement

    init?(_ element: AXUIElement) {
        self.element = element
        AXUIElementSetMessagingTimeout(element, 0.25)
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, Self.attributes as CFArray, [], &result) == .success,
              let values = result as? [AnyObject], values.count == Self.attributes.count else { return nil }
        let metadata = Dictionary(uniqueKeysWithValues: zip(Self.attributes, values))
        self.values = metadata
        // Custom web views often expose icon buttons as a group with a tooltip.
        // A hint alone never makes a container actionable.
        if metadata["AXRole"] as? String == "AXGroup",
           ["AXHelp", "AXTitle", "AXDescription"].contains(where: { key in
               guard let name = metadata[key] as? String, !name.isEmpty, name.count <= 100 else { return false }
               return key == "AXHelp" || AppCommand(caption: name) != nil || AppCommand.toggleNames.contains(name.lowercased())
           }) {
            var actions: CFArray?
            groupButton = AXUIElementCopyActionNames(element, &actions) == .success &&
                (actions as? [String])?.contains("AXPress") == true
        } else { groupButton = false }
    }

    var classes: [String] { values["AXDOMClassList"] as? [String] ?? [] }
    var url: URL? {
        if let url = values["AXURL"] as? URL { return url }
        return (values["AXURL"] as? String).flatMap(URL.init(string:))
    }
    var rawRole: String { values["AXRole"] as? String ?? "" }
    var subrole: String { values["AXSubrole"] as? String ?? "" }
    var children: [AXUIElement] {
        if let visible = values["AXVisibleChildren"] as? [AXUIElement], !visible.isEmpty { return visible }
        return values["AXChildren"] as? [AXUIElement] ?? []
    }
    var allowed: Bool {
        guard subrole != "AXSecureTextField", values["AXProtectedContent"] as? Bool != true,
              values["AXEnabled"] as? Bool != false else { return false }
        guard role == "field" else { return true }
        guard values["AXReadOnly"] as? Bool != true else { return false }
        return !names.contains {
            let label = $0.lowercased().filter(\.isLetter)
            return label.contains("password") || label.contains("passcode")
        }
    }

    var role: String? {
        switch rawRole {
        case "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField": "field"
        case "AXButton", "AXDisclosureTriangle": "button"
        case "AXGroup" where groupButton: "button"
        case "AXRadioButton": subrole == "AXTabButton" ? "tab" : "radio"
        case "AXCheckBox": subrole == "AXSwitch" ? "switch" : "checkbox"
        case "AXLink": "link"
        case "AXTab": "tab"
        case "AXMenuButton", "AXPopUpButton", "AXMenuItem", "AXMenuBarItem", "AXListBoxOption": "menu"
        default: nil
        }
    }

    var frame: CGRect? {
        guard let point = values["AXPosition"], let extent = values["AXSize"],
              CFGetTypeID(point) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(point as! AXValue, .cgPoint, &position),
              AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    var unnamedButton: Bool {
        guard rawRole == "AXButton", subrole.isEmpty || subrole == "AXUnknown", allowed,
              let frame, (14...88).contains(frame.width), (14...88).contains(frame.height),
              (0.65...1.6).contains(frame.width / frame.height) else { return false }
        return label == nil
    }

    fileprivate var names: [String] {
        var names = [values["AXTitle"], values["AXDescription"]].compactMap { $0 as? String }
        if let title = asElement(values["AXTitleUIElement"]), title.read("AXRole") as? String == "AXStaticText",
           let text = title.read("AXValue") as? String { names.append(text) }
        if role == "link" || role == "tab" || role == "button" {
            if names.allSatisfy({ $0.isEmpty }) {
                for child in children.prefix(4) where child.read("AXRole") as? String == "AXStaticText" {
                    if let text = child.read("AXValue") as? String { names.append(text) }
                }
            }
        }
        if let placeholder = values["AXPlaceholderValue"] as? String { names.append(placeholder) }
        if role == "button", let help = values["AXHelp"] as? String, !help.isEmpty, help.count <= 100,
           !names.contains(help) { names.append(help) }
        if (rawRole == "AXButton" || rawRole == "AXLink"), names.allSatisfy(\.isEmpty), children.count == 1,
           let image = children.first, image.read("AXRole") as? String == "AXImage" {
            for key in ["AXDescription", "AXTitle", "AXHelp"] {
                if let description = image.read(key) as? String, !description.isEmpty, description.count <= 100 {
                    names.append(description)
                }
            }
        }
        // Read state only for an identified toggle. The derived action participates
        // in the same live alias check as a tooltip, including just before AXPress.
        if role == "button", let title = names.first(where: { !$0.isEmpty }),
           AppCommand.toggleNames.contains(title.lowercased()),
           let state = element.read("AXValueDescription") as? String {
            switch state.lowercased() {
            case "playing": names.append("Pause")
            case "paused": names.append("Play")
            default: break
            }
        }
        if role == "field" {
            if rawRole == "AXSearchField" || subrole == "AXSearchField" { names.append("Search") }
            if let identifier = values["AXDOMIdentifier"] as? String, identifier.count <= 80 { names.append(identifier) }
        }
        return names
    }

    var label: ControlLabel? {
        guard let role, allowed else { return nil }
        let names = self.names
        guard let name = names.lazy.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: { !$0.isEmpty && $0.count <= (role == "link" ? 2048 : 140) }) ?? (role == "field" ? "Input box" : nil) else { return nil }
        return ControlLabel(name: name, role: role, fieldNames: role == "field" ? names : [],
                            aliases: role == "field" ? [] : names.filter { $0 != name && !$0.isEmpty },
                            expanded: role == "button" ? values["AXExpanded"] as? Bool : nil, frame: frame)
    }

    // A clickable div can be a group with a static caption and no button role.
    // Only inspect the hit-tested group. Do not query actions on every page node.
    func pressableGroup(_ element: AXUIElement, caption: String) -> ControlLabel? {
        guard rawRole == "AXGroup", allowed, let frame, !frame.isEmpty,
              (1...4).contains(children.count) else { return nil }
        var actions: CFArray?
        guard AXUIElementCopyActionNames(element, &actions) == .success,
              (actions as? [String])?.contains("AXPress") == true else { return nil }
        var pieces = [String]()
        for child in children {
            switch child.read("AXRole") as? String {
            case "AXStaticText":
                guard let text = child.read("AXValue") as? String else { return nil }
                pieces.append(text)
            case "AXImage": continue
            default: return nil
            }
        }
        let title = pieces.joined(separator: " ")
        guard ControlLabel.navigationMatch(title, requested: caption) else { return nil }
        return ControlLabel(name: title, role: "button", aliases: names, frame: frame)
    }
}

extension MacControls {
    func windowFrame() throws -> CGRect {
        let window = try windowIdentity()
        try checkScreenAccess()
        guard let frame = Node(window.element)?.frame else { throw ControlError("This window can’t be captured right now.") }
        return frame
    }

    func checkScreenAccess() throws {
        try Task.checkCancellation()
        guard AXIsProcessTrusted(), app.read("AXFrontmost") as? Bool == true,
              !IsSecureEventInputEnabled() else { throw ControlError("This screen can’t be captured right now.") }
        if let field = asElement(app.read("AXFocusedUIElement")), let node = Node(field),
           node.role == "field", !node.allowed {
            throw ControlError("Move focus out of the protected field before using screen context.")
        }
    }
}

extension MacControls {
    /// Use File menu actions without crawling the page. Only fall back before dispatch.
    func pressFileCommand(_ keys: String) throws -> Bool {
        let names = ["command t": "New Tab", "command n": "New Window", "command w": "Close Tab"]
        guard let title = names[keys] else { return false }
        return try pressMenu("File", title: title)
    }

    func pressMenu(_ name: String, title: String) throws -> Bool {
        func match(_ title: String, among entries: [AXUIElement]) -> AXUIElement? {
            let normalized = title.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".… "))
            let hits = entries.filter {
                guard let text = $0.read("AXTitle") as? String else { return false }
                return text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".… ")) == normalized
            }
            return hits.count == 1 ? hits.first : nil
        }
        guard let bar = asElement(app.read("AXMenuBar")),
              let menus = bar.read("AXChildren") as? [AXUIElement],
              let root = match(name, among: menus),
              let menu = (root.read("AXChildren") as? [AXUIElement])?.first,
              let items = menu.read("AXChildren") as? [AXUIElement],
              let item = match(title, among: items) else { return false }
        try Task.checkCancellation()
        guard app.read("AXFrontmost") as? Bool == true, item.read("AXEnabled") as? Bool != false else {
            throw ControlError("Focus the app first. “\(title)” is unavailable.")
        }
        if expected != nil { _ = try windowIdentity() }
        guard AXUIElementPerformAction(item, "AXPress" as CFString) == .success else {
            throw ControlError("Couldn’t verify “\(title)”. Check the app before retrying.")
        }
        return true
    }
}

extension MacControls {
    // Called only after verifying System Settings and reviewing the requested state.
    func setBluetooth(_ enabled: Bool) throws -> Bool {
        let window = try windowIdentity()
        let result = try scan(in: window)
        guard result.complete else { throw ControlError("I couldn’t verify the Bluetooth switch in Settings.") }
        let matches = result.targets.filter {
            ["switch", "checkbox"].contains($0.label.role) && $0.label.name.lowercased() == "bluetooth"
        }
        guard matches.count == 1, let element = matches.first?.element,
              let current = element.read("AXValue") as? NSNumber, [0,1].contains(current.intValue) else { return false }
        if current.boolValue == enabled { return true }
        var expected = matches[0].label
        expected.region = nil
        guard try windowIdentity() == window, Node(element)?.label == expected,
              element.read("AXValue") as? NSNumber == current else { throw ControlError("The Bluetooth switch changed.") }
        try Task.checkCancellation()
        guard AXUIElementPerformAction(element, "AXPress" as CFString) == .success else {
            throw ControlError("macOS did not accept the Bluetooth change.")
        }
        for _ in 0..<30 {
            try Task.checkCancellation()
            if (element.read("AXValue") as? NSNumber)?.intValue == (enabled ? 1 : 0) { return true }
            Thread.sleep(forTimeInterval: 0.05)
        }
        throw ControlError("Check Bluetooth settings. The change couldn’t be verified.")
    }
}

struct VisibleControl: @unchecked Sendable {
    func matchesCurrentCaption(_ requested: String) -> Bool {
        guard let brand = ControlLabel.logoRequest(requested) else {
            return ControlLabel.navigationMatch(label.name, requested: requested)
        }
        guard label.role == "link", let url, ["http","https"].contains(url.scheme?.lowercased() ?? ""),
              let current = ControlLabel.logoBrand(label.name, url: url, header: true) else { return false }
        return !brand.isEmpty && (brand == current || "the" + brand == current)
    }

    let label: ControlLabel
    let element: AXUIElement
    var line: CGRect
    fileprivate let point: CGPoint
    fileprivate let url: URL?
}

extension MacControls {
    func cursorContext() throws -> String? {
        guard let point = CGEvent(source: nil)?.location else { return nil }
        // Report the actual surface under the pointer even if it belongs to a
        // different application. This read-only hit test never redirects clicks.
        var hit: AXUIElement?
        var owner: pid_t = 0
        if AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
           let element = hit, AXUIElementGetPid(element, &owner) == .success, AXUIElementCreateApplication(owner) != app,
           let other = NSRunningApplication(processIdentifier: owner) {
            let name = other.localizedName ?? "Another app"
            if let label = Node(element)?.label { return "\(name) · \(label.role) \(label.name.prefix(120))" }
            return name
        }
        let frame = try windowFrame()
        guard frame.width > 0, frame.height > 0, frame.contains(point) else { return nil }
        let x = Int((point.x - frame.minX) * 100 / frame.width)
        let y = Int((point.y - frame.minY) * 100 / frame.height)
        try enablePageAccess()
        var description = "Pointer \(x)% from left, \(y)% from top of window"
        if let hit = atPoint(point, systemWide: true) ?? atPoint(point, fieldOnly: true, systemWide: true),
           asElement(hit.element.read("AXWindow")) == (try windowIdentity()).element {
            description += " over \(hit.label.role) \(hit.label.name.prefix(120))"
        }
        return description
    }

    // Use a system hit test so a covering window cannot redirect a click to
    // the document underneath. Accessibility and CGEvent use global display points.
    func clickCursorLink(location: () -> CGPoint? = { CGEvent(source: nil)?.location }) throws {
        let window = try windowIdentity()
        try enablePageAccess()
        guard let point = location(), let hit = atPoint(point, systemWide: true),
              hit.label.role == "link", let url = hit.url,
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
              asElement(hit.element.read("AXWindow")) == window.element else {
            throw ControlError("Point at a web link in the active window and try again.")
        }
        guard let current = location(), let live = atPoint(current, systemWide: true),
              live.element == hit.element, live.label == hit.label, live.url == hit.url,
              try windowIdentity() == window else {
            throw ControlError("The pointer or page moved. Point at the link and try again.")
        }
        try activateLink(live.element, label: live.label, url: live.url, in: window, point: current)
    }

    // OCR locates text only. Never send an unchecked coordinate click.
    func atPoint(_ point: CGPoint, fieldOnly: Bool = false, systemWide: Bool = false,
                         printed: String? = nil) -> VisibleControl? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide ? AXUIElementCreateSystemWide() : app, Float(point.x), Float(point.y), &hit) == .success else { return nil }
        for _ in 0..<6 {
            guard let element = hit, let node = Node(element) else { return nil }
            if var label = node.label ?? printed.flatMap({ node.pressableGroup(element, caption: $0) }) {
                guard label.frame?.contains(point) == true else { return nil }
                if fieldOnly {
                    guard label.role == "field" else { return nil }
                    if browser {
                        label.onPage = isWebElement(element)
                        guard label.onPage else { return nil }
                    }
                } else if !["link", "button", "menu", "tab"].contains(label.role) { return nil }
                return VisibleControl(label: label, element: element, line: .zero, point: point, url: node.url)
            }
            hit = asElement(element.read("AXParent"))
        }
        return nil
    }

    func resolveField(_ name: String, text: String?, lines: [CGRect]) throws {
        let window = try windowIdentity()
        var fields = [VisibleControl]()
        var seen = Set<AXUIElement>()
        for line in lines.prefix(100) {
            try Task.checkCancellation()
            guard let field = atPoint(CGPoint(x: line.midX, y: line.midY), fieldOnly: true),
                  seen.insert(field.element).inserted else { continue }
            fields.append(field)
        }
        let index = try ControlLabel.index(of: name, among: fields.map(\.label), fieldOnly: true)
        let field = fields[index]
        guard let live = atPoint(field.point, fieldOnly: true), live.element == field.element,
              live.label == field.label else { throw ControlError("The field moved. Try again.") }
        try apply(field.label, element: field.element, window: window, name: name, text: text)
    }

    func visibleControls(at lines: [(text: String, frame: CGRect)], named name: String?) throws -> [VisibleControl] {
        _ = try windowIdentity()
        var seen = Set<AXUIElement>()
        var results = [VisibleControl]()
        let requested = name.map(ControlLabel.requestedLabel)
        let exact = requested.map { label in lines.filter { ControlLabel.printedMatch($0.text, requested: label) } } ?? []
        if let requested, (ControlLabel.isDisclosure(requested) || ControlLabel.logoRequest(requested) != nil),
           exact.isEmpty { return [] }
        for (_, line) in (exact.isEmpty ? lines : exact).prefix(150) {
            let point = CGPoint(x: line.midX, y: line.midY)
            try Task.checkCancellation()
            guard var hit = atPoint(point, printed: exact.isEmpty ? nil : requested), !seen.contains(hit.element) else { continue }
            if let requested {
                let native = hit.matchesCurrentCaption(requested)
                if ControlLabel.logoRequest(requested) != nil && !native { continue }
                guard native || (!exact.isEmpty && hit.label.frame?.insetBy(dx: -4, dy: -4).contains(line) == true) else { continue }
            } else {
                guard hit.label.role == "link", let url = hit.url, ["http","https"].contains(url.scheme?.lowercased() ?? "") else { continue }
            }
            hit.line = line
            seen.insert(hit.element)
            results.append(hit)
        }
        return results
    }

    func pressVerified(_ selected: VisibleControl, region: ScreenRegion? = nil, beside: String? = nil) throws {
        let window = try windowIdentity()
        // Chromium's first hit can be a geometric estimate under an overlay.
        // Let the renderer answer the initial hit test before validating it.
        if chromium, selected.label.role == "button" {
            Thread.sleep(forTimeInterval: 0.025)
            try Task.checkCancellation()
        }
        guard let live = atPoint(selected.point, systemWide: browser || region != nil || beside != nil, printed: selected.label.name),
              live.element == selected.element else {
            throw ControlError("The control moved or is covered. Bring it into view and try again.")
        }
        guard live.label == selected.label, live.url == selected.url else {
            throw ControlError("The label or link changed. Name the control again.")
        }
        guard !browser || asElement(live.element.read("AXWindow")) == window.element else {
            throw ControlError("The browser lost track of the window. Try again.")
        }
        if let region, currentRegion(of: live.element, in: window.element) != region {
            throw ControlError("The control changed areas. Name its location again.")
        }
        if let beside, !RowReference.matches(beside, beside: live.element) {
            throw ControlError("The row changed. Name the row again.")
        }
        guard try windowIdentity() == window else { throw ControlError("The active window changed.") }
        if live.label.role == "link" {
            return try activateLink(live.element, label: live.label, url: live.url, in: window, point: selected.point)
        }
        // Chrome can acknowledge AXPress without activating a web button.
        // Pick the dispatch once. Never retry an attempted press as a click.
        var actions: CFArray?
        if chromium, live.label.role == "button", !live.label.name.isEmpty,
           live.element.read("AXRole") as? String == "AXButton",
           AXUIElementCopyActionNames(live.element, &actions) == .success,
           let names = actions as? [String], !names.contains("AXPress"), isWebElement(live.element) {
            guard try windowIdentity() == window else { throw ControlError("The active window changed.") }
            return try postClick(at: selected.point)
        }
        try pressOnce(live.element, label: live.label)
    }

    // AXPress success acknowledges delivery. When macOS exposes binary state,
    // wait for the transition without ever sending a second press.
    private func pressOnce(_ element: AXUIElement, label: ControlLabel) throws {
        let toggle = label.role == "switch" || label.role == "checkbox"
        let before = toggle ? element.read("AXValue") as? NSNumber : nil
        try Task.checkCancellation()
        guard AXUIElementPerformAction(element, "AXPress" as CFString) == .success else {
            throw ControlError("Couldn’t confirm the click. Check the page before retrying.")
        }
        if let before, [0, 1].contains(before.intValue) {
            guard try awaitChange(timeout: 0.35, {
                (element.read("AXValue") as? NSNumber)?.intValue == 1 - before.intValue
            }) else {
                throw ControlError("Pressed once but couldn’t verify the state changed. Check the control.")
            }
        }
    }

    func pressIcon(_ lookup: IconLookup, index: Int, state: ControlSnapshot, validate: (ControlLabel) throws -> Void) throws -> ClickAnchor {
        let (label, element) = lookup.candidates[index]
        let changed = ControlError("That icon changed or is covered. Name it again.")
        guard state.complete, state.window == lookup.state.window, state.page == lookup.state.page,
              state.pageURL == lookup.state.pageURL, state.panels == lookup.state.panels,
              let fresh = IconLookup(lookup.request, state: state),
              fresh.candidates.elementsEqual(lookup.candidates, by: { $0.label == $1.label && $0.element == $1.element }) else { throw changed }
        if !label.name.isEmpty {
            let anchor = ClickAnchor(label, element, in: state)
            var live = label
            live.web?.url = anchor.link
            try clickVisible((live, element), inside: .infinite, window: state.window, validate: validate)
            return anchor
        }
        guard let frame = label.frame, let node = Node(element), node.unnamedButton, node.frame == frame,
              asElement(element.read("AXWindow")) == state.window.element,
              currentRegion(of: element, in: state.window.element) == (label.region ?? (label.onPage ? .page : nil)) else {
            throw changed
        }
        var actions: CFArray?
        var hit: AXUIElement?
        guard AXUIElementCopyActionNames(element, &actions) == .success,
              (actions as? [String])?.contains("AXPress") == true,
              AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(frame.midX), Float(frame.midY), &hit) == .success,
              let hit, hit == element || (hit.read("AXRole") as? String == "AXImage" && asElement(hit.read("AXParent")) == element),
              try windowIdentity() == state.window, !IsSecureEventInputEnabled() else { throw changed }
        guard AXUIElementPerformAction(element, "AXPress" as CFString) == .success else {
            throw ControlError("Couldn’t confirm the icon press. Check the window before retrying.")
        }
        return ClickAnchor(label, element, in: state)
    }

    private func currentRegion(of element: AXUIElement, in window: AXUIElement) -> ScreenRegion? {
        var current: AXUIElement? = element
        var region: ScreenRegion?
        var onPage = false
        for _ in 0..<48 {
            guard let item = current, let node = Node(item) else { return nil }
            if let area = ScreenRegion.container(node), region == nil || area.transient { region = area }
            if node.rawRole == "AXWebArea" { onPage = true }
            if item == window { return region ?? (onPage ? .page : nil) }
            current = asElement(item.read("AXParent"))
        }
        return nil
    }
}

extension MacControls {
    // A page can label an input “Address and search bar”. Require the native
    // toolbar in this window before writing anything, even after Command-L.
    private func addressBar(in window: WindowIdentity) -> AXUIElement? {
        guard let field = asElement(app.read("AXFocusedUIElement")),
              Node(field)?.label?.isAddressBar == true else { return nil }
        var current = field
        var toolbar = false
        for _ in 0..<16 {
            guard let parent = asElement(current.read("AXParent")) else { return nil }
            if parent == window.element { return toolbar ? field : nil }
            switch parent.read("AXRole") as? String {
            case "AXToolbar": toolbar = true
            case "AXWebArea", "AXSheet", "AXDialog", "AXWindow", nil: return nil
            default: break
            }
            current = parent
        }
        return nil
    }

    func findInPage(_ text: String, sendKey: (String) throws -> Void) throws {
        guard browser, !IsSecureEventInputEnabled() else { throw ControlError("Focus a browser window first.") }
        let window = try windowIdentity()
        try enablePageAccess()
        try sendKey("command f")
        func findBox() -> AXUIElement? {
            guard let field = asElement(app.read("AXFocusedUIElement")), let node = Node(field),
                  node.allowed, node.role == "field", !isWebElement(field),
                  node.label?.isAddressBar != true,
                  let owner = asElement(field.read("AXWindow")) else { return nil }
            let named = node.names.contains { $0.caseInsensitiveCompare("find") == .orderedSame }
            if owner == window.element {
                return named || node.subrole == "AXSearchField" || node.rawRole == "AXSearchField" ? field : nil
            }
            // Chromium presents Find in a separate floating AXWindow over the page.
            guard chromium, named, let bounds = Node(window.element)?.frame, let box = node.frame,
                  bounds.contains(box), box.midY < bounds.midY else { return nil }
            var ancestor = asElement(field.read("AXParent"))
            for _ in 0..<12 {
                guard let item = ancestor else { return nil }
                if item == owner { return field }
                guard item.read("AXRole") as? String == "AXGroup" else { return nil }
                ancestor = asElement(item.read("AXParent"))
            }
            return nil
        }
        guard try awaitChange(timeout: 0.45, { findBox() != nil }), let field = findBox(),
              try windowIdentity() == window, !IsSecureEventInputEnabled(),
              AXUIElementSetAttributeValue(field, "AXValue" as CFString, text as CFString) == .success,
              try awaitChange({ field.read("AXValue") as? String == text }),
              findBox() == field, try windowIdentity() == window else {
            throw ControlError("Couldn’t verify the browser’s Find box. No page form was submitted.")
        }
    }

    func search(_ query: String, sendKey: (String) throws -> Void) throws {
        guard browser, !IsSecureEventInputEnabled(), !query.trimmingCharacters(in: .whitespaces).isEmpty,
              query.utf8.count <= 4096, query.rangeOfCharacter(from: .controlCharacters) == nil,
              !query.unicodeScalars.contains(where: { $0.properties.isBidiControl }) else {
            throw ControlError("Use a browser window and a single line of search terms.")
        }
        // A URL, hostname or scheme in the omnibox could navigate instead of searching.
        var entry = query
        if query.contains(#/^[^\s]*[.:\/\\@。．｡]|^\d+$/#) {
            var url = URLComponents(string: "https://www.google.com/search")
            url?.queryItems = [URLQueryItem(name: "q", value: query)]
            guard let encoded = url?.string else { throw ControlError("Couldn’t encode the search terms.") }
            entry = encoded.replacingOccurrences(of: "+", with: "%2B")
        }
        try updateAddress(submit: true, sendKey: sendKey) { _ in entry }
    }

    func updateAddress(submit: Bool, sendKey: (String) throws -> Void,
                       transform: (String) throws -> String) throws {
        guard browser, !IsSecureEventInputEnabled() else { throw ControlError("Focus a browser window first.") }
        let window = try windowIdentity()
        try enablePageAccess()
        var field = addressBar(in: window)
        if field == nil {
            try sendKey("command l")
            _ = try awaitChange(timeout: 0.35) {
                field = addressBar(in: window)
                return field != nil
            }
        }
        guard let field, try windowIdentity() == window, !IsSecureEventInputEnabled(),
              asElement(app.read("AXFocusedUIElement")) == field else {
            throw ControlError("Couldn’t verify the browser address bar. Focus it and try again.")
        }
        let original = field.read("AXValue") as? String ?? ""
        // Repeating an edit with “and press Enter” may find its result already in
        // the toolbar. Accept only an exact match against the loaded document.
        let alreadyEdited = window.document.flatMap { try? transform($0) } == original
        let entry = alreadyEdited ? original : try transform(original)
        guard try windowIdentity() == window, addressBar(in: window) == field,
              (field.read("AXValue") as? String ?? "") == original, !IsSecureEventInputEnabled(),
              original == entry || AXUIElementSetAttributeValue(field, "AXValue" as CFString, entry as CFString) == .success,
              try awaitChange({ field.read("AXValue") as? String == entry }),
              try windowIdentity() == window, addressBar(in: window) == field,
              field.read("AXValue") as? String == entry, !IsSecureEventInputEnabled() else {
            throw ControlError("The address bar or its text changed. Nothing was submitted.")
        }
        if submit { try sendKey("return") }
    }

    func searchReady(_ query: String) throws -> Bool {
        guard let document = try windowIdentity().document, let url = URL(string: document),
              ["http", "https"].contains(url.scheme),
              Self.searchTerms(url, names: ["q", "p", "query", "text", "wd"]) == query else { return false }
        return try pageReady(url)
    }

    private static func searchTerms(_ url: URL, names: Set<String> = ["q"]) -> String? {
        let normalized = url.absoluteString.replacingOccurrences(of: "+", with: "%20")
        let items = URLComponents(string: normalized)?.queryItems?.filter { names.contains($0.name) }
        return items?.count == 1 ? items?.first?.value : nil
    }

    // Browser activation can precede navigation. Check the actual web area before
    // dispatching a dependent step, without walking the contents of the document.
    func pageReady(_ destination: URL) throws -> Bool {
        func queryMatches(_ url: URL) -> Bool {
            if destination.query == nil || destination.query == url.query { return true }
            // Search redirects can add browser parameters and encode spaces with plus signs.
            guard destination.host == "www.google.com", destination.path == "/search" else { return false }
            guard let expected = Self.searchTerms(destination) else { return false }
            return Self.searchTerms(url) == expected
        }
        let window = try windowIdentity()
        try enablePageAccess()
        var stack = [window.element]
        var seen = Set<AXUIElement>()
        while let item = stack.popLast(), seen.count < 400 {
            try Task.checkCancellation()
            guard seen.insert(item).inserted, let node = Node(item) else { continue }
            if node.rawRole == "AXWebArea" {
                guard let url = node.url ?? window.document.flatMap(URL.init(string:)),
                      let host = url.host, let wanted = destination.host,
                      host.lowercased().replacing(#/^www\./#, with: "") == wanted.lowercased().replacing(#/^www\./#, with: "") ||
                        (host.lowercased() == "news.ycombinator.com" && NumberedLinks.isHackerNews(destination)),
                      url.port == destination.port, url.path == destination.path || ["/",""].contains(url.path) && ["/",""].contains(destination.path),
                      queryMatches(url),
                      item.read("AXLoaded") as? Bool != false, item.read("AXBusy") as? Bool != true,
                      !node.children.isEmpty else { continue }
                return true
            }
            if ["AXToolbar","AXTabGroup","AXMenuBar","AXButton","AXStaticText"].contains(node.rawRole) { continue }
            stack.append(contentsOf: node.children.reversed())
        }
        return false
    }
}

/// Bind both turns of a dictation to one editable element, even across a tab switch.
struct InputDestination: @unchecked Sendable {
    let window: WindowIdentity
    fileprivate let element: AXUIElement
    let name: String
    fileprivate let requiresPage: Bool
}

extension MacControls {
    func prepareInput(named name: String?, point: CGPoint?, preferred: String? = nil) throws -> InputDestination {
        let window = try windowIdentity()
        guard !IsSecureEventInputEnabled() else { throw ControlError("Secure input is on.") }
        // Keep the caret and selection intact. An explicitly focused browser
        // address bar is valid for ordinary text, never for inferred profile data.
        if name == nil, preferred == nil, let focused = asElement(app.read("AXFocusedUIElement")),
           let node = Node(focused), node.role == "field" {
            guard node.allowed else { throw ControlError("This field is protected or read-only.") }
            return InputDestination(window: window, element: focused, name: node.label?.name ?? "Text field",
                                    requiresPage: browser && isWebElement(focused))
        }
        try enablePageAccess()
        let field: AXUIElement
        if let name {
            field = try perform(name, fieldOnly: true).element
        } else {
            let focused = asElement(app.read("AXFocusedUIElement"))
            if let focused, let node = Node(focused), node.role == "field",
               !browser || isWebElement(focused) {
                guard node.allowed else { throw ControlError("This field is protected or read-only.") }
                field = focused
            } else if let point, let hit = atPoint(point, fieldOnly: true, systemWide: true),
                      asElement(hit.element.read("AXWindow")) == window.element {
                field = hit.element
            } else {
                let result = try scan(in: window)
                let fields = result.targets.filter { $0.label.role == "field" && (!browser || $0.label.onPage) }
                let eligible = fields.filter { item in
                    guard let preferred else { return true }
                    let names = preferred == "Full name" ? ["Full name", "Name"] : [preferred]
                    return names.contains { (try? ControlLabel.index(of: $0, among: [item.label], fieldOnly: true)) != nil }
                }
                guard result.complete, eligible.count == 1, let only = eligible.first else {
                    throw ControlError("Point at the box or name it, for example “fill username with Sam”.")
                }
                field = only.element
            }
            guard let label = Node(field)?.label, label.role == "field" else { throw ControlError("Choose an editable field.") }
            try apply(label, element: field, window: window, name: label.name, text: nil)
        }
        guard try windowIdentity() == window, asElement(app.read("AXFocusedUIElement")) == field,
              let label = Node(field)?.label, label.role == "field",
              !browser || isWebElement(field) else { throw ControlError("Couldn’t verify the input box.") }
        return InputDestination(window: window, element: field, name: label.name, requiresPage: browser)
    }

    func verifyInput(_ destination: InputDestination) throws {
        guard try windowIdentity() == destination.window, !IsSecureEventInputEnabled(),
              asElement(app.read("AXFocusedUIElement")) == destination.element,
              let node = Node(destination.element), node.role == "field", node.allowed,
              !destination.requiresPage || isWebElement(destination.element) else {
            throw ControlError("The input box changed. Stopped dictation.")
        }
    }

    func isWebElement(_ element: AXUIElement) -> Bool {
        var ancestor = asElement(element.read("AXParent"))
        for _ in 0..<32 {
            guard let current = ancestor else { break }
            if current.read("AXRole") as? String == "AXWebArea" { return true }
            ancestor = asElement(current.read("AXParent"))
        }
        return false
    }
}

extension MacControls {
    private func targetsEditor(pageOnly: Bool) throws -> Bool {
        guard let field = asElement(app.read("AXFocusedUIElement")), let node = Node(field),
              node.role == "field" else { return false }
        guard node.allowed else { throw ControlError("Move focus out of the protected field first.") }
        if pageOnly { return false }
        if !browser { return true }
        // The omnibox and site search often receive focus automatically.
        return (node.rawRole == "AXTextArea" || field.read("AXMultiline") as? Bool == true) &&
            isWebElement(field) && (field.read("AXValue") as? String)?.contains(where: { !$0.isWhitespace }) == true
    }

    // Field contents stay local to this explicit selection. AX offsets count UTF-16 units.
    func selectParagraph(_ index: Int, pageOnly: Bool, extend: (() throws -> Void)? = nil) throws {
        let window = try windowIdentity()
        try enablePageAccess()
        if try targetsEditor(pageOnly: pageOnly) { return try selectText("", paragraph: index) }
        let block = try paragraphBlock(index, in: window, reveal: index > 0)
        try highlight(block, in: window, extend: extend)
    }

    func selectText(_ request: String, paragraph: Int? = nil) throws {
        try enablePageAccess()
        if let span = TextSpan(request), browser, try !targetsEditor(pageOnly: span.pageOnly) {
            return try selectPageSpan(span, in: windowIdentity())
        }
        _ = try editorSelection(request, paragraph: paragraph)
    }

    func editorSelection(_ request: String, paragraph: Int? = nil,
                         locate: ((String) throws -> NSRange)? = nil) throws -> (AXUIElement, String, NSRange) {
        let window = try windowIdentity()
        try enablePageAccess()
        let span = TextSpan(request)
        try checkTypingTarget()
        guard let field = asElement(app.read("AXFocusedUIElement")), Node(field)?.allowed == true,
              let text = field.read("AXValue") as? String, !text.isEmpty, text.utf8.count <= 1_000_000 else {
            throw ControlError("Focus an editable text box with text first.")
        }
        func selection() -> NSRange? {
            var value = CFRange()
            guard let raw = field.read("AXSelectedTextRange"), CFGetTypeID(raw) == AXValueGetTypeID(),
                  AXValueGetValue(raw as! AXValue, .cfRange, &value), value.location >= 0, value.length >= 0,
                  value.location <= text.utf16.count, value.length <= text.utf16.count - value.location else { return nil }
            return NSRange(location: value.location, length: value.length)
        }
        let original = selection()
        let scope = try (paragraph ?? span?.paragraph).map { try Self.paragraphRange($0, in: text) }
        let range: NSRange
        if let locate {
            guard original != nil, Node(field)?.label?.isAddressBar != true else {
                throw ControlError("Focus an editable field or name the address bar explicitly.")
            }
            range = try locate(text)
        } else if let span {
            guard let match = try span.range(in: text, scope: scope) else {
                throw ControlError("I couldn’t find that range in the editor.")
            }
            range = match
        } else {
            range = try scope ?? Self.textRange(request, text: text, caret: original?.location)
        }
        var value = CFRange(location: range.location, length: range.length)
        guard let axRange = AXValueCreate(.cfRange, &value), try windowIdentity() == window,
              asElement(app.read("AXFocusedUIElement")) == field, !IsSecureEventInputEnabled(),
              Node(field)?.allowed == true, selection() == original, field.read("AXValue") as? String == text else {
            throw ControlError("Text or selection changed. Try again.")
        }
        try Task.checkCancellation()
        guard AXUIElementSetAttributeValue(field, "AXSelectedTextRange" as CFString, axRange) == .success,
              try awaitChange({ selection() == range }), asElement(app.read("AXFocusedUIElement")) == field else {
            throw ControlError("This app didn’t confirm the selection. Try “select all” or a keyboard shortcut.")
        }
        guard try windowIdentity() == window, try checkTypingTarget() == field,
              field.read("AXValue") as? String == text, selection() == range else {
            throw ControlError("The selection changed. Try again.")
        }
        return (field, text, range)
    }

    private static func paragraphRange(_ index: Int, in text: String) throws -> NSRange {
        let source = text as NSString
        var count = 0
        var result: NSRange?
        source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: .byParagraphs) { part, range, _, stop in
            guard let part, !part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            count += 1
            if index == -1 || count == index { result = range }
            if count == index { stop.pointee = true }
        }
        guard let result else { throw ControlError("That paragraph isn’t in the focused editor.") }
        return result
    }

    static func textRange(_ request: String, text: String, caret: Int?) throws -> NSRange {
        let target = request.lowercased().replacing(#/^the /#, with: "")
        if let match = target.wholeMatch(of: #/(?:(this|current|last|previous|next|first) )?(?:(\d+|one|two|three|four|five|six|seven|eight|nine|ten) )?(word|sentence|paragraph|line|character)s?/#) {
            guard let caret else { throw ControlError("Place the insertion point in the text first.") }
            let number = String(match.2 ?? "one")
            let count = Int(number) ?? ["one","two","three","four","five","six","seven","eight","nine","ten"].firstIndex(of: number).map { $0 + 1 } ?? 0
            guard (1...100).contains(count) else { throw ControlError("Select between 1 and 100 units.") }
            let unit: NSString.EnumerationOptions = switch match.3 {
            case "sentence": .bySentences
            case "line": .byLines
            case "paragraph": .byParagraphs
            case "character": .byComposedCharacterSequences
            default: .byWords
            }
            var ranges = [NSRange]()
            let source = text as NSString
            source.enumerateSubstrings(in: NSRange(location: 0, length: source.length),
                                       options: [unit, .substringNotRequired]) { _, range, _, _ in
                ranges.append(range)
            }
            let start: Int
            switch match.1 {
            case "first": start = 0
            case "last", "previous": start = (ranges.firstIndex { $0.location >= caret } ?? ranges.count) - count
            case "next": start = ranges.firstIndex { $0.location >= caret } ?? ranges.count
            default: start = ranges.lastIndex { $0.location <= caret } ?? 0
            }
            guard start >= 0, start + count <= ranges.count else { throw ControlError("Not enough text at the insertion point.") }
            return NSUnionRange(ranges[start], ranges[start + count - 1])
        }
        let phrase = request.replacing(#/(?i)^(?:the )?(?:words?|phrase|text) +/#, with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "“”\" "))
        guard !phrase.isEmpty, let found = text.range(of: phrase, options: .caseInsensitive) else {
            throw ControlError("Couldn’t find those words in the focused text box.")
        }
        guard text.range(of: phrase, options: .caseInsensitive, range: found.upperBound..<text.endIndex) == nil else {
            throw ControlError("Those words appear several times. Include more of the phrase.")
        }
        return NSRange(found, in: text)
    }
}

extension MacControls {
    private struct ParagraphBlock {
        let page: AXUIElement
        let frame: CGRect
        let viewport: CGRect
        let priority: Int
        let group: AXUIElement?
        var lastFrame: CGRect
        var linkOnly: Bool
        var runs: [(element: AXUIElement, text: String)]
        var text: String { MacControls.normalize(runs.map(\.text).joined(separator: " ")) }
        var belowFold: Bool { frame.minY >= viewport.maxY - 1 }

        func containsText(_ value: String) -> Bool {
            let content = MacControls.normalize(value)
            return content == text || content == MacControls.normalize(runs.map(\.text).joined())
        }

        var isBodyText: Bool {
            let text = self.text
            guard text.utf8.count <= 64_000, text.contains(where: \.isLetter) else { return false }
            if text.count < 130, text.contains(MacControls.attribution), !text.hasSuffix(".") { return false }
            if let end = text.last, ".!?。！？".contains(end) { return true }
            let words = text.split(separator: " ").count
            return (text.count >= 40 && words >= 5) || (priority >= 1 && text.count >= 8 && words >= 2)
        }

        // A lead photo can precede the headline. Some publishers flatten
        // the standfirst, author and sharing strip into unlabelled groups.
        static func trimHeader(_ blocks: inout [Self], from article: Int, headline: (index: Int, confirmed: Bool)) {
            var start = headline.index
            let intro = blocks[start...].prefix(6)
            if let share = intro.firstIndex(where: { $0.linkOnly && ["share","share article","share this article"].contains($0.text.lowercased()) }),
               intro[..<share].contains(where: { $0.linkOnly && $0.text.count < 70 }) {
                start = share + 1
                while start < blocks.count && blocks[start].linkOnly { start += 1 }
            } else if !headline.confirmed {
                // Chrome can omit heading levels. In that case a subheading
                // alone is insufficient reason to discard earlier prose.
                return
            }
            blocks.removeSubrange(article..<start)
        }
    }

    // Match semantic CSS tokens, including generated CSS module suffixes.
    private static let paragraphExclusions = #/(?i)(?:^|[-_])(?:byline|author|dateline|timestamp|meta(?:data)?|breadcrumbs?|sidebar|side-bar|(?:fig(?:ure)?|image|photo)?caption|(?:photo|image|video)[-_]?credit|player|track-title|ad|advertisement|sponsored|pagination|cookie-banner|related-stories|subhead|article-?summary)(?:[-_]|$)/#
    private static let articleIntro = #/(?i)(?:^|[-_])(?:standfirst|subheadline|dek|deck)(?:[-_]|$)/#
    private static let articleBody = #/(?i)(?:^|[-_])(?:article|story|post|entry)[-_]?(?:body|content|text)(?:[-_]|$)/#
    private static let attribution = #/^(?:[Bb]y (?:[a-z]+ ){0,3}\p{Lu}|(?:Posted|Published|Updated|Last updated) (?:on |at |\d|[A-Z]))/#

    private static func isDigestHeading(_ node: Node) -> Bool {
        guard let child = node.children.first, child.read("AXRole") as? String == "AXStaticText",
              let text = (child.read("AXValue") ?? child.read("AXTitle")) as? String else { return false }
        return ["in short", "at a glance", "key points", "key takeaways", "what to know", "summary"]
            .contains(text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines)))
    }

    private static func normalize(_ text: String) -> String {
        text.replacing(#/\s+/#, with: " ").replacing(#/ +(?=[,.;:!?])/#, with: "").trimmingCharacters(in: .whitespaces)
    }

    func pageParagraph(_ index: Int) throws -> String {
        try paragraphBlock(index, in: windowIdentity()).text
    }

    /// Use the same visible text runs for both copying and selecting a paragraph.
    private func paragraphBlock(_ index: Int, in window: WindowIdentity, reveal: Bool = false) throws -> ParagraphBlock {
        let sorted = try pageBlocks(in: window, includeBelow: reveal)
        let offset = index == -1 ? sorted.count - 1 : index - 1
        guard sorted.indices.contains(offset) else {
            throw ControlError("No matching visible paragraph. Scroll the article into view or select text and say “copy”.")
        }
        var block = sorted[offset]
        if block.belowFold {
            // The visible ordinal changes as we scroll. Rebind by the original
            // text element on the same page, never by its new screen position.
            let anchor = block.runs[0].element
            guard reveal, !block.linkOnly, try revealParagraph(block, in: window),
                  let live = try pageBlocks(in: window).first(where: {
                      $0.page == block.page && $0.runs.first?.element == anchor && $0.text == block.text
                  }) else { throw ControlError("I couldn’t verify that paragraph after scrolling. Bring it into view and try again.") }
            block = live
        }
        guard try windowIdentity() == window, Node(block.runs[0].element)?.frame == block.frame, !IsSecureEventInputEnabled() else {
            throw ControlError("The page moved. Ask again for the current paragraph.")
        }
        return block
    }

    private func revealParagraph(_ block: ParagraphBlock, in window: WindowIdentity) throws -> Bool {
        let anchor = block.runs[0].element
        var lastFrame = block.frame
        var stationary = ContinuousClock.now
        // Chromium can acknowledge a scroll while its text node is still
        // clamped. Try the containing paragraph once if the text never moved.
        for element in [anchor, block.group].compactMap({ $0 }) {
            guard try windowIdentity() == window, !IsSecureEventInputEnabled(),
                  Node(anchor)?.frame == block.frame else { return false }
            guard AXUIElementPerformAction(element, "AXScrollToVisible" as CFString) == .success else { continue }
            if try awaitChange(timeout: 0.28, {
                guard let frame = Node(anchor)?.frame else { return false }
                if frame != lastFrame { lastFrame = frame; stationary = .now }
                return block.viewport.intersection(frame).height > 5 &&
                    ContinuousClock.now - stationary >= .milliseconds(45)
            }) { return try windowIdentity() == window }
        }
        return false
    }

    private func pageBlocks(in window: WindowIdentity, includeBelow: Bool = false) throws -> [ParagraphBlock] {
        try enablePageAccess()
        guard !IsSecureEventInputEnabled() else { throw ControlError("Secure input is on.") }
        var blocks = [ParagraphBlock]()
        var seen = Set<AXUIElement>()
        let start = ContinuousClock.now
        let deadline = start + .milliseconds(1500)
        var sawPage = false
        var headline: (index: Int, confirmed: Bool)?
        var digestStyle: (depth: Int, classes: [String])?
        var belowBudget = includeBelow ? 128 : 0
        func visit(_ element: AXUIElement, clip: CGRect, web: AXUIElement?, priority: Int,
                   group: AXUIElement?, depth: Int, inLink: Bool = false) throws {
            try Task.checkCancellation()
            guard depth < 64, seen.count < 3000, ContinuousClock.now < deadline else {
                throw ControlError("Couldn’t verify paragraph order. Select the text and say “copy”.")
            }
            guard seen.insert(element).inserted, let node = Node(element), node.allowed,
                  !["AXToolbar","AXButton","AXImage","AXMenuBar","AXMenu","AXScrollBar"].contains(node.rawRole),
                  !["AXLandmarkNavigation","AXLandmarkBanner","AXLandmarkComplementary","AXLandmarkContentInfo","AXLandmarkSearch","AXApplicationStatus","AXCaption","AXDocumentFigCaption","AXTimeGroup"].contains(node.subrole),
                  !node.classes.contains(where: { $0.contains(Self.paragraphExclusions) }),
                  node.role != "field" else { return }
            let page = node.rawRole == "AXWebArea"
            if page && web != nil { return }
            if page { sawPage = true }
            let inPage = page ? element : web
            var rank = priority
            if node.subrole == "AXLandmarkMain" { rank = max(rank, 1) }
            let article = node.subrole == "AXDocumentArticle"
            if article { rank = max(rank, 2) }
            if node.classes.contains(where: { $0.contains(Self.articleBody) }) { rank = max(rank, 3) }
            if node.rawRole == "AXList" { rank = -1 }
            if web != nil, ScreenRegion.container(node) == .dialog { rank = 4 }
            var bounds = clip
            var offscreen = false
            if let frame = node.frame, !frame.isEmpty {
                // Chrome clamps offscreen text to a strip at the viewport edge.
                if web != nil && frame.minY >= clip.maxY - 1 {
                    guard belowBudget > 0, frame.minX < clip.maxX, frame.maxX > clip.minX else { return }
                    belowBudget -= 1
                    offscreen = true
                } else if !frame.intersects(clip) || frame.maxY <= clip.minY + 1 { return }
                if page || node.rawRole == "AXScrollArea" { bounds = clip.intersection(frame) }
            }
            // A publisher's standfirst marks the end of the header, including
            // unlabelled photo credits, author details and embedded media.
            if node.classes.contains(where: { $0.contains(Self.articleIntro) }) {
                if rank == 2, node.rawRole == "AXHeading" { headline = (blocks.count, true) }
                return
            }
            if node.rawRole == "AXHeading" {
                if !offscreen, rank == 2, headline == nil {
                    let level = element.read("AXValue") as? Int
                    if level == nil || level == 1 { headline = (blocks.count, level == 1) }
                }
                if rank > 0 && Self.isDigestHeading(node) { digestStyle = (depth, []) }
                return
            }
            // Browser accessibility often flattens summary containers. Keep
            // the repeated digest style separate until the article style changes.
            if let style = digestStyle, depth <= style.depth {
                digestStyle = nil
                if depth == style.depth, rank < 3, node.rawRole == "AXGroup", !node.classes.isEmpty,
                   style.classes.isEmpty || style.classes == node.classes,
                   node.children.first?.read("AXRole") as? String == "AXStaticText" {
                    digestStyle = (depth, node.classes)
                    return
                }
            }
            if let inPage, node.rawRole == "AXStaticText" {
                guard let frame = node.frame,
                      let raw = (element.read("AXValue") ?? element.read("AXTitle")) as? String,
                      raw.utf8.count <= 64_000, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                if offscreen {
                    guard (1...3).contains(rank), group != nil else { return }
                } else if frame.intersection(bounds).height <= 2 || frame.intersection(bounds).width <= 1 { return }
                // Some browsers expose several paragraphs under one generic group.
                if let last = blocks.last, last.page == inPage, group != nil, last.group == group, last.priority == rank,
                   frame.minY <= last.lastFrame.maxY + 4, frame.minY >= last.lastFrame.minY - 4 {
                    blocks[blocks.count - 1].runs.append((element, raw))
                    blocks[blocks.count - 1].lastFrame = frame
                    if !inLink { blocks[blocks.count - 1].linkOnly = false }
                } else {
                    blocks.append(ParagraphBlock(page: inPage, frame: frame, viewport: bounds, priority: rank, group: group,
                                        lastFrame: frame, linkOnly: inLink, runs: [(element, raw)]))
                }
                return
            }
            if node.role == "link" && group == nil { return }
            var container = group
            // Strong, emphasis and inline code are AXGroups too. They do
            // not end the enclosing paragraph.
            if inPage != nil && ["AXGroup", "AXParagraph"].contains(node.rawRole) &&
                !node.subrole.hasSuffix("StyleGroup") {
                container = element
            }
            let firstBlock = blocks.count
            let parentHeadline = headline
            if article { headline = nil }
            for child in node.children {
                try visit(child, clip: bounds, web: inPage, priority: rank, group: container,
                          depth: depth + 1, inLink: inLink || node.role == "link")
            }
            if article {
                if let headline { ParagraphBlock.trimHeader(&blocks, from: firstBlock, headline: headline) }
                headline = parentHeadline
                digestStyle = nil
            }
        }
        let clip = Node(window.element)?.frame ?? .infinite
        repeat {
            seen.removeAll(keepingCapacity: true)
            headline = nil
            digestStyle = nil
            try visit(window.element, clip: clip, web: nil, priority: 0, group: nil, depth: 0)
            if !blocks.isEmpty || !chromium || (sawPage && ContinuousClock.now - start >= .milliseconds(160))
                || ContinuousClock.now + .milliseconds(80) >= deadline { break }
            Thread.sleep(forTimeInterval: 0.04)
            guard try windowIdentity() == window else { throw ControlError("The active page changed.") }
        } while true
        let candidates = blocks.filter(\.isBodyText)
        let best = candidates.map(\.priority).max()
        return candidates.filter { $0.priority == best }.sorted {
            // Clamped frames share a Y coordinate. Keep document order below the fold.
            if $0.belowFold || $1.belowFold { return !$0.belowFold }
            return $0.frame.minY == $1.frame.minY ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY
        }
    }
}

private extension AXUIElement {
    func parameter(_ name: String, _ argument: AnyObject) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(self, name as CFString, argument, &value) == .success else { return nil }
        return value
    }
}

extension MacControls {
    private func highlight(_ block: ParagraphBlock, in window: WindowIdentity, extend: (() throws -> Void)?) throws {
        let page = block.page
        let expected = block.text
        let firstRun = block.runs[0].element
        // Chrome can acknowledge a marker write without changing selection.
        // Equal text can also belong to a different paragraph.
        func selection() -> String? {
            if let raw = page.read("AXSelectedTextMarkerRange"),
               CFGetTypeID(raw) == AXTextMarkerRangeGetTypeID() {
                let start = AXTextMarkerRangeCopyStartMarker(raw as! AXTextMarkerRange)
                if chromium, asElement(page.parameter("AXUIElementForTextMarker", start)) != firstRun { return nil }
                if let text = page.parameter("AXStringForTextMarkerRange", raw) as? String { return text }
            }
            return chromium ? nil : page.read("AXSelectedText") as? String
        }
        func selected() -> Bool {
            selection().map(block.containsText) == true
        }
        func range(_ element: AXUIElement) -> AXTextMarkerRange? {
            guard let raw = page.parameter("AXTextMarkerRangeForUIElement", element),
                  CFGetTypeID(raw) == AXTextMarkerRangeGetTypeID() else { return nil }
            return (raw as! AXTextMarkerRange)
        }
        if selected() { return }
        // The first and last runs can be separated by inline links and styled spans.
        if !chromium, let first = range(firstRun), let last = range(block.runs[block.runs.count - 1].element) {
            let span = AXTextMarkerRangeCreate(nil, AXTextMarkerRangeCopyStartMarker(first), AXTextMarkerRangeCopyEndMarker(last))
            if let text = page.parameter("AXStringForTextMarkerRange", span) as? String, block.containsText(text),
               try windowIdentity() == window, !IsSecureEventInputEnabled() {
                try Task.checkCancellation()
                if AXUIElementSetAttributeValue(page, "AXSelectedTextMarkerRange" as CFString, span) == .success,
                   try awaitChange(selected) { return }
            }
        }
        guard let (point, element) = plainTextPoint(block), try windowIdentity() == window, !IsSecureEventInputEnabled(),
              Node(firstRun)?.frame == block.frame, hitText(element, at: point),
              plainRun(element, in: page) else {
            throw ControlError("Couldn’t safely highlight this paragraph. Try copying it instead.")
        }
        // Chromium honors clickState directly. Avoid firing extra single and
        // double clicks on the page before the paragraph-selection gesture.
        for count in (chromium ? 3 : 1)...3 {
            guard try windowIdentity() == window, hitText(element, at: point) else {
                throw ControlError("The paragraph moved. Try again.")
            }
            try postClick(at: point, count: count)
        }
        var previous = ""
        for _ in 0..<min(block.runs.count, 12) {
            var current = ""
            // A newly revealed article may publish its selection marker late.
            // Poll for confirmation without repeating the selection gesture.
            guard try awaitChange(timeout: chromium && previous.isEmpty ? 0.75 : 0.24, {
                current = selection() ?? ""
                return !current.isEmpty && current != previous
            }), try windowIdentity() == window else { break }
            if block.containsText(current) { return }
            // A hard line break inside one paragraph stops Chrome's first
            // gesture. Extend only a verified, growing prefix of this block.
            let prefix = Self.normalize(current)
            guard chromium, let extend, current.last?.isNewline == true, !prefix.isEmpty,
                  prefix.count > Self.normalize(previous).count, expected.hasPrefix(prefix + " "),
                  Node(firstRun)?.frame == block.frame, selection() == current,
                  let focus = asElement(app.read("AXFocusedUIElement")), focus == page else { break }
            previous = current
            try extend()
        }
        throw ControlError("The browser didn’t confirm the full paragraph. I stopped before the next action.")
    }

    private func selectPageSpan(_ span: TextSpan, in window: WindowIdentity) throws {
        let blocks: [ParagraphBlock]
        if let index = span.paragraph {
            blocks = [try paragraphBlock(index, in: window, reveal: index > 0)]
        } else {
            let visible = try pageBlocks(in: window)
            blocks = span.endpoints == nil ? Array(visible.prefix(1)) : visible
        }
        var result: (ParagraphBlock, NSRange, String)?
        for block in blocks {
            // Keep raw offsets until the endpoints have been mapped back to AX.
            let string = block.runs.map(\.text).joined(separator: " ")
            guard let range = try span.range(in: string) else { continue }
            guard result == nil else { throw ControlError("That matches several paragraphs. Say which paragraph.") }
            result = (block, range, Self.normalize((string as NSString).substring(with: range)))
        }
        guard let (block, range, expected) = result, range.length > 0 else {
            throw ControlError("I couldn’t find that sentence or those words together in a visible paragraph.")
        }
        if block.containsText(expected) { return try highlight(block, in: window, extend: nil) }
        try selectRange(range, in: block, expected: expected, window: window)
    }

    private struct TextPoint: Equatable {
        let element: AXUIElement
        let offset: Int
        let point: CGPoint
    }

    private func textPoint(_ position: Int, end: Bool, in block: ParagraphBlock) -> TextPoint? {
        var offset = position
        for (element, text) in block.runs {
            if offset >= text.utf16.count { offset -= text.utf16.count + 1; continue }
            guard offset >= 0, (element.read("AXValue") ?? element.read("AXTitle")) as? String == text,
                  let frame = Node(element)?.frame else { return nil }
            let character = (text as NSString).rangeOfComposedCharacterSequence(at: offset)
            var range = CFRange(location: character.location, length: character.length)
            var rect = CGRect.zero
            guard let key = AXValueCreate(.cfRange, &range),
                  let raw = element.parameter("AXBoundsForRange", key), CFGetTypeID(raw) == AXValueGetTypeID(),
                  AXValueGetValue(raw as! AXValue, .cgRect, &rect), rect.width >= 1, rect.height >= 3,
                  rect.width < 100, rect.height < 160 else { return nil }
            let inset = min(1, rect.width * 0.2)
            let point = CGPoint(x: end ? rect.maxX - inset : rect.minX + inset, y: rect.midY)
            guard frame.contains(point), block.viewport.contains(point) else { return nil }
            return TextPoint(element: element, offset: offset, point: point)
        }
        return nil
    }

    private func selectRange(_ range: NSRange, in block: ParagraphBlock, expected: String,
                             window: WindowIdentity) throws {
        let page = block.page
        guard let start = textPoint(range.location, end: false, in: block),
              let end = textPoint(NSMaxRange(range) - 1, end: true, in: block) else {
            throw ControlError("The browser hasn’t exposed those letters yet. Keep the full sentence in view and try again.")
        }
        func verified() -> Bool {
            guard let raw = page.read("AXSelectedTextMarkerRange"),
                  CFGetTypeID(raw) == AXTextMarkerRangeGetTypeID(),
                  let text = page.parameter("AXStringForTextMarkerRange", raw) as? String,
                  Self.normalize(text) == expected else { return false }
            let anchor = AXTextMarkerRangeCopyStartMarker(raw as! AXTextMarkerRange)
            return asElement(page.parameter("AXUIElementForTextMarker", anchor)) == start.element &&
                page.parameter("AXIndexForTextMarker", anchor) as? Int == start.offset
        }
        func ready() throws -> Bool {
            // Chrome resolves overlapping inline runs asynchronously. Let
            // each hit settle at its own point, then recheck both bounds.
            guard try windowIdentity() == window, plainRun(start.element, in: page),
                  try awaitChange(timeout: 0.07, { hitText(start.element, at: start.point) }),
                  try awaitChange(timeout: 0.07, { hitText(end.element, at: end.point) }),
                  textPoint(range.location, end: false, in: block) == start,
                  textPoint(NSMaxRange(range) - 1, end: true, in: block) == end,
                  try windowIdentity() == window, !IsSecureEventInputEnabled() else { return false }
            return true
        }
        guard try ready() else { throw ControlError("The range is covered or starts on a control.") }
        if verified() { return }
        // Starting a drag on selected content could move it. Clear any
        // existing selection at a checked point before moving the mouse.
        if let raw = page.read("AXSelectedTextMarkerRange"),
           let selected = page.parameter("AXStringForTextMarkerRange", raw) as? String, !selected.isEmpty {
            try postClick(at: start.point)
            guard try awaitChange({
                guard let updated = page.read("AXSelectedTextMarkerRange") else { return true }
                return (page.parameter("AXStringForTextMarkerRange", updated) as? String)?.isEmpty == true
            }) else { throw ControlError("Couldn’t clear the previous selection.") }
        }
        guard try ready(), hypot(start.point.x - end.point.x, start.point.y - end.point.y) > 4 else {
            throw ControlError("The text moved or the range is too small to drag.")
        }
        let events = try [(CGEventType.leftMouseDown, start.point), (.leftMouseDragged, end.point), (.leftMouseUp, end.point)].map { type, point in
            guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            else { throw ControlError("Couldn’t prepare the text selection.") }
            event.flags = []
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.setIntegerValueField(.eventSourceUserData, value: 0x53414C59)
            return event
        }
        try Task.checkCancellation()
        for event in events { event.post(tap: .cghidEventTap) }
        guard try awaitChange(timeout: 0.25, verified), try windowIdentity() == window else {
            throw ControlError("I couldn’t verify the exact text. I stopped before the next action.")
        }
    }

    private func hitText(_ element: AXUIElement, at point: CGPoint) -> Bool {
        var hit: AXUIElement?
        return AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success &&
            hit == element
    }

    private func plainRun(_ element: AXUIElement, in page: AXUIElement) -> Bool {
        var ancestor: AXUIElement? = element
        var passedArticle = false
        for _ in 0..<24 {
            guard let current = ancestor, current != page, let node = Node(current),
                  node.role == nil, node.allowed else { break }
            var actions: CFArray?
            let result = AXUIElementCopyActionNames(current, &actions)
            // Never treat an incomplete Chromium response as proof of plain text.
            if chromium && (result != .success || actions == nil) { return false }
            if result == .success, (actions as? [String])?.contains("AXPress") == true {
                // A delegated page listener can give every outer wrapper AXPress.
                // Only ignore an anonymous viewport-sized shell *outside* the
                // article. Links, buttons and clickable text groups still fail.
                guard passedArticle, node.rawRole == "AXGroup", node.subrole.isEmpty, node.url == nil,
                      ["AXTitle","AXDescription","AXHelp"].allSatisfy({ (current.read($0) as? String ?? "").isEmpty }),
                      let frame = node.frame, let viewport = Node(page)?.frame,
                      frame.insetBy(dx: -2, dy: -2).contains(viewport) else { return false }
            }
            if ["AXLandmarkMain", "AXDocumentArticle"].contains(node.subrole) { passedArticle = true }
            ancestor = asElement(current.read("AXParent"))
        }
        return ancestor == page
    }

    private func plainTextPoint(_ block: ParagraphBlock) -> (CGPoint, AXUIElement)? {
        let deadline = ContinuousClock.now + .milliseconds(400)
        for (element, text) in block.runs.prefix(32) {
            guard let box = Node(element)?.frame, !text.allSatisfy(\.isWhitespace),
                  (element.read("AXValue") ?? element.read("AXTitle")) as? String == text else { continue }
            let frame = box.intersection(block.viewport)
            guard frame.width > 6, frame.height > 5 else { continue }
            guard plainRun(element, in: block.page) else { continue }
            let inset = min(9, frame.height / 2)
            let x = frame.minX + min(24, frame.width / 2)
            let points = [CGPoint(x: x, y: frame.minY + inset),
                          CGPoint(x: frame.midX, y: frame.minY + inset),
                          CGPoint(x: frame.midX, y: frame.midY),
                          CGPoint(x: x, y: frame.maxY - inset)]
            for point in points {
                guard !Task.isCancelled, ContinuousClock.now < deadline else { return nil }
                // The first Chromium response can be only a geometric estimate,
                // even when another element covers this part of the paragraph.
                if chromium {
                    _ = hitText(element, at: point)
                    Thread.sleep(forTimeInterval: 0.018)
                }
                if hitText(element, at: point) { return (point, element) }
            }
        }
        return nil
    }
}
