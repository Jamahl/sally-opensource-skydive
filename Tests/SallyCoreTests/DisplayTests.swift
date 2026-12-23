import Foundation
import Testing
@testable import SallyCore

struct DisplayTests {
    @Test func spokenApps() throws {
        for phrase in ["play Spotify", "play spot if I", "play some music on Spotify", "resume my Spotify please"] {
            #expect(Commands.parseSpeech(phrase) == [.desktop(.player(.spotify, playing: true))])
        }
        for phrase in ["open up Spotify", "open the Spotify app", "open Spotify for me", "open spot ify", "can you open Spotify please"] {
            let bound = try SpokenApp.bind(Commands.parseSpeech(phrase), input: phrase, spoken: true, names: { ["Spotify"] })
            #expect(bound == [.launch("Spotify")])
        }
        #expect(Commands.parseSpeech("type play spot if I") == [.type("play spot if I")])
        #expect(Commands.parseSpeech("play my song by Spotify") != [.desktop(.player(.spotify, playing: true))])
        #expect(SpokenApp.correction("devon", among: ["Devin", "Spotify"]) == "Devin")
        #expect(SpokenApp.correction("devon", among: ["Devin", "Devon"]) == nil)
        #expect(SpokenApp.correction("devon", among: ["Devin", "Devan"]) == nil)
        #expect(SpokenApp.correction("devon", among: ["Demon"]) == nil)
    }

    @MainActor @Test func playerLifecycle() async throws {
        var launches = 0, sends = 0
        var states: [Bool?] = [nil, false, false, true]
        try await MusicPlayer.spotify.control(playing: true, running: false, launch: { launches += 1 },
            state: { states.removeFirst() }, send: { sends += 1 })
        try await MusicPlayer.spotify.control(playing: true, running: true, launch: { launches += 1 },
            state: { true }, send: { sends += 1 })
        try await MusicPlayer.spotify.control(playing: false, running: false, launch: { launches += 1 },
            state: { true }, send: { sends += 1 })
        #expect(launches == 1 && sends == 1)
    }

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
        #expect(WindowPlacement.command("resize it to 200%") == nil)
    }

    @Test func browserTransfers() throws {
        for phrase in ["move that browser window to my other screen", "move that browser window to my other display",
                       "move this web browser over to the other monitor", "send the browser to the second display"] {
            let actions = Commands.parseSpeech(phrase)
            #expect(actions == [.desktop(.place(.init(display: .other, size: .keep, browser: "browser")))])
            #expect(!ActionPolicy.needsReview(actions ?? [], planned: false))
        }
        #expect(Commands.parseSpeech("move that Chrome browser window to my other screen and maximize it") ==
            [.desktop(.place(.init(display: .other, size: .layout(.maximize), browser: "chrome")))])
        #expect(Commands.parseSpeech("move that window to my other monitor") == [.desktop(.place(.init(display: .other, size: .keep)))])
        #expect(Commands.parseSpeech("type move that browser window to my other screen") == [.type("move that browser window to my other screen")])
        var screen = GoalScene(app: "Chrome", title: "", controls: [])
        screen.menus = ["Window > Tile Left"]
        let request = GoalRequest(goal: "could you move that big browser window to my other screen", screen: screen)
        #expect(throws: SallyError.self) { try request.nativeAction(.arrange, value: "left") }
        #expect(throws: SallyError.self) { try request.nativeAction(.menu, value: "Window > Tile Left") }
        let snap = GoalRequest(goal: "tile the window on the left", screen: screen)
        #expect(try snap.nativeAction(.arrange, value: "left") == .desktop(.arrange(.left)))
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

extension DisplayTests {
    @Test func visibleAppReferences() {
        let apps = ["Spotify", "Google Chrome"]
        #expect(Commands.namedWindow("click Play in Spotify", apps: { apps }) == [.focusWindow("Spotify"), .click("Play")])
        #expect(Commands.namedWindow("scroll down in Chrome", apps: { apps }) == [.focusWindow("Google Chrome"), .scroll("down")])
        #expect(Commands.namedWindow("type click Play in Spotify", apps: { apps }) == nil)
        #expect(Commands.namedWindow("click Play in Spotify", apps: { [] }) == nil)
    }
    @Test func displayReferences() {
        #expect(Commands.parseSpeech("switch to Spotify on the other screen") == [.focusWindow("Spotify on other display")])
        #expect(Commands.parseSpeech("click Play on the other monitor") == [.focusWindow("other display"), .click("Play")])
        #expect(Commands.parseSpeech("click Play in Spotify on my laptop screen") == [.focusWindow("Spotify on laptop display"), .click("Play")])
        #expect(Commands.parseSpeech("on the other screen, scroll down") == [.focusWindow("other display"), .scroll("down")])
        #expect(Commands.parseSpeech("pause Spotify on the other screen") == [.desktop(.player(.spotify, playing: false))])
        #expect(Commands.parseSpeech("what's open on the other screen?") == [.describeDisplay("what's open on the other screen?")])
        #expect(Commands.parseSpeech("describe the other display") == [.describeDisplay("describe the other display")])
        #expect(Commands.parseSpeech("where is Spotify") == [.describeDisplay("where is Spotify")])
        #expect(Commands.parseSpeech("type click Play on the other monitor") == [.type("click Play on the other monitor")])
        #expect(DisplayReference("other display")?.subject == "")
        #expect(DisplayReference("Spotify on other display")?.subject == "Spotify")
        #expect(DisplayReference("what's open on the other screen?")?.subject == "what's open")
    }
}

extension DisplayTests {
    @Test func fullScreenRequests() throws {
        for phrase in ["make that chrome browser full screen", "put this Google Chrome window into full-screen mode", "can you make Chrome fullscreen please", "enter full screen in Chrome"] {
            let actions = Commands.parseSpeech(phrase)
            #expect(actions == [.desktop(.fullScreen(true, browser: "chrome"))])
            #expect(!ActionPolicy.needsReview(actions ?? [], planned: false))
        }
        #expect(Commands.parseSpeech("fullscreen Chrome") == [.desktop(.fullScreen(true, browser: "chrome"))])
        #expect(Commands.parseSpeech("resize this window to 75% of this screen") == [.desktop(.place(.init(size: .percent(75))))])
        #expect(Commands.parseSpeech("go full screen") == [.desktop(.fullScreen(true, browser: nil))])
        #expect(Commands.parseSpeech("exit full screen") == [.desktop(.fullScreen(false, browser: nil))])
        #expect(Commands.parseSpeech("take that Safari window out of fullscreen") == [.desktop(.fullScreen(false, browser: "safari"))])
        #expect(Commands.parseSpeech("toggle full screen") == [.shortcut("command control f")])
        #expect(Commands.parseSpeech("maximize that Chrome browser") == [.desktop(.place(.init(size: .layout(.maximize), browser: "chrome")))])
        #expect(Commands.parseSpeech("resize that Chrome window to 75 percent") == [.desktop(.place(.init(size: .percent(75), browser: "chrome")))])
        #expect(Commands.parseSpeech("type make that Chrome browser full screen") == [.type("make that Chrome browser full screen")])
        #expect(WindowPlacement.command("make that video full screen") == nil)
        let request = GoalRequest(goal: "make the window full screen", screen: GoalScene(app: "Chrome", title: "", controls: []))
        #expect(throws: SallyError.self) { try request.nativeAction(.arrange, value: "maximize") }
    }
}

extension DisplayTests {
    @Test func conversationalTransfers() throws {
        for phrase in ["make this browser screen go to the other display",
                       "can you make this browser go over to my other screen?",
                       "get that web browser onto the second monitor",
                       "I'd like this browser window moved to the other monitor",
                       "I want this browser screen on my other display",
                       "send this browser across to another screen",
                       "move the browser to my other screen"] {
            let expected: [Action] = [.desktop(.place(.init(display: .other, size: .keep, browser: "browser")))]
            #expect(Commands.parseSpeech(phrase) == expected)
            #expect(Commands.parse(phrase) == expected)
        }
        #expect(Commands.parseSpeech("would you mind moving my window to my external monitor") ==
            [.desktop(.place(.init(display: .external, size: .keep)))])
        #expect(Commands.parseSpeech("make my Chrome browser screen go to the external monitor and maximize it") ==
            [.desktop(.place(.init(display: .external, size: .layout(.maximize), browser: "chrome")))])
        #expect(Commands.parseSpeech("make that browser screen full screen") == [.desktop(.fullScreen(true, browser: "browser"))])
        #expect(Commands.parseSpeech("type make this browser screen go to the other display") ==
            [.type("make this browser screen go to the other display")])
        #expect(Commands.parseSpeech("go to the other screen") == [.focusWindow("other display")])
    }

    @Test func plannerCanOnlyTransferTheRequestedWindow() throws {
        let input = "could you move that big Chrome browser window over to the other display"
        let scene = GoalScene(app: "Google Chrome", title: "", controls: [])
        let request = GoalRequest(goal: input, screen: scene)
        #expect(request.suggestedTools(image: false) == [.arrange, .ask])
        let prompt = try PlannerPrompt(request, image: false)
        #expect(prompt.format.contains(#""enum":["transfer","Which window should I move?"]"#))
        #expect(try request.move(for: .init(.arrange, value: "transfer")).action ==
            .desktop(.place(.init(display: .other, size: .keep, browser: "chrome"))))
        #expect(throws: SallyError.self) { try request.nativeAction(.arrange, value: "right") }
        for phrase in ["don't move this browser to the other screen", "type move Chrome to the other display",
                       "move this window to the other screen and delete it", "move this tab to the other monitor"] {
            #expect(WindowPlacement.transfer(phrase, planned: true) == nil)
        }
    }
}

extension DisplayTests {
    @Test func resizeAfterFullScreen() {
        let half = Action.desktop(.place(.init(size: .percent(50), browser: "chrome")))
        for phrase in ["resize the Chrome browser to 50%", "resize that Chrome window to fifty percent", "resize Chrome to 50 per cent"] {
            #expect(Commands.parseSpeech(phrase) == [half])
        }
        #expect(Commands.parseSpeech("resize it to fifty percent") == [.desktop(.place(.init(size: .percent(50))))])
        #expect(Commands.parseSpeech("type resize the Chrome browser to 50%") == [.type("resize the Chrome browser to 50%")])
    }
}
