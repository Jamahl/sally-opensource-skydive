import Foundation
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

    @Test func placementCommands() {
        for phrase in ["move this window to the other screen", "move this window to the other display", "send it to the other monitor"] {
            let actions = Commands.parseSpeech(phrase)
            #expect(actions == [.desktop(.place(.init(display: .other, size: .keep)))])
            #expect(!ActionPolicy.needsReview(actions ?? [], planned: false, app: "Chrome"))
        }
        #expect(Commands.parseSpeech("move this window to the other display and maximize it") == [.desktop(.place(.init(display: .other, size: .layout(.maximize))))])
        #expect(Commands.parseSpeech("move this window to my external monitor and resize it to 75 percent") == [.desktop(.place(.init(display: .external, size: .percent(75))))])
        #expect(Commands.parseSpeech("make this window bigger") == [.desktop(.place(.init(size: .scale(120))))])
        #expect(Commands.parseSpeech("resize it to 1200 by 800") == [.desktop(.place(.init(size: .points(1200,800))))])
        #expect(Commands.parseSpeech("type move this window to the other screen") == [.type("move this window to the other screen")])
        #expect(WindowPlacement.parse("resize it to 200%") == nil)
    }

    @Test func placementFrames() {
        let area = CGRect(x: -1440, y: -90, width: 1440, height: 900)
        let source = CGRect(x: 300, y: 100, width: 1800, height: 600)
        let moved = WindowPlacement(display: .other, size: .keep).frame(in: area, current: source)
        #expect(moved == CGRect(x: -1440, y: 60, width: 1440, height: 600))
        let resized = WindowPlacement(size: .percent(75)).frame(in: area, current: moved)
        #expect(area.contains(resized))
        #expect(resized.size == CGSize(width: 1080, height: 675))
    }
}
