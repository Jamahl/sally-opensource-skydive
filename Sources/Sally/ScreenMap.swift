import AppKit
import SallyCore

/// Equal buttons in different places. Muse can tell them apart, or ask.
struct SeveralMatches: LocalizedError {
    let count: Int
    let phrase: String
    var errorDescription: String? { "\(count) things on screen match “\(phrase)”. Add a word, or point and say “click this”." }
}

/// Everything in one window that a person could describe. Labels alone aren't enough: a headline
/// is often known by its byline, a chat by its last message and a link by where it leads.
/// The window doesn't have to be in front, so other visible windows can be searched too.
struct ScreenMap: @unchecked Sendable {
    /// Some apps, such as Spotify, describe almost nothing to Accessibility. Their words have to be read from pixels.
    static func isBare(_ described: Int) -> Bool { described < 12 }

    struct Thing {
        let element: AXUIElement
        let item: ScreenReference.Item
        /// A control role, “row”, or “text” for words with no control behind them.
        let role: String
        let frame: CGRect
        let url: URL?
        /// Loaded in the window but scrolled out of view.
        var hidden = false

        /// Following a headline only opens a page, even one about a company that will “buy” another.
        var opensPage: Bool { role == "link" && item.titled && ["http", "https"].contains(url?.scheme?.lowercased() ?? "") }
    }

    let window: WindowIdentity
    /// Controls and rows in screen order.
    private(set) var things = [Thing]()
    private(set) var texts = [Thing]()

    private struct Entry {
        let element: AXUIElement
        let parent: Int?
        let role: String?
        let text: String
        let frame: CGRect
        let url: URL?
        let titled: Bool
    }

    init(_ window: WindowIdentity, budget: TimeInterval = 1.2) throws {
        self.window = window
        var entries = [Entry]()
        var pageHost: String?
        var pending: [(element: AXUIElement, parent: Int?, bounds: CGRect, heading: Bool)] = [(window.element, nil, .infinite, false)]
        var seen = Set<AXUIElement>()
        let deadline = ProcessInfo.processInfo.systemUptime + budget
        while let next = pending.popLast(), entries.count < 2500, ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            guard seen.insert(next.element).inserted, let node = Node(next.element) else { continue }
            let frame = node.frame ?? .zero
            // Browsers flatten content below the fold against the window's edge. Keep it, since the
            // speaker may read a byline whose headline is just out of view.
            if !frame.isEmpty, frame.height > 1, !next.bounds.intersects(frame) { continue }
            if node.rawRole == "AXWebArea", pageHost == nil { pageHost = node.url?.host }
            let heading = next.heading || node.rawRole == "AXHeading"
            // Never read what a field contains.
            guard node.role != "field", node.allowed else { continue }
            var text = node.label?.name ?? ""
            if node.rawRole == "AXStaticText" {
                text = (next.element.read("AXValue") as? String) ?? (next.element.read("AXTitle") as? String) ?? ""
            }
            let row = node.rawRole == "AXRow" || node.subrole == "AXOutlineRow"
            // A thumbnail's file name or missing alt text isn't what anyone calls the story.
            let picture = node.role == "link" && node.children.first?.read("AXRole") as? String == "AXImage" && node.children.count == 1
            let headed = heading || (node.role == "link" && node.children.prefix(3).contains { $0.read("AXRole") as? String == "AXHeading" })
            entries.append(Entry(element: next.element, parent: next.parent, role: row ? "row" : node.role,
                                 text: String(text.prefix(240)), frame: frame, url: node.role == "link" ? node.url : nil,
                                 titled: !text.isEmpty && !picture && node.role != nil && (headed || ScreenReference.tokens(text).count >= 4)))
            if ["AXStaticText", "AXImage", "AXLineBreak", "AXScrollBar", "AXLink"].contains(node.rawRole) { continue }
            var bounds = next.bounds
            if ["AXWindow", "AXScrollArea", "AXWebArea"].contains(node.rawRole), !frame.isEmpty { bounds = bounds.intersection(frame) }
            guard !bounds.isEmpty else { continue }
            let index = entries.count - 1
            pending.append(contentsOf: node.children.reversed().map { ($0, index, bounds, heading) })
        }
        build(entries, pageHost: pageHost)
    }

    private mutating func build(_ entries: [Entry], pageHost: String?) {
        func ancestors(_ index: Int) -> UnfoldFirstSequence<Int> { sequence(first: index) { entries[$0].parent } }

        // A card is the largest group around a single title. A row is a title only when it holds none.
        var titles = entries.indices.filter { entries[$0].titled && entries[$0].role != "row" }
        var inside = [Int: Set<Int>]()
        for title in titles { for group in ancestors(title) { inside[group, default: []].insert(title) } }
        let rows = entries.indices.filter { entries[$0].role == "row" && inside[$0] == nil }
        for row in rows { for group in ancestors(row) { inside[group, default: []].insert(row) } }
        titles = (titles + rows).sorted()
        // The same destination often has a thumbnail, a headline and a “more” link.
        func same(_ group: Set<Int>) -> Bool {
            let urls = Set(group.map { entries[$0].url })
            return group.count == 1 || (urls.count == 1 && urls.first != .some(nil))
        }

        var nearby = [Int: [String]]()
        for index in entries.indices where !entries[index].titled && entries[index].text.contains(where: { $0.isLetter || $0.isNumber }) {
            let entry = entries[index]
            // A short link to a site or profile names who wrote the item. A link to another page is its own item.
            guard entry.role == nil || (entry.role == "link" && (entry.url?.pathComponents.count ?? 0) <= 2) else { continue }
            guard let group = ancestors(index).dropFirst().first(where: { inside[$0] != nil }), let members = inside[group] else { continue }
            if same(members) {
                members.forEach { nearby[$0, default: []].append(entry.text) }
            } else if let closest = members.filter({
                let frame = entries[$0].frame
                return frame.maxX > entry.frame.minX && frame.minX < entry.frame.maxX && Self.gap(frame, entry.frame) < 40
            }).min(by: { Self.gap(entries[$0].frame, entry.frame) < Self.gap(entries[$1].frame, entry.frame) }) {
                nearby[closest, default: []].append(entry.text)
            }
        }

        let titleSet = Set(titles)
        let view = Node(window.element)?.frame ?? .infinite
        func hidden(_ frame: CGRect) -> Bool { frame.height <= 1 || !view.contains(CGPoint(x: frame.midX, y: frame.midY)) }
        for index in entries.indices where entries[index].frame.width > 1 {
            let entry = entries[index]
            var words = nearby[index] ?? []
            if let role = entry.role, role != "row" || titleSet.contains(index) {
                let name = role == "row" && entry.text.isEmpty && !words.isEmpty ? words.removeFirst() : entry.text
                guard !name.isEmpty else { continue }
                things.append(Thing(element: entry.element,
                    item: .init(name, nearby: String(words.joined(separator: " · ").prefix(400)),
                                address: Self.address(entry.url, from: pageHost), titled: titleSet.contains(index)),
                    role: role, frame: entry.frame, url: entry.url, hidden: hidden(entry.frame)))
            } else if entry.role == nil, !entry.text.isEmpty, !hidden(entry.frame) {
                texts.append(Thing(element: entry.element, item: .init(entry.text, titled: true), role: ControlLabel.read, frame: entry.frame, url: nil))
            }
        }
    }

    private static func gap(_ a: CGRect, _ b: CGRect) -> CGFloat { max(0, max(a.minY, b.minY) - min(a.maxY, b.maxY)) }

    /// “bloomberg.com/news/chip-plant” reads as “bloomberg news chip plant”. The page's own site says nothing.
    private static func address(_ url: URL?, from page: String?) -> String {
        guard let url, let host = url.host else { return "" }
        let common: Set<String> = ["www", "m", "com", "co", "org", "net", "io", "uk", "au"]
        let site = host == page ? [] : host.lowercased().split(separator: ".").map(String.init).filter { !common.contains($0) }
        return (site + url.pathComponents.dropFirst()).joined(separator: " ")
    }

    /// The site, title and app are all names people use for a window.
    func isNamed(_ place: String, app: String) -> Bool {
        let name = ScreenReference.tokens(place).joined()
        let host = window.document.flatMap(URL.init(string:))?.host ?? ""
        return !name.isEmpty && [app, window.title ?? "", host].contains { ScreenReference.tokens($0).joined().contains(name) }
    }

    /// Visible controls, then those a scroll away. Bare text is a target only when nothing pressable fits.
    func find(_ reference: ScreenReference, app: String, scrolling: Bool = true) throws -> Thing? {
        let here = reference.place.map { isNamed($0, app: app) } == true ? reference.withoutPlace ?? reference : reference
        for candidates in [things.filter { !$0.hidden }, scrolling ? things.filter(\.hidden) : [], texts] {
            let items = candidates.map(\.item)
            let found = here.matches(items)
            guard !found.isEmpty else { continue }
            if let first = here.first(of: found, in: items) { return candidates[first] }
            guard Set(found.map { candidates[$0].frame }).count == 1 else { throw SeveralMatches(count: found.count, phrase: reference.phrase) }
            return candidates[found[0]]
        }
        return nil
    }

    /// Text read from pixels, for apps that describe nothing to Accessibility.
    mutating func read(_ lines: [ScreenLayout.Line]) {
        texts += lines.filter { !$0.text.isEmpty }.map {
            Thing(element: window.element, item: .init($0.text, titled: true), role: ControlLabel.read, frame: $0.frame, url: nil)
        }
    }
}

extension Target {
    /// Something the speaker described, and the window it was found in.
    struct Sighting: @unchecked Sendable {
        let thing: ScreenMap.Thing
        let window: WindowFocus?
    }

    /// Every line of text in the window's pixels, or nothing without Screen Recording permission.
    func readLines() async -> [ScreenLayout.Line] {
        guard CGPreflightScreenCaptureAccess(), let bounds = try? await frame(),
              let image = try? await LiveWindow.capture(self, frame: bounds, forCaption: true) else { return [] }
        return (try? ScreenLayout.recognizedLines(image: image, frame: bounds, accurate: true)) ?? []
    }

    func map() async throws -> ScreenMap {
        guard let identity else { throw SallyError("Focus a window and try again.") }
        try MacControls(pid: pid).enablePageAccess()
        return try ScreenMap(identity)
    }

    /// Press the item after checking that it is still on top at the same place.
    func press(_ thing: ScreenMap.Thing, asked phrase: String, grid: MouseGrid) async throws {
        let controls = MacControls(pid: pid, expected: identity)
        let window = try controls.windowIdentity()
        guard let view = Node(window.element)?.frame else { throw SallyError("Focus a window and try again.") }
        if thing.hidden { try await controls.scroll(to: thing.element, in: view) }
        let validate: (ControlLabel) throws -> Void = { label in
            if !thing.opensPage { try Self.validateClick(label, requested: phrase) }
        }
        if let node = Node(thing.element), var label = node.label, node.role == thing.role {
            if let url = thing.url { label.web = WebContext(url: url) }
            return try controls.clickVisible((label, thing.element), inside: view, window: window, validate: validate)
        }
        let frame = thing.hidden ? Node(thing.element)?.frame ?? thing.frame : thing.frame
        let point = CGPoint(x: frame.midX, y: frame.midY)
        try controls.checkPoint(point, in: window)
        try validate(ControlLabel(name: thing.item.name, role: thing.role, frame: frame))
        if let control = controls.atPoint(point, systemWide: true) { try validate(control.label) }
        try await grid.click(at: point)
    }
}

extension MacControls {
    /// Bring an item into view and wait until the page stops moving.
    func scroll(to element: AXUIElement, in view: CGRect) async throws {
        AXUIElementPerformAction(element, "AXScrollToVisible" as CFString)
        var last: CGRect?
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(50))
            guard let frame = Node(element)?.frame else { break }
            if frame == last, frame.height > 1, view.contains(CGPoint(x: frame.midX, y: frame.midY)) { return }
            last = frame
        }
        throw ControlError("I found that, but couldn’t scroll it into view.")
    }

    func checkPoint(_ point: CGPoint, in window: WindowIdentity) throws {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
              let hit, hit == window.element || asElement(hit.read("AXWindow")) == window.element,
              try windowIdentity() == window else { throw ControlError("That moved or is covered. Try again.") }
    }
}
