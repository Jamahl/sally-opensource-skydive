import Foundation
import ApplicationServices

/// Inherited from the nearest semantic container in the active window.
/// A dialog owns its descendants even if it has its own header or toolbar.
enum ScreenRegion: String, Sendable {
    case dialog, dropdown, suggestions, sidebar, toolbar, header, navigation, main, footer, page

    var transient: Bool { self == .dialog || self == .dropdown || self == .suggestions }

    static func container(_ node: Node) -> Self? {
        switch node.subrole {
        case "AXDialog", "AXSystemDialog", "AXApplicationDialog", "AXApplicationAlertDialog", "AXWebDialog": return .dialog
        case "AXSourceList", "AXSidebar": return .sidebar
        case "AXLandmarkMain": return .main
        case "AXLandmarkComplementary": return .sidebar
        case "AXLandmarkNavigation": return .navigation
        case "AXLandmarkBanner": return .header
        case "AXLandmarkContentInfo": return .footer
        case "AXListBox": return .suggestions
        default: break
        }
        switch node.rawRole {
        case "AXSheet", "AXDialog", "AXPopover": return .dialog
        case "AXToolbar": return .toolbar
        case "AXMenu": return .dropdown
        case "AXListBox": return .suggestions
        case "AXGroup", "AXScrollArea", "AXList":
            if node.classes.contains("sidebar") || node.classes.contains("side-bar") { return .sidebar }
            if node.classes.contains("navbar") { return .navigation }
        default: break
        }
        return nil
    }

    private static let names: [String: Self] = [
        "dialog": .dialog, "dialogbox": .dialog, "popup": .dialog, "sheet": .dialog, "modal": .dialog,
        "sidebar": .sidebar, "sidepanel": .sidebar, "toolbar": .toolbar, "browsertoolbar": .toolbar,
        "header": .header, "footer": .footer, "navigation": .navigation, "navigationbar": .navigation,
        "navbar": .navigation, "topmenu": .navigation, "navigationmenu": .navigation,
        "main": .main, "maincontent": .main, "mainsection": .main, "mainarea": .main, "maincolumn": .main,
        "page": .page, "webpage": .page, "website": .page, "dropdown": .dropdown,
        "dropdownmenu": .dropdown, "openmenu": .dropdown, "suggestions": .suggestions,
        "suggestionlist": .suggestions, "autocomplete": .suggestions
    ]

    static func named(_ text: Substring) -> Self? {
        names[text.lowercased().filter { $0 != "-" && !$0.isWhitespace }]
    }
}

/// Keep the region separate from the caption. An explicit scope must never
/// become an unrestricted OCR search if the requested control isn't there.
struct ClickRequest {
    let name: String
    var region: ScreenRegion?
    var ordinal: Int?
    var beside: String?

    var scoped: Bool { region != nil || beside != nil }

    private static let location = #/(?i)(.+) (?:in|on|inside|from|within) (?:the |this |that )?([a-z -]+)/#
    private static let relation = #/(?i)(.+?) (?:next to|beside|on the same row as) (.+)/#
    private static let listPosition = #/(first|second|third|fourth|fifth|last|[1-9](?:st|nd|rd|th)?) (suggestion|option|item|one)( in the list)?/#

    init(_ phrase: String) {
        var caption = phrase
        if let match = phrase.wholeMatch(of: Self.location),
           let scope = ScreenRegion.named(match.2) {
            caption = String(match.1)
            region = scope
        }
        if let match = caption.wholeMatch(of: Self.relation) {
            name = ControlLabel.requestedLabel(String(match.1))
            beside = String(match.2)
            return
        }
        name = caption
        if let part = name.lowercased().wholeMatch(of: Self.listPosition),
           region == .dropdown || region == .suggestions || (region == nil && (part.2 == "suggestion" || part.3 != nil)) {
            if region == nil { region = .suggestions }
            let positions = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "last": -1]
            ordinal = positions[String(part.1)] ?? Int(part.1.prefix(1))
        }
    }

    func select(_ labels: [ControlLabel], panels: [ScreenRegion: Int], fieldOnly: Bool = false) throws -> Int {
        let scope = region ?? (panels[.dialog] != nil ? .dialog : panels[.dropdown] != nil ? .dropdown : nil)
        guard let scope else { return try ControlLabel.index(of: name, among: labels, fieldOnly: fieldOnly) }
        guard panels[.dialog] == nil || scope == .dialog else {
            throw ControlError("A dialog is open. Close it before using the window behind it.")
        }
        if panels[scope, default: 0] > 1 {
            throw ControlError("Several panels are open. Point at the one you mean.")
        }
        let pool = labels.indices.filter { i in
            let label = labels[i]
            if scope == .page { return label.onPage && label.region?.transient != true }
            return label.region == scope
        }
        if let ordinal {
            guard !pool.isEmpty, pool.allSatisfy({ i in
                ["button", "link", "menu"].contains(labels[i].role) && labels[i].frame != nil
            }) else { throw ControlError("I can’t verify the choices in that list.") }
            let rows = pool.sorted { labels[$0].frame!.midY < labels[$1].frame!.midY }
            let index = ordinal == -1 ? rows.count - 1 : ordinal - 1
            guard rows.indices.contains(index),
                  zip(rows, rows.dropFirst()).allSatisfy({ labels[$0].frame!.maxY <= labels[$1].frame!.minY }) else {
                throw ControlError("I can’t verify that position. Say the option’s name.")
            }
            return rows[index]
        }
        guard !pool.isEmpty else { throw ControlError("No accessible controls in that area. Try pointing at the control.") }
        let selected = try ControlLabel.index(of: name, among: pool.map { labels[$0] }, fieldOnly: fieldOnly)
        return pool[selected]
    }
}

/// One reply Sally offers with a question. Clicking it does the same as saying it.
struct Answer: Equatable {
    let label: String
    let reply: String
}

/// Hold only the ambiguous targets for one reply. Never replay a coordinate.
struct ClickChoices: LocalizedError, @unchecked Sendable {
    struct Option: Equatable {
        let label: ControlLabel
        let element: AXUIElement
        let url: URL?
        let frame: CGRect
    }

    struct Reply: Sendable {
        enum Reference: Equatable, Sendable { case position(Int), beside(String), relative(String) }
        let choices: ClickChoices
        let reference: Reference
    }

    let name: String
    let window: WindowIdentity
    let page: AXUIElement?
    let pageURL: URL?
    let options: [Option]
    /// Seconds a question from Sally waits for its answer.
    static let patience = 45.0
    let expires = ContinuousClock.now + .seconds(patience)

    init?(_ name: String, matches: [Int], in state: ControlSnapshot) {
        guard state.complete, (2...9).contains(matches.count), state.panels.isEmpty else { return nil }
        var items = [Option]()
        for i in matches {
            let (label, element) = state.targets[i]
            guard ["button", "link"].contains(label.role), label.web?.nested != true,
                  let frame = label.frame, frame.width > 1, frame.height > 1 else { return nil }
            let url = label.role == "link" ? Node(element)?.url : nil
            items.append(Option(label: label, element: element, url: url, frame: frame))
        }
        self.name = name
        window = state.window
        page = state.page
        pageURL = state.pageURL
        options = items
        guard ordered != nil || distinctRegions != nil else { return nil }
    }

    private var distinctRegions: [String]? {
        let regions = options.compactMap { $0.label.region }
        guard Set(regions).count == options.count else { return nil }
        return regions.map { $0 == .main ? "main content" : $0.rawValue }
    }

    /// The replies to offer. Each one is understood by `answer(_:)`.
    var answers: [Answer] {
        if let regions = distinctRegions { return regions.map { Answer(label: "In the " + $0, reply: $0) } }
        guard let ordered else { return [] }
        let stacked = options[ordered[0]].frame.maxY <= options[ordered[1]].frame.minY
        return ordered.indices.map {
            Answer(label: Self.ordinals[$0].capitalized + (stacked ? " from the top" : " from the left"), reply: Self.ordinals[$0])
        }
    }

    // Ordinals are meaningful only in one non-overlapping row or column.
    private var ordered: [Int]? {
        for axis in [\CGRect.minY, \CGRect.minX] {
            let indices = options.indices.sorted { options[$0].frame[keyPath: axis] < options[$1].frame[keyPath: axis] }
            let frames = indices.map { options[$0].frame }
            if zip(frames, frames.dropFirst()).allSatisfy({ axis == \CGRect.minY ? $0.maxY <= $1.minY : $0.maxX <= $1.minX }) {
                return indices
            }
        }
        return nil
    }

    var errorDescription: String? {
        if let names = distinctRegions { return "Say “" + names.joined(separator: "” or “") + "”." }
        return "I see \(options.count) matches. Say “first”, “second” or “last”."
    }

    private static let reply = #/(?:please )?(?:(?:click(?: on)?|choose|use|i mean) )?(?:the )?(?:one )?(?:(?:on|in|at|to) (?:the )?)?([a-z0-9 -]+?)(?: one| button| link)?(?:,? please)?[.?!]?/#
    private static let neighbour = #/(?i)(?:please )?(?:(?:click(?: on)?|choose|use|i mean) )?(?:(?:the )?(?:one|button|link) )?(?:beside|next to|on the same row as) (.+?)(?:,? please)?[.!?]?/#
    private static let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth"]
    private static let numeric = #/(?:number )?([1-9])(?:st|nd|rd|th)?/#

    static func position(_ text: String, count: Int) -> Int? {
        guard text.utf8.count <= 120, let match = text.lowercased().wholeMatch(of: reply) else { return nil }
        let word = String(match.1)
        let digit = word.wholeMatch(of: numeric).flatMap { Int($0.1) }.map { $0 - 1 }
        return word == "last" ? count - 1 : ordinals.firstIndex(of: word) ?? digit
    }

    func answer(_ text: String) throws -> Reply? {
        guard text.utf8.count <= 120 else { return nil }
        if let match = text.wholeMatch(of: #/(?i)(?:please )?(?:(?:click(?: on)?|choose|use|i mean) )?(?:the )?(one .+?)(?: please)?[.!?]?/#),
           SpatialClick(String(match.1)) != nil {
            return Reply(choices: self, reference: .relative(String(match.1)))
        }
        if let match = text.wholeMatch(of: Self.neighbour) {
            return Reply(choices: self, reference: .beside(String(match.1)))
        }
        guard let match = text.lowercased().wholeMatch(of: Self.reply) else { return nil }
        let word = String(match.1)
        let index: Int?
        if let region = ScreenRegion.named(match.1) {
            let found = options.indices.filter { options[$0].label.region == region }
            index = found.count == 1 ? found[0] : nil
        } else if ["top", "bottom", "left", "right"].contains(word) {
            let vertical = word == "top" || word == "bottom"
            let sign: CGFloat = word == "top" || word == "left" ? 1 : -1
            let positions = options.map { sign * (vertical ? $0.frame.midY : $0.frame.midX) }
            let ranked = positions.indices.sorted { positions[$0] < positions[$1] }
            index = positions[ranked[1]] - positions[ranked[0]] > 8 ? ranked[0] : nil
        } else {
            guard let number = Self.position(text, count: options.count) else { return nil }
            index = number < options.count ? ordered?[number] : nil
        }
        guard let index, expires > .now else { throw ControlError("Name the button and its location again.") }
        return Reply(choices: self, reference: .position(index))
    }
}

/// Only inspect a row when the speaker names a neighbour. Never search editable
/// values, nested rows, arbitrary surrounding text, or a different window.
enum RowReference {
    static func matches(_ caption: String, beside element: AXUIElement) -> Bool {
        var parent = asElement(element.read("AXParent"))
        for level in 0..<12 {
            guard let item = parent, let node = Node(item), node.allowed else { return false }
            if isRow(node) { return contains(caption, in: node, excluding: element) }
            // Some lists use a separate group for each row without a table role.
            // Require a direct, horizontally adjacent sibling in a compact group.
            if level == 0, node.rawRole == "AXGroup", ScreenRegion.container(node) == nil,
               let box = node.frame, let button = Node(element)?.frame, !button.isEmpty,
               box.contains(button), box.height <= 2 * button.height,
               contains(caption, in: node, excluding: element, alignedWith: button) { return true }
            if ["AXWindow", "AXWebArea", "AXTable", "AXList"].contains(node.rawRole) { return false }
            parent = asElement(item.read("AXParent"))
        }
        return false
    }

    private static func isRow(_ node: Node) -> Bool {
        ["AXRow", "AXListItem"].contains(node.rawRole) || node.subrole == "AXListItem"
    }

    private static func contains(_ caption: String, in row: Node, excluding control: AXUIElement, alignedWith button: CGRect? = nil) -> Bool {
        var pending = row.children
        for _ in 0..<64 {
            guard let item = pending.popLast(), !Task.isCancelled else { return false }
            guard item != control, let node = Node(item), node.allowed, node.role != "field", !isRow(node) else { continue }
            if node.rawRole == "AXStaticText", let frame = node.frame, !frame.isEmpty,
               row.frame?.intersects(frame) != false,
               button.map({ !frame.intersects($0) && abs(frame.midY - $0.midY) < min(frame.height, $0.height) / 2 }) ?? true,
               let text = (item.read("AXValue") ?? item.read("AXTitle")) as? String,
               text.trimmingCharacters(in: .whitespacesAndNewlines).localizedCaseInsensitiveCompare(caption) == .orderedSame {
                return true
            }
            if button == nil { pending.append(contentsOf: node.children) }
        }
        return false
    }
}
