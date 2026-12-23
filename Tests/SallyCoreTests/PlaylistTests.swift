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
