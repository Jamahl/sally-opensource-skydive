import Foundation
import ApplicationServices

/// One successful press, kept in memory only. Never press a stored coordinate.
struct ClickAnchor: @unchecked Sendable {
    let window: WindowIdentity
    let page: AXUIElement?
    let pageURL: URL?
    let element: AXUIElement
    let label: ControlLabel
    let link: URL?
    let expires: ContinuousClock.Instant

    init(_ label: ControlLabel, _ element: AXUIElement, in state: ControlSnapshot) {
        self.label = label
        self.element = element
        window = state.window
        page = state.page
        pageURL = state.pageURL
        link = label.role == "link" ? Node(element)?.url : nil
        expires = .now + .seconds(15)
    }

    func resolve(in state: ControlSnapshot) throws -> ControlLabel {
        guard expires > .now, window == state.window, page == state.page, pageURL == state.pageURL,
              let live = (label.name.isEmpty ? state.icons : state.targets).first(where: { $0.element == element }),
              live.label == label, label.frame != nil,
              label.role != "link" || Node(element)?.url == link else {
            throw ControlError("The previous control changed. Say the name of the one you mean.")
        }
        return live.label
    }
}

struct SpatialClick {
    private static let relation = #/(?i)(.+?) (?:directly |right |just |immediately )?(above|over|below|underneath|under|(?:to the )?left of|(?:to the )?right of) (?:the )?(.+)/#
    private let target: String
    private let source: String
    private let vertical: Bool
    private let before: Bool

    init?(_ phrase: String) {
        guard let match = phrase.wholeMatch(of: Self.relation) else { return nil }
        target = String(match.1)
        let direction = match.2.lowercased()
        source = String(match.3)
        vertical = !direction.hasSuffix(" of")
        before = direction == "above" || direction == "over" || direction.hasSuffix("left of")
    }

    func select(in state: ControlSnapshot, previous: ClickAnchor?, choices: [Int]? = nil,
                pointer: () -> AXUIElement?) throws -> Int {
        guard state.complete else { throw ControlError("I can’t verify every nearby control. Name the one you want.") }
        let labels = state.targets.map(\.label)
        let origin: ControlLabel
        switch source.lowercased() {
        case "it", "this", "that", "one i clicked", "one i selected", "one you clicked", "one you selected", "previous one", "that one", "last one", "this one":
            guard let previous else { throw ControlError("Say which control, like “the button below Preview”.") }
            origin = try previous.resolve(in: state)
        case "cursor", "mouse", "pointer", "mouse pointer", "my mouse pointer", "my mouse cursor", "my cursor", "my mouse", "my pointer":
            guard let hit = pointer(), let item = state.targets.first(where: { $0.element == hit }) else {
                throw ControlError("Point at a visible control first.")
            }
            origin = item.label
        default:
            origin = labels[try ClickRequest(source).select(labels, panels: state.panels)]
        }
        guard let box = origin.frame, !box.isEmpty, origin.web?.nested != true,
              state.panels.isEmpty || (state.panels.count == 1 && origin.region.map({ state.panels[$0] == 1 }) == true)
        else { throw ControlError("Name a control in the active panel.") }
        let eligible = (choices ?? Array(labels.indices)).filter {
            let item = labels[$0]
            return item.onPage == origin.onPage && item.region == origin.region && item.web?.nested != true &&
                ["button", "link", "tab", "menu"].contains(item.role)
        }
        let candidates: [Int]
        switch target.lowercased() {
        case "one", "item", "control": candidates = eligible
        case "link", "button", "tab": candidates = eligible.filter { labels[$0].role == target.lowercased() }
        default: candidates = ControlLabel.matchingIndices(target, among: eligible.map { labels[$0] }, fieldOnly: false).map { eligible[$0] }
        }
        // Compare edge gaps only within the same row or column. Two similarly
        // aligned controls on the nearest row need a more specific instruction.
        func distance(_ label: ControlLabel) -> CGFloat? {
            guard let frame = label.frame, frame.width > 1, frame.height > 1 else { return nil }
            let overlap = vertical ? min(frame.maxX, box.maxX) - max(frame.minX, box.minX)
                                   : min(frame.maxY, box.maxY) - max(frame.minY, box.minY)
            let narrow = vertical ? min(frame.width, box.width) : min(frame.height, box.height)
            let gap = vertical ? (before ? box.minY - frame.maxY : frame.minY - box.maxY)
                               : (before ? box.minX - frame.maxX : frame.minX - box.maxX)
            guard overlap >= narrow * 0.5, gap >= -1, gap <= 320 else { return nil }
            return gap
        }
        let ranked = candidates.compactMap { index -> (index: Int, gap: CGFloat)? in
            distance(labels[index]).map { (index, $0) }
        }.sorted { $0.gap < $1.gap }
        guard let first = ranked.first else { throw ControlError("I can’t find a control in that direction.") }
        guard ranked.count == 1 || ranked[1].gap - first.gap > 8 else {
            throw ControlError("Two controls line up there. Name one or point at it.")
        }
        if choices == nil, ["one", "item", "control", "button"].contains(target.lowercased()),
           state.icons.contains(where: { item in
               item.label.onPage == origin.onPage && item.label.region == origin.region &&
                   distance(item.label).map { $0 <= first.gap + 8 } == true
           }) {
            throw ControlError("There’s an unnamed button there. Describe its icon or point at it.")
        }
        return first.index
    }
}
