import AppKit
import Carbon
#if canImport(SallyCore)
import SallyCore
#endif

/// A close control must belong to the obstructing page surface. Never infer
/// consent from a dismissal request, or press a browser window/tab close button.
private struct PageOverlay {
    let panel: AXUIElement
    let button: AXUIElement
    let label: ControlLabel
    let bounds: CGRect
    let modal: Bool

    private static let dismiss = #/^(?:[x×✕✖✗]|not now|maybe later|(?:close|dismiss|hide|collapse|minimi[sz]e)(?: (?:the|this))?(?: (?:cookies?|consent|privacy|appeal|donation|support|fundraising|newsletter|subscription|promo|promotional|advertising))?(?: (?:banner|message|notice|notification|prompt|dialog|pop[ -]?up|modal|overlay|ad|advertisement|button|panel))?)$/#
    private static let surface = #/(?:^|[ _-])(?:overlay|banner|modal|popup|pop-up|popover|bottom-sheet|sticky|toast|interstitial|consent|cookies?|fundraising|donation)(?:$|[ _-])/#

    static func matchesButton(_ label: ControlLabel, element: AXUIElement) -> Bool {
        guard label.role == "button", label.onPage, let frame = label.frame,
              frame.width >= 10, frame.height >= 10 else { return false }
        func neutral(_ text: String) -> Bool {
            text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: dismiss) != nil
        }
        guard ([label.name] + label.aliases).allSatisfy(neutral), let node = Node(element) else { return false }
        // A site can expose a different accessible name and visible caption.
        return node.children.allSatisfy { child in
            guard child.read("AXRole") as? String == "AXStaticText",
                  let caption = child.read("AXValue") as? String, !caption.isEmpty else { return true }
            return neutral(caption)
        }
    }

    /// Some sites expose a generic group instead of a dialog. An edge panel
    /// with a close control is a stronger signal than an article or toolbar.
    static func find(_ button: AXUIElement, label: ControlLabel, page: AXUIElement, viewport: CGRect) -> Self? {
        guard let frame = label.frame, viewport.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return nil }
        var ancestor = asElement(button.read("AXParent"))
        var candidate: Self?
        for _ in 0..<24 {
            guard let element = ancestor else { return nil }
            if element == page { return candidate }
            guard let node = Node(element), node.allowed,
                  !["AXToolbar","AXMenu","AXMenuBar"].contains(node.rawRole),
                  node.role != "field" else { return nil }
            ancestor = asElement(element.read("AXParent"))
            let modal = ScreenRegion.container(node) == .dialog
            guard let rect = node.frame?.intersection(viewport), !rect.isEmpty,
                  rect.contains(CGPoint(x: frame.midX, y: frame.midY)) else { continue }
            let edge = rect.minY <= viewport.minY + 32 || rect.maxY >= viewport.maxY - 32
            // A small inline notice can sit inside a main column clipped to
            // the viewport edge. Never count the whole column as its panel.
            if node.subrole == "AXLandmarkMain" { continue }
            let named = label.name.lowercased().contains("banner")
            let strip = (edge || named) && rect.width >= viewport.width * 0.4 &&
                rect.height >= 36 && rect.height <= viewport.height * 0.65
            let hint = (node.classes + [element.read("AXDOMIdentifier") as? String ?? ""]).joined(separator: " ").lowercased()
            guard modal || (node.rawRole != "AXWebArea" && (strip || hint.contains(surface))) else { continue }
            if candidate == nil || modal {
                candidate = Self(panel: element, button: button, label: label, bounds: rect, modal: modal)
            }
        }
        return nil
    }

    func matches(_ request: String, viewport: CGRect) -> Bool {
        if request.contains("bottom"), bounds.midY <= viewport.midY { return false }
        if request.contains("top"), bounds.midY >= viewport.midY { return false }
        let topic: Regex<Substring>
        switch request {
        case _ where request.contains(#/\b(?:cookies?|consent|privacy)\b/#): topic = #/\b(?:cookies?|consent|privacy|tracking)\b/#
        case _ where request.contains(#/\b(?:appeal|donation|fundraising|support)\b/#): topic = #/\b(?:appeal|support|donat\w+|contribut\w+|fundrais\w+)\b/#
        case _ where request.contains(#/\b(?:subscription|newsletter|sign[ -]?up)\b/#): topic = #/\b(?:subscrib\w*|subscription|newsletter|sign[ -]?up)\b/#
        case _ where request.contains(#/\b(?:ad|advertising|promo(?:tional)?)\b/#): topic = #/\b(?:ad|advertis\w+|promo\w*|sponsored)\b/#
        default: return true
        }
        // Read only the candidate panel and never enter an editable field.
        var pending = [panel]
        for _ in 0..<48 {
            guard let element = pending.popLast() else { break }
            guard let node = Node(element), node.allowed, node.role != "field" else { continue }
            let caption = node.rawRole == "AXStaticText" ? element.read("AXValue") as? String : node.label?.name
            let text = (node.classes + [String((caption ?? "").prefix(256)), element.read("AXDescription") as? String ?? ""])
                .joined(separator: " ").lowercased().replacing("_", with: " ")
            if text.contains(topic) { return true }
            pending.append(contentsOf: node.children.prefix(48))
        }
        return false
    }
}

extension MacControls {
    func overlayTarget(_ description: String, in window: WindowIdentity) throws -> (button: AXUIElement, label: ControlLabel, viewport: CGRect) {
        let state = try scan(in: window, useCache: false, overlaysOnly: true)
        let request = try Commands.pageOverlay(description, at: window.document.flatMap(URL.init(string:)) ?? state.pageURL)
        guard browser, let page = state.page, let viewport = Node(page)?.frame, !viewport.isEmpty,
              state.complete, !IsSecureEventInputEnabled() else {
            throw ControlError("I couldn’t verify the visible page. Point at the close button.")
        }
        let buttons = state.targets.filter { PageOverlay.matchesButton($0.label, element: $0.element) }
        guard buttons.count <= 32 else { throw ControlError("Several close buttons are visible. Point to the one you mean.") }
        var choices = [PageOverlay]()
        for (label, element) in buttons {
            try Task.checkCancellation()
            guard let panel = PageOverlay.find(element, label: label, page: page, viewport: viewport),
                  state.panels[.dialog] == nil || panel.modal, panel.matches(request, viewport: viewport) else { continue }
            choices.append(panel)
        }
        // A large obstruction wins over narrow notices. Comparable panels
        // still require a location or topic instead of guessing by tree order.
        let area = viewport.width * viewport.height
        let large = choices.filter { $0.bounds.width * $0.bounds.height >= area * 0.20 }
        if let dominant = large.first, choices.allSatisfy({
            $0.panel == dominant.panel || (!$0.modal && $0.bounds.width * $0.bounds.height < area * 0.10)
        }) { choices = large }
        guard let choice = choices.first else {
            if request.contains("cookie") || state.targets.contains(where: {
                $0.label.onPage && $0.label.name.lowercased().contains(#/\b(?:accept all|reject all|manage cookies|cookie settings)\b/#)
            }) {
                throw ControlError("I can’t find a separate close button. Which cookie option do you want?")
            }
            throw ControlError("I couldn’t find a safe close or dismiss button on that banner. Point to the control you want.")
        }
        guard choices.allSatisfy({ $0.panel == choice.panel }) else {
            throw ControlError("Several banners are open. Say “the bottom banner” or name the prompt.")
        }
        guard PageOverlay.matchesButton(choice.label, element: choice.button),
              PageOverlay.find(choice.button, label: choice.label, page: page, viewport: viewport)?.panel == choice.panel else {
            throw ControlError("The banner moved or is covered. Try again.")
        }
        return (choice.button, choice.label, viewport)
    }

    func dismissOverlay(_ request: String) throws {
        let window = try windowIdentity()
        let choice = try overlayTarget(request, in: window)
        let viewport = choice.viewport
        try pressPageButton(choice.button, label: choice.label, in: window)
        guard try awaitChange(timeout: 0.7, {
            guard let button = Node(choice.button), let rect = button.frame else { return true }
            if rect.intersection(viewport).height <= 1 || !rect.intersects(viewport) { return true }
            return button.label?.name.lowercased().hasPrefix("expand") == true &&
                choice.label.name.lowercased().hasPrefix("collapse")
        }), try windowIdentity() == window else {
            throw ControlError("I couldn’t confirm the banner closed. Check the page before continuing.")
        }
    }

    // The first Chromium hit can be stale as a panel slides in. Never click
    // until the renderer returns this exact control and pressVerified agrees.
    func pressPageButton(_ button: AXUIElement, label: ControlLabel, in window: WindowIdentity) throws {
        guard label.role == "button", label.onPage, let frame = label.frame else { throw ControlError("Missing page button.") }
        let point = CGPoint(x: frame.midX, y: frame.midY)
        var live: VisibleControl?
        guard try awaitChange(timeout: 0.12, {
            live = atPoint(point, systemWide: true)
            return live?.element == button
        }), let hit = live,
              hit.label.name == label.name, hit.label.aliases == label.aliases,
              hit.label.frame == frame, hit.label.role == "button",
              asElement(button.read("AXWindow")) == window.element, try windowIdentity() == window else {
            throw ControlError("The button moved or is covered. Try again.")
        }
        try pressVerified(hit)
    }
}
