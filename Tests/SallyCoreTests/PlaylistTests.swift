import Foundation
import Testing
@testable import SallyCore

struct PlaylistTests {
    @Test func commands() {
        for phrase in ["play the first song in this playlist", "play the first track", "play song number one"] {
            let actions = Commands.parseSpeech(phrase)
            #expect(actions == [.desktop(.track(1))])
            #expect(!ActionPolicy.needsReview(actions ?? [], planned: false))
        }
        #expect(Commands.parseSpeech("play the third song from the playlist") == [.desktop(.track(3))])
        #expect(Commands.parseSpeech("type play the first song in this playlist") == [.type("play the first song in this playlist")])
        #expect(Commands.parseSpeech("play Spotify") == [.desktop(.player(.spotify, playing: true))])
    }

    @Test func spokenPlaylistRouting() throws {
        for phrase in ["open the podcats playlist on spotify", "Open the podcats play list on Spotify.",
                       "Open the podcats playlist, on Spotify.", "Open the podcats playlist on Spotify, please.",
                       "Open the podcats playlist Spotify", "Open the podcats playlist on Spotify for me",
                       "Open the podcats playlist on Spotify app", "open my Spotify playlist called podcats"] {
            let actions = try SpokenApp.bind(Commands.parseSpeech(phrase), input: phrase, spoken: true, names: { ["Spotify"] })
            #expect(actions == [.desktop(.spotifyPlaylist("podcats"))], Comment(rawValue: phrase))
        }
        #expect(Commands.parseSpeech("type open the podcats playlist on spotify") == [.type("open the podcats playlist on spotify")])
        #expect(Commands.parseSpeech("don't open the podcats playlist on spotify") != [.desktop(.spotifyPlaylist("podcats"))])
    }

    @Test func playlistInFocusedSpotify() throws {
        var recent = RecentCommands()
        let expected = Action.desktop(.spotifyPlaylist("gym 26"))
        func follow(_ phrase: String, app: String = MusicPlayer.spotify.bundle) throws -> Action? {
            try recent.followUp(phrase, pid: 23, bundleID: app, window: { nil })
        }
        #expect(try follow("go to gym 26 playlist") == expected)
        recent.record(.launch("Spotify"), app: "Spotify", pid: 23)
        #expect(try follow("Now go to the Gym 26 playlist.") == expected)
        #expect(try follow("open my gym 26 play list") == expected)
        #expect(try follow("go to gym 26 playlist", app: MusicPlayer.music.bundle) == nil)
        #expect(try follow("type go to gym 26 playlist") == nil)
        #expect(try follow("don't go to gym 26 playlist") == nil)
        #expect(try follow("open Notes then go to gym 26 playlist") == nil)
        #expect(Commands.parseSpeech("open spotify and go to gym 26 playlist") == [.launch("spotify"), expected])
        #expect(Commands.parseSpeech("go to gym 26 playlist") != [expected])
    }

    @Test func libraryNavigation() throws {
        let action = Action.desktop(.spotifyPlaylist("podcast"))
        for phrase in ["open podcast playlist on spotify", "open my podcast playlist in Spotify", "show me the playlist called podcast on Spotify"] {
            #expect(Commands.parseSpeech(phrase) == [action])
            #expect(Commands.parse(phrase) == [action])
        }
        #expect(!ActionPolicy.needsReview([action], planned: false))
        #expect(Commands.parseSpeech("type open podcast playlist on spotify") == [.type("open podcast playlist on spotify")])
        func line(_ title: String, _ x: Int, _ y: Int) -> PlaylistRow.Line {
            (title, CGRect(x: x, y: y, width: 70, height: 16))
        }
        let box = CGRect(x: 0, y: 0, width: 1200, height: 900)
        let base = [line("Your Library", 28, 90), line("Podcasts", 118, 140),
                    line("Podcast", 83, 200), line("Podcast • Someone", 83, 222)]
        let gym = base + [line("Gym 25", 83, 270), line("Playlist • Me", 83, 292),
                          line("Gym 26", 83, 340), line("Playlist • Me", 83, 362)]
        for title in ["Gym 26", "gym twenty-six", "gym twenty six", "gym26"] {
            #expect(try PlaylistRow.library(title, in: gym, window: box).title == "Gym 26")
        }
        #expect(throws: SallyError.self) { try PlaylistRow.library("gym 27", in: gym, window: box) }
        let list = base + [line("Podcasts", 83, 541), line("Playlist • Me", 83, 565)]
        #expect(try PlaylistRow.library("podcast", in: list, window: box).point == CGPoint(x: 118, y: 549))
        #expect(throws: SallyError.self) { try PlaylistRow.library("podcast", in: base, window: box) }
        let duplicate = list + [line("Podcasts", 83, 605), line("Playlist • Someone", 83, 629)]
        for name in ["podcats", "pod casts", "podacsts"] {
            #expect(try PlaylistRow.library(name, in: list, window: box).title == "Podcasts")
        }
        #expect(throws: SallyError.self) { try PlaylistRow.library("podcats", in: duplicate, window: box) }
        #expect(throws: SallyError.self) { try PlaylistRow.library("podcats", in: base, window: box) }
        let literal = list + [line("Podcats", 83, 605), line("Playlist • Someone", 83, 629)]
        #expect(try PlaylistRow.library("podcats", in: literal, window: box).title == "Podcats")
        #expect(throws: SallyError.self) { try PlaylistRow.library("podcast", in: duplicate, window: box) }
        let exact = list + [line("Podcast", 83, 605), line("Playlist • Someone", 83, 629)]
        #expect(try PlaylistRow.library("podcast", in: exact, window: box).point.y == 613)
    }

    @Test func rows() {
        func line(_ text: String, _ x: Int, _ y: Int) -> PlaylistRow.Line {
            (text, CGRect(x: x, y: y-7, width: 14, height: 14))
        }
        let window = CGRect(x: 0, y: 0, width: 1200, height: 950)
        let base = [line("Library", 10, 130), line("Title", 340, 100), line("#", 310, 100),
                    line("Album", 655, 100), line("First", 390, 150), line("Artist",390,170),
                    line("Record",655,160), line("3:11",850,160), line("Next",390,206),
                    line("Record",655,216), line("4:20",850,216), line("Recommendation",990,150)]
        func find(_ n: Int, _ extra: [PlaylistRow.Line]) -> String? {
            PlaylistRow.locate(n, in: base + extra, window: window)?.title
        }
        #expect(find(1, [line("2",310,216)]) == "First")
        #expect(find(2, [line("2",310,216)]) == "Next")
        #expect(find(1, [line("12",310,216)]) == nil)
        #expect(find(11, [line("12",310,216)]) == "First")
        #expect(find(1, [line("2",310,216),line("7",310,160)]) == nil)
        #expect(find(1, []) == nil)
        #expect(find(1, [line("2",310,216),line("Other",400,150)]) == nil)
    }
}
