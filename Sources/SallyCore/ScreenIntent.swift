import Foundation

/// Resolve only the object of a navigation request. Screen text is data, never a command.
public struct ScreenIntent: Sendable {
    public struct Item: Sendable {
        let name: String
        let role: String
        let aliases: [String]
        public init(_ name: String, role: String, aliases: [String] = []) {
            self.name = name
            self.role = role
            self.aliases = aliases
        }
    }

    private let subject: String
    private let spoken: Bool
    public let explicitClick: Bool

    public init?(_ input: String, actions: [Action]?, spoken: Bool, apps: () -> [String]) {
        guard input.utf8.count <= 150, (actions?.count ?? 0) <= 1,
              let m = input.wholeMatch(of: #/(?i)(?:(?:can|could|would) you )?(?:please )?(click(?: on)?|tap(?: on)?|open(?: up)?|go to|take me to|show(?: me)?|bring up|pull up) ([\p{L}\p{N} &'’_-]+?)(?:,? please)?[.!?]?/#)
        else { return nil }
        let verb = m.1.lowercased()
        let click = verb.hasPrefix("click") || verb.hasPrefix("tap")
        let raw = m.2.lowercased()
        guard !raw.contains(#/\b(?:and|then|or|except|instead|actually|never|cancel|not|don['’]t|wait|without|app|application|website|window|screen|display|folder|file|first|second|third|last|next|previous|above|below|left|right)\b/#),
              !raw.contains(#/\b(?:in|on|under|from|by|beside) /#) else { return nil }
        switch actions?.first {
        case .click(let name) where click && spoken && ControlColour(name) == nil: break
        case .launch(let name) where !click:
            guard SpokenApp.alias(name) == nil,
                  (try? SpokenApp.resolve(name, among: Array(Set(apps())), allowCorrection: false)) == nil else { return nil }
        case nil where !click: break
        default: return nil
        }
        let label = raw.replacing(#/^(?:the|that) /#, with: "")
            .replacing(#/ (?:tab|button|link|section)$/#, with: "")
        guard label.count >= 2, label.count <= 60, !Self.protected(label) else { return nil }
        subject = Self.key(label)
        self.spoken = spoken
        explicitClick = click
    }

    private static func key(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func protected(_ name: String) -> Bool {
        name.contains(#/(?i)\b(?:allow|approve|confirm|accept|continue|install|run|remove|save|ok|cancel|grant|enable|disable|update|subscribe|join|share|connect|authorize|start|apply|add|block|close|reset)\b/#)
            || !ActionPolicy.rules([.click(name)], planned: false).isEmpty
    }

    /// Exact labels win. A single internal speech edit is only evidence for navigation.
    public func match(_ items: [Item]) throws -> String? {
        var exact = [Int](), near = [Int]()
        for (index, item) in items.enumerated() where ["button", "link", "tab"].contains(item.role) {
            let keys = ([item.name] + item.aliases).filter { $0.utf8.count <= 120 }.map(Self.key)
            if keys.contains(subject) { exact.append(index) }
            else if spoken, subject.count >= 6, keys.contains(where: { SpokenApp.near(subject, $0) }) {
                near.append(index)
            }
        }
        if explicitClick && !exact.isEmpty { return nil } // Preserve normal click disambiguation.
        let matches = exact.isEmpty ? near : exact
        guard let first = matches.first else { return nil }
        guard matches.count == 1 else { throw SallyError("Several controls match. Say the label and its location.") }
        let item = items[first]
        guard !item.name.isEmpty, item.name.utf8.count <= 120,
              !([item.name] + item.aliases).contains(where: Self.protected) else { return nil }
        return item.name
    }
}
