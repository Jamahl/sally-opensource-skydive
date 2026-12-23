import Foundation

extension Commands {
    static func desktopAction(_ text: String) -> Action? {
        guard text.utf8.count <= 256 else { return nil }
        if text.wholeMatch(of: #/(?:describe|look at|what(?: is|'s|’s)(?: happening)? on|what (?:can|do) you see on) (?:the |this |my |our )?(?:whole |entire |full )?(?:screen|desktop|display)(?: right now| please)?/#) != nil ||
           text.wholeMatch(of: #/what(?: is|'s|’s) (?:in|at) (?:the )?(?:top|bottom|upper|lower)[ -](?:left|right)(?: hand)?(?: corner)?(?: of (?:the |my |this )?(?:screen|display))?/#) != nil {
            return .describeDisplay(text)
        }
        let text = text.replacing(#/\bnotifcation\b/#, with: "notification")
        // “Cancel” alone stops Sally. An explicit button request targets the desktop.
        if text.wholeMatch(of: #/(?:press|click(?: on)?|tap(?: on)?|hit|choose|select) (?:the )?cancel(?: button)? (?:on|in|for) (?:that |the |this |my )?(?:(?:system|security|authorization|authentication|password|touch id|update) )?(?:notification|alert|prompt|dialog(?:ue)?(?: box)?|pop[ -]?up|sheet|window|screen|display|monitor)(?: please)?/#) != nil ||
            text.wholeMatch(of: #/(?:press|hit) (?:the )?cancel(?: button)?(?: please)?/#) != nil ||
            text.wholeMatch(of: #/cancel (?:that |the |this |my )?(?:(?:system|security|authorization|authentication|password|touch id|update) )?(?:notification|alert|prompt)(?: please)?/#) != nil {
            return .cancelPrompt("")
        }
        if let named = text.wholeMatch(of: #/(?:press|click(?: on)?|tap|hit|select) (?:the )?cancel(?: button)? (?:on|in|for) (?:that |the |this )?([\p{L}\d][\p{L}\d .&'’_-]{0,63}?) (?:notification|alert|prompt|dialog|pop[ -]?up)(?: please)?/#),
           !named.1.contains(#/\b(?:all|except|and|then|never|don't)\b/#) {
            return .cancelPrompt(String(named.1))
        }
        guard text.contains(#/\b(?:notification|banner|alert)\b/#), !isPageBanner(text) else { return nil }
        let line = text.replacing(#/,? (?:please|too|as well)$/#, with: "")
            .replacing(#/^what does (.+) say$/#, with: { "read " + $0.1 })
            .replacing(#/^(?:what(?: is|'s|’s) (?:in )?|read me |show me )/#, with: "read ")
            .replacing(#/ (?:up )?(?:(?:in|on|at) (?:the )?)?(?:top|upper)[ -]right(?: hand)?(?: corner)?(?: of (?:my |the )?screen)?$/#, with: "")
        guard let match = line.wholeMatch(of: #/(close|dismiss|clear|remove|hide|get rid of|read) (?:this |that |the |my )?(?:([\p{L}\d][\p{L}\d .&'’_-]{0,63}?) )?(?:notification|banner|alert)(?: (?:from|for|about|that says) (.+))?/#),
              match.2 == nil || match.3 == nil else { return nil }
        let query = String(match.2 ?? match.3 ?? "")
        guard !query.contains(#/\b(?:all|except|but|and|never|don't|cancel)\b/#) else { return nil }
        if match.1 == "read" { return .readNotification(query) }
        let bannerOnly = text.contains(#/\bbanner\b|\b(?:upper|top)[ -]right\b/#)
        return .dismissNotification(query, bannerOnly: bannerOnly)
    }

    // Preserve an explicit site until execution, when we know the active tab.
    static func pageScope(_ text: String) -> (command: String, site: String)? {
        guard text.utf8.count <= 256, text.contains(#/(?i) (?:on|in) /#),
              let match = text.wholeMatch(of: #/(?i)(.*?\b(?:banner|pop[ -]?up|overlay|modal|notice|dialog)) (?:on|in) ([\p{L}\d][\p{L}\d .'-]{0,75}?)(?: please)?[?!\.]?/#),
              !match.2.contains(#/(?i)\b(?:page|screen|top|bottom|right|left|and|then|except|but)\b/#) else { return nil }
        return (String(match.1), String(match.2))
    }

    public static func pageOverlay(_ request: String, at url: URL?) throws -> String {
        guard let scope = pageScope(request) else { return request }
        guard let host = url?.host?.lowercased(), ["http","https"].contains(url?.scheme) else {
            throw SallyError("Bring the requested website to the front.")
        }
        let site = scope.site.lowercased()
        if case .visit(let address) = navigation("open " + site), let domain = URL(string: address)?.host {
            guard host == domain || host.hasSuffix("." + domain) else { throw SallyError("Bring " + site + " to the front.") }
        } else {
            let parts = host.split(separator: ".")
            let key = site.filter { $0.isLetter || $0.isNumber }
            guard parts.count >= 2, parts[parts.count - 2].filter({ $0 != "-" }) == key else {
                throw SallyError("Bring " + site + " to the front.")
            }
        }
        return scope.command
    }

    private static func isPageBanner(_ text: String) -> Bool {
        pageScope(text) != nil || text.contains(#/(?i)\b(?:appeal|donation|fundraising|cookies?|consent|ad|advertising|promo|promotional|website|web ?page|on (?:this|the) page)\b/#)
    }

    // Never ask a foreground-window planner to guess a close button for an unresolved system request.
    public static func unresolvedNotification(_ text: String) -> Bool {
        text.contains(#/(?i)^(?:(?:can|could|would) you )?(?:please )?(?:close|dismiss|clear|remove|hide|get rid of|read)\b.*\b(?:notifications?|banners?|alerts?)\b/#) && !isPageBanner(text)
    }
}

/// Only macOS notification elements enter this matcher. Body text never identifies a sender.
public struct VisibleBanner: Equatable, Sendable {
    public let id: String
    public let source: String
    public let title: String
    public let text: String

    public init(id: String, description: String, title: String) {
        self.id = id
        self.title = title
        text = description.isEmpty ? title : description
        // Notification Center puts the sender before the title in AXDescription.
        source = description.hasPrefix(title + ",") || description == title ? "" :
            String(description.prefix { $0 != "," && !$0.isNewline })
    }

    private static func words(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    // A recognizer can split app names into words. Compare whole names only.
    public static func sameName(_ query: String, _ label: String) -> Bool {
        let name = words(query).replacingOccurrences(of: " ", with: "")
        return !name.isEmpty && name == words(label).replacingOccurrences(of: " ", with: "")
    }

    public func matches(_ query: String) -> Bool {
        let name = Self.words(query)
        guard !name.isEmpty || query.isEmpty else { return false }
        if name.isEmpty { return true }
        let app = Self.words(source)
        let heading = Self.words(title)
        let update = heading.contains(#/\b(?:macos|software|scheduled) update\b/#)
        let settings = ["settings", "system settings", "system preferences", "software update", "macos software update", "softwareupdatenotificationmanager"]
        if ["settings", "system settings", "system preferences"].contains(name) {
            return settings.contains(app) || (["", "system", "macos", "macos update"].contains(app) && update)
        }
        if ["software update", "macos update", "update"].contains(name), update,
           settings.contains(app) || ["", "system", "macos", "macos update"].contains(app) { return true }
        return [app, heading].contains {
            (" " + $0 + " ").contains(" " + name + " ") || Self.sameName(name, $0)
        }
    }

    public static func select(_ query: String, from banners: [Self]) throws -> Self {
        let name = words(query)
        guard !name.isEmpty || query.isEmpty else { throw SallyError("Name the app that sent the notification.") }
        let matches = banners.filter { $0.matches(name) }
        guard let first = matches.first else {
            throw SallyError("No matching macOS banner is visible. It may have disappeared.")
        }
        guard matches.count == 1 else {
            throw SallyError("Several notifications match. Say the app name or a few words from the title.")
        }
        return first
    }

    public static func isDismissal(_ action: String) -> Bool {
        let name = action.prefix { !$0.isNewline }
        return ["Name:Close", "Name:Dismiss", "AXDismiss", "AXClose"].contains(name)
    }
}
