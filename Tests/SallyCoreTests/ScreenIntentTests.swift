import Testing
@testable import SallyCore

struct ScreenIntentTests {
    typealias Item = ScreenIntent.Item

    private func request(_ input: String, spoken: Bool = true) throws -> ScreenIntent? {
        let names = { ["Finder", "Spotify", "Google Chrome"] }
        let parsed = spoken ? Commands.parseSpeech(input) : Commands.parse(input)
        return try CommandResolution(input, parsed: parsed, spoken: spoken, plannerReady: true,
            recent: RecentCommands(), pid: 42, bundleID: nil, window: { nil },
            visibleApps: { [] }, installedApps: names, supportsSpan: { _ in false }).screen
    }

    @Test func pointerAndDisplay() {
        for word in ["cursor", "mouse", "pointer"] {
            #expect(Commands.parseSpeech("where is my \(word)?") == [.cursorInfo])
        }
        #expect(Commands.parseSpeech("where is Spotify?") == [.describeDisplay("where is Spotify?")])
    }

    @Test func screenNavigation() throws {
        for phrase in ["open Orchid", "go to Orchid", "show me Orchid", "take me to the Orchid section",
                       "could you please open the Orchid tab"] {
            let intent = try #require(try request(phrase))
            #expect(try intent.match([Item("Orchid", role: "button")]) == "Orchid")
            #expect(try intent.match([Item("Orchid", role: "field")]) == nil)
        }
    }

    @Test func preserveSpecificCommands() throws {
        for phrase in ["open Chrome", "open Spotify", "go to spotify", "open finder", "open downloads folder",
                       "open a new tab", "open techmeme.com", "search for projects", "open Spotify and play",
                       "type open projects", "open projects then delete", "show me the first link", "open the other window"] {
            #expect(try request(phrase) == nil)
        }
    }

    @Test func speechOnlyAndUnique() throws {
        let items = [Item("Projects", role: "link")]
        let intent = try #require(try request("go to Projets"))
        #expect(try intent.match(items) == "Projects")
        #expect(try intent.match(items + [Item("Projets", role: "tab")]) == "Projets")
        #expect(throws: SallyError.self) { try intent.match(items + items) }
        #expect(try request("click on Projets")?.match(items) == "Projects")
        #expect(try request("go to Projets", spoken: false)?.match(items) == nil)
        #expect(try request("open gym 26")?.match([Item("Gym 27", role: "link")]) == nil)
        #expect(try intent.match([Item("Projects", role: "button", aliases: ["Delete account"])]) == nil)
    }

    @Test func manualAndSpokenAppSwitches() throws {
        let input = "go to gym 26 playlist"
        for app in ["com.spotify.client", "com.apple.Safari"] {
            let result = try CommandResolution(input, parsed: Commands.parseSpeech(input), spoken: true,
                plannerReady: true, recent: RecentCommands(), pid: 10, bundleID: app,
                window: { nil }, visibleApps: { [] }, installedApps: { ["Spotify"] }, supportsSpan: { _ in false })
            if app == "com.spotify.client" {
                #expect(result.actions == [.desktop(.spotifyPlaylist("gym 26"))])
                #expect(result.screen == nil)
            } else {
                #expect(result.actions != [.desktop(.spotifyPlaylist("gym 26"))])
            }
        }
    }

    @Test func livePlayerWithoutHistory() throws {
        let recent = RecentCommands()
        for player in [MusicPlayer.spotify, .music] {
            let action = try recent.followUp("pause", pid: 42, bundleID: player.bundle, window: { nil })
            #expect(action == .desktop(.player(player, playing: false)))
        }
        #expect(try recent.followUp("pause", pid: 42, bundleID: "com.apple.Safari", window: { nil }) == nil)
    }
}
