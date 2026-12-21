import AppKit
import Carbon

/// Resolve a request against the active app. Keep literal keyboard commands separate.
enum AppCommand: Equatable {
    case history(forward: Bool)
    case playback(playing: Bool)

    private static let media = #/(?i)(play|pause|resume|unpause)(?: (?:video|audio|movie|music|playback|media|stream|episode))?(?: button)?(?: \((?:k|space|spacebar)\))?/#
    private static let navigation = #/(?i)(?:(?:go|navigate) )?(back|forward)(?: button)?/#

    init?(caption: String) {
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = text.wholeMatch(of: Self.media) {
            self = .playback(playing: match.1.lowercased() != "pause")
        } else if let match = text.wholeMatch(of: Self.navigation) {
            self = .history(forward: match.1.lowercased() == "forward")
        } else { return nil }
    }

    var menus: Set<String> {
        switch self {
        case .history: ["go", "navigation", "navigate", "history", "view"]
        case .playback: ["playback", "controls", "control", "player", "transport", "movie", "media", "audio", "video", "view", "play"]
        }
    }

    static let toggleNames: Set<String> = ["play/pause", "play / pause", "play or pause", "play pause", "pause/play"]

    /// A generic Play/Pause toggle alone is insufficient to infer the current state.
    static func operation(_ label: ControlLabel) -> AppCommand? {
        guard label.role == "button" else { return nil }
        let title = AppCommand(caption: label.name)
        guard title != nil || label.name.allSatisfy({ !$0.isLetter && !$0.isNumber }) ||
                toggleNames.contains(label.name.lowercased()) else { return nil }
        let choices = ([label.name] + label.aliases).compactMap(AppCommand.init(caption:))
        guard let first = choices.first, choices.allSatisfy({ $0 == first }) else { return nil }
        return first
    }
}

extension MacControls {
    func run(_ command: AppCommand, sendKey: (String) throws -> Void) throws {
        let window = try windowIdentity()
        if case .history(let forward) = command, browser {
            try sendKey(forward ? "command ]" : "command [")
            return
        }
        // Play can change to Pause without the page or its title changing.
        let state = try scan(in: window, useCache: false)
        let dialog = state.panels[.dialog] != nil
        guard state.panels[.dialog, default: 0] <= 1, state.panels[.dropdown] == nil else {
            throw ControlError("Close the open menu or panel first.")
        }
        if !browser, !dialog, try pressAppMenu(command, window: window) { return }
        let available = state.targets.filter {
            (!browser || $0.label.onPage) && (!dialog || $0.label.region == .dialog)
        }
        let matches = available.filter { AppCommand.operation($0.label) == command }
        switch command {
        case .history(let forward):
            let toolbar = matches.filter { [.toolbar, .header, .navigation].contains($0.label.region) }
            let candidates = toolbar.isEmpty ? matches : toolbar
            guard candidates.count <= 1, state.complete else {
                throw ControlError("I can’t identify one navigation control. Point at it and say “click here”.")
            }
            if let target = candidates.first {
                return try apply(target.label, element: target.element, window: window, name: target.label.name, text: nil)
            }
            guard !forward, !dialog, bundleID == Self.stremio, try keyAllowed("escape", in: state) else {
                throw ControlError("This app has no available \(forward ? "Forward" : "Back") control. Try its menu or say the shortcut.")
            }
            try sendKey("escape")
        case .playback(let playing):
            let opposite = available.filter { AppCommand.operation($0.label) == .playback(playing: !playing) }
            if matches.isEmpty {
                if state.complete, opposite.count == 1 { return }
                throw ControlError("I can’t tell which player is active. Show its playback controls and try again.")
            }
            guard matches.count == 1, !playing || opposite.isEmpty, let player = matches.first else {
                throw ControlError("Several players are visible. Point at one and say “click here”.")
            }
            if !state.complete {
                guard let frame = player.label.frame,
                      let hit = atPoint(CGPoint(x: frame.midX, y: frame.midY), systemWide: true),
                      hit.element == player.element, hit.label.name == player.label.name,
                      AppCommand.operation(hit.label) == command else {
                    throw ControlError("Show the video controls and try again.")
                }
                return try pressVerified(hit)
            }
            // Stremio's WebKit controls can fade away. Space is a toggle, so require
            // a fresh, specific action in a verified player before using it.
            if bundleID == Self.stremio, !dialog, Self.isPlayer(state.pageURL),
               try keyAllowed("space", in: state), let live = Node(player.element)?.label,
               live.name == player.label.name, live.aliases == player.label.aliases,
               AppCommand.operation(live) == command {
                try sendKey("space")
                // Wait only for evidence after dispatch. A second toggle could
                // undo a successful pause if the player is slow to repaint.
                let next = AppCommand.playback(playing: !playing)
                let changed = try awaitChange {
                    guard let label = Node(player.element)?.label else { return false }
                    return AppCommand.operation(label) == next
                }
                if !changed {
                    // Some players replace the button instead of updating its hint.
                    guard try windowIdentity() == window else { throw ControlError("The active window changed.") }
                    let refreshed = try scan(in: window, useCache: false)
                    let actions = refreshed.targets.compactMap { AppCommand.operation($0.label) }
                    guard refreshed.complete, refreshed.page == state.page, refreshed.pageURL == state.pageURL,
                          actions.contains(next), !actions.contains(command) else {
                        throw ControlError("Stremio didn’t confirm the playback change. Check the player.")
                    }
                }
                return
            }
            try apply(player.label, element: player.element, window: window, name: player.label.name, text: nil)
        }
    }

    private static let stremio = "com.westbridge.stremio5-mac"

    static func isPlayer(_ url: URL?) -> Bool {
        guard let url else { return false }
        return [url.path, url.fragment ?? ""].contains { $0.split(separator: "/").first == "player" }
    }

    private func keyAllowed(_ key: String, in state: ControlSnapshot) throws -> Bool {
        guard !IsSecureEventInputEnabled(), state.panels.isEmpty,
              try windowIdentity() == state.window else { return false }
        if let page = state.page, Node(page)?.url != state.pageURL { return false }
        if let focus = asElement(app.read("AXFocusedUIElement")) {
            guard let node = Node(focus), node.allowed, node.role != "field",
                  focus.read("AXEditable") as? Bool != true else { return false }
            if key == "space" {
                return node.role == nil && ["AXWindow", "AXWebArea", "AXScrollArea", "AXGroup"].contains(node.rawRole)
            }
        } else if state.targets.contains(where: { $0.label.role == "field" }) { return false }
        return true
    }

    /// Only consider enabled, exact commands in the corresponding application menus.
    private func pressAppMenu(_ command: AppCommand, window: WindowIdentity) throws -> Bool {
        guard let bar = asElement(app.read("AXMenuBar")),
              let roots = bar.read("AXChildren") as? [AXUIElement] else { return false }
        var match: AXUIElement?
        let menus = command.menus
        for root in roots {
            guard let title = root.read("AXTitle") as? String, menus.contains(title.lowercased()),
                  let menu = (root.read("AXChildren") as? [AXUIElement])?.first,
                  let items = menu.read("AXChildren") as? [AXUIElement], items.count <= 100 else { continue }
            for item in items {
                try Task.checkCancellation()
                guard let caption = item.read("AXTitle") as? String, AppCommand(caption: caption) == command,
                      item.read("AXEnabled") as? Bool == true else { continue }
                guard match == nil else { throw ControlError("Several menu commands match. Name the menu you mean.") }
                match = item
            }
        }
        guard let match else { return false }
        guard try windowIdentity() == window, let title = match.read("AXTitle") as? String,
              AppCommand(caption: title) == command, match.read("AXEnabled") as? Bool == true else {
            throw ControlError("The app menu changed. Try again.")
        }
        try Task.checkCancellation()
        guard AXUIElementPerformAction(match, "AXPress" as CFString) == .success else {
            throw ControlError("Couldn’t verify the menu action. Check the app before retrying.")
        }
        return true
    }
}
