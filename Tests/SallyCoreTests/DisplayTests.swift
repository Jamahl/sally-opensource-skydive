import Testing
@testable import SallyCore

struct DisplayTests {
    @Test func namedPlayer() {
        for phrase in ["pause Spotify", "can you pause the music on Spotify", "pause Spotify please"] {
            let actions = Commands.parseSpeech(phrase)
            #expect(actions == [.desktop(.player(.spotify, playing: false))])
            #expect(!ActionPolicy.needsReview(actions ?? [], planned: false, app: "Chrome"))
        }
        #expect(Commands.parseSpeech("resume Apple Music") == [.desktop(.player(.music, playing: true))])
        #expect(Commands.parseSpeech("pause video") == [.playback(playing: false)])
        #expect(Commands.parseSpeech("type pause Spotify") == [.type("pause Spotify")])
    }
    @Test func browserDisplay() {
        for phrase in ["open a new Chrome browser in this window", "open a new window in Chrome", "open another Chrome window here", "open a new Chrome browser", "open Chrome and open a new window"] {
            #expect(Commands.parseSpeech(phrase) == [.desktop(.browserWindow("Chrome"))])
        }
        #expect(Commands.parseSpeech("open a new tab in Chrome") == [.launch("Chrome"), .shortcut("command t")])
    }
}
