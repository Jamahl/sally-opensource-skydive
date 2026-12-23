import Foundation

/// Combine the transcript with current context once, after workflows and clarification replies.
/// Only the Mac adapter can turn a candidate into a verified control in the original window.
public struct CommandResolution {
    public let actions: [Action]?
    public let screen: ScreenIntent?

    public init(_ input: String, parsed: [Action]?, spoken: Bool, plannerReady: Bool,
                recent: RecentCommands, pid: Int32?, bundleID: String?,
                window: () -> Int?, visibleApps: () -> [String], installedApps: () -> [String], supportsSpan: (String) -> Bool) throws {
        let base: [Action]?
        switch parsed?.first {
        case .telegramDraft, .desktop(.spotifyPlaylist), .desktop(.player): base = parsed
        default: base = Commands.namedWindow(input, apps: visibleApps) ?? parsed
        }

        // A generic selection parse can mistake structural instructions for literal text.
        if plannerReady, let base, base.count == 1, case .selectText(let text) = base.first,
           text.contains(#/(?i)\bparagraph\b/#), !supportsSpan(text), !text.contains(#/["“”]/#) {
            actions = nil
            screen = nil
            return
        }
        if let pid, let step = try recent.followUp(input, pid: pid, bundleID: bundleID, window: window) {
            actions = [step]
            screen = nil
            return
        }

        lazy var apps = installedApps()
        actions = try SpokenApp.bind(base, input: input, spoken: spoken, names: { apps })
        screen = pid == nil ? nil : ScreenIntent(input, actions: actions, spoken: spoken, apps: { apps })
    }
}
