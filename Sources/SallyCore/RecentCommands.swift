import Foundation

/// Session memory stores outcomes, never transcripts, screen text or executable actions.
public struct RecentCommands: Sendable {
    public enum Control { case show, clear }

    public static func control(_ input: String) -> Control? {
        guard input.utf8.count < 120,
              let m = input.wholeMatch(of: #/(?i)(?:(?:can|could|would) you )?(?:please )?(show(?: me)?|list|clear|forget) (?:my |the )?(?:recent|last five) commands(?: please)?[.!?]?/#)
        else { return nil }
        return ["clear", "forget"].contains(m.1.lowercased()) ? .clear : .show
    }

    private enum Subject: Sendable {
        case player(MusicPlayer), paragraph(Int, page: Bool), volume, browsing, other
    }

    private struct Step: Sendable {
        let pid: Int32
        let window: Int?
        let app: String
        let summary: String
        let subject: Subject
    }

    private struct Turn: Sendable {
        let id: UUID
        let time: ContinuousClock.Instant
        var steps: [Step]
    }

    private static let lifetime = Duration.seconds(120)
    private var turns = [Turn]()
    public init() {}

    public mutating func record(_ action: Action, app: String, pid: Int32, window: Int? = nil,
                                turn: UUID = UUID(), now: ContinuousClock.Instant = .now) {
        var subject = Subject.other
        let summary: String
        switch action {
        case .desktop(.player(let player, _)):
            subject = .player(player)
            summary = Commands.describe(action)
        case .desktop(.spotifyPlaylist): summary = "Opened a Spotify playlist"
        case .desktop(.track(let n)):
            subject = .player(.spotify)
            summary = "Played Spotify track " + String(n)
        case .launch, .focusWindow:
            if let player = MusicPlayer(rawValue: app) { subject = .player(player) }
            summary = "Focused application"
        case .selectParagraph(let n, let page):
            subject = .paragraph(n, page: page)
            summary = Commands.describe(action)
        case .copyParagraph(let n):
            subject = .paragraph(n, page: false)
            summary = Commands.describe(action)
        case .volume:
            subject = .volume
            summary = Commands.describe(action)
        case .history, .playback, .folder, .webLink, .closeTab, .closeWindow, .settings, .bluetooth:
            summary = Commands.describe(action)
        case .desktop(.place(let placement)):
            if case .percent(let n) = placement.size { summary = "Resized window to \(n)%" }
            else { summary = "Arranged window on " + placement.display.rawValue + " display" }
        case .desktop(.fullScreen(let enter, _)): summary = enter ? "Entered full screen" : "Exited full screen"
        case .desktop(.browserWindow): summary = "Opened browser window"
        case .click, .findClick, .cursorLink, .pointer: summary = "Clicked a control"
        case .point(let gesture, _): summary = gesture == .window ? "Switched window" : gesture == .drag ? "Dragged an item" : "Clicked a control"
        case .telegramDraft, .fill, .type, .input, .personal, .form: summary = "Entered text"
        case .search: summary = "Searched"
        case .visit, .browserVisit, .newTabVisit:
            subject = .browsing
            summary = "Navigated to a page"
        case .sectionLink, .linkEffect: summary = "Used a link"
        case .chromeTab: summary = "Switched Chrome tab"
        case .editAddress: summary = "Edited address"
        case .selectText: summary = "Selected text"
        case .replaceText: summary = "Replaced text"
        case .focus: summary = "Focused a field"
        case .scroll(let direction): summary = ["up","down","left","right"].contains(direction) ? "Scrolled " + direction : "Scrolled"
        case .shortcut(let key):
            summary = ["command c": "Copied selection", "command v": "Pasted", "command t": "Opened tab",
                       "command z": "Undid last edit"][key] ?? "Used a keyboard shortcut"
        case .dismissNotification, .dismissOverlay: summary = "Dismissed an alert"
        case .pressPrompt: summary = "Answered an alert"
        case .stop, .cancel, .confirm, .help: return
        default: summary = "Used a control"
        }
        let step = Step(pid: pid, window: window, app: String(app.prefix(48)), summary: summary, subject: subject)
        expire(now: now)
        if turns.last?.id != turn { turns.append(Turn(id: turn, time: now, steps: [])) }
        turns[turns.count - 1].steps.append(step)
        if turns.count > 5 { turns.removeFirst() }
    }

    public var nextExpiry: ContinuousClock.Instant? { turns.first.map { $0.time + Self.lifetime } }

    public mutating func expire(now: ContinuousClock.Instant = .now) {
        turns.removeAll { now - $0.time >= Self.lifetime }
    }

    public func summaries(now: ContinuousClock.Instant = .now) -> [String]? {
        let lines = turns.filter { now - $0.time < Self.lifetime }.map { turn in
            turn.steps.suffix(3).map { $0.app + " · " + $0.summary }.joined(separator: " → ")
        }
        return lines.isEmpty ? nil : lines
    }

    // Keep the tool validator's short, same-app reference separate from planner hints.
    public func previous(pid: Int32, now: ContinuousClock.Instant = .now) -> String? {
        guard let turn = turns.last, now - turn.time < .seconds(45), let last = turn.steps.last,
              pid == last.pid else { return nil }
        return last.summary
    }

    public func followUp(_ input: String, pid: Int32, bundleID: String? = nil, now: ContinuousClock.Instant = .now,
                         window: () -> Int?) throws -> Action? {
        guard input.utf8.count <= 256 else { return nil }
        let line = input.lowercased()
            .replacing(#/^(?:(?:can|could|would) you )?(?:please )?(?:(?:and |now |then )+)?/#, with: "")
            .replacing(#/(?: please)?[.?!]?$/#, with: "")
        // Live app identity also covers manual app switches and a fresh session.
        // A previous Spotify command must never redirect a request from another app.
        if bundleID == MusicPlayer.spotify.bundle, let playlist = Commands.playlistFollowUp(line) {
            return playlist
        }
        guard input.utf8.count <= 100 else { return nil }
        let playback = line.wholeMatch(of: #/(play|resume|pause|unpause)(?: (?:it|that|the music))?(?: again)?/#)
        if let playback, let player = [MusicPlayer.spotify, .music].first(where: { $0.bundle == bundleID }) {
            return .desktop(.player(player, playing: playback.1 != "pause"))
        }
        guard !turns.isEmpty else { return nil }
        let paragraph = line.wholeMatch(of: #/(?:(highlight|select|copy) )?(?:the )?(next|previous|following) (?:one|paragraph)(?: too)?/#)
        let site = Commands.additionalSite(input, continuing: true)
        guard playback != nil || paragraph != nil || site != nil else { return nil }
        for turn in turns.reversed() where now - turn.time < Self.lifetime {
            for step in turn.steps.reversed() {
                if case .volume = step.subject { continue }
                guard step.pid == pid else { return nil }
                switch step.subject {
                case .browsing: return site
                case .player(let player):
                    guard let playback else { return nil }
                    return .desktop(.player(player, playing: playback.1 != "pause"))
                case .paragraph(let index, let page):
                    guard let paragraph else { return nil }
                    guard let original = step.window, original == window() else {
                        throw SallyError("The window or page changed. Name the paragraph again.")
                    }
                    let n = index + (paragraph.2 == "previous" ? -1 : 1)
                    guard index > 0, (1...9999).contains(n) else { throw SallyError("Name a paragraph number.") }
                    return paragraph.1 == "copy" ? .copyParagraph(n) : .selectParagraph(n, page: page)
                default: return nil
                }
            }
        }
        return nil
    }
}
