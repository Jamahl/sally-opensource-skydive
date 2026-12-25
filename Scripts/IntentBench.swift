// Use the local planner with synthetic scenes. No Mac actions are dispatched.
import Foundation
#if canImport(SallyCore)
import SallyCore
#endif

@main struct IntentBench {
    static let tests: [(String, Action)] = [
        ("bring up the place where my downloads land", .folder(.downloads)),
        ("let me see the files I downloaded", .folder(.downloads)),
        ("pull up my Documents directory", .folder(.documents)),
        ("show me my Pictures directory in Finder", .folder(.pictures)),
        ("bring up the desktop folder for me", .folder(.desktop)),
        ("take me into the folder with my movies", .folder(.movies)),
        ("put this video on pause", .playback(playing: false)),
        ("get the video playing again", .playback(playing: true)),
        ("take me back one page", .history(forward: false)),
        ("move forward one page", .history(forward: true)),
        ("highlight paragraph number two for me", .selectParagraph(2, page: false)),
        ("select the opening paragraph here", .selectParagraph(1, page: false)),
        ("put paragraph three on my clipboard", .copyParagraph(3)),
        ("take me to article number two", .webLink(2)),
        ("pull up the leading story", .webLink(1)),
        ("locate Perth within this page", .findInPage("Perth")),
        ("highlight the words blue sky", .selectText("blue sky")),
        ("get this popup out of my way", .dismissOverlay("popup")),
        ("bring the Notes window forward", .focusWindow("Notes")),
        ("take me to the existing Chrome tab for x.com", .chromeTab("x.com")),
        ("I need a fresh browser tab", .shortcut("command t")),
        ("bring up Safari", .launch("Safari")),
        ("put Perth in the City field", .fill("City", "Perth")),
        ("hit the Preview control", .click("Preview"))
    ]
    // Separate evaluation set. Keep these out of examples and tool prompts.
    static let holdout: [(String, Action)] = [
        ("I'd like to browse my downloads in Finder", .folder(.downloads)),
        ("Show the directory containing my documents", .folder(.documents)),
        ("Get the Pictures folder up on screen", .folder(.pictures)),
        ("Switch over to the Chrome tab I have open for github.com", .chromeTab("github.com")),
        ("Put the Calendar window in front", .focusWindow("Calendar")),
        ("Stop this video for a moment", .playback(playing: false)),
        ("Resume the movie I was watching", .playback(playing: true)),
        ("Return to the page I was just reading", .history(forward: false)),
        ("Jump to the fourth headline", .webLink(4)),
        ("I'd like paragraph five highlighted", .selectParagraph(5, page: false)),
        ("Copy the opening paragraph for me", .copyParagraph(1)),
        ("See if Melbourne is on the current page", .findInPage("Melbourne")),
        ("Clear that banner from view", .dismissOverlay("banner")),
        ("Set my City to Fremantle", .fill("City", "Fremantle")),
        ("Give me a look at Preview", .click("Preview")),
        ("Launch the Notes application for me", .launch("Notes"))
    ]
    static let desktop: [(String, Action)] = [
        ("hover over Preview", .desktop(.gesture(.hover, "Preview", nil))),
        ("right click the Preview button", .desktop(.gesture(.rightClick, "Preview", nil))),
        ("double click Card", .desktop(.gesture(.doubleClick, "Card", nil))),
        ("drag Card to Tray", .desktop(.gesture(.drag, "Card", "Tray"))),
        ("move the mouse over the Tray", .desktop(.gesture(.hover, "Tray", nil))),
        ("bring up the context menu for Card", .desktop(.gesture(.rightClick, "Card", nil))),
        ("put the window over on the right", .desktop(.arrange(.right))),
        ("maximize the current window", .desktop(.arrange(.maximize))),
        ("use the View menu to zoom in", .menu("View", "Zoom In")),
        ("please use the menu to hide the toolbar", .menu("View", "Hide Toolbar")),
        ("undo my last change", .shortcut("command z")),
        ("copy this selection", .shortcut("command c"))
    ]

    static let practice = GoalScene(app: "Google Chrome", title: "Practice", site: "example.org",
                                    controls: [.init(id: 1, role: "field", name: "City"), .init(id: 2, role: "button", name: "Preview")])
    static var reader: GoalScene {
        var scene = GoalScene(app: "Reader", title: "Practice", controls: practice.controls + [
            .init(id: 3, role: "button", name: "Card"), .init(id: 4, role: "button", name: "Tray")])
        scene.menus = ["View > Zoom In", "View > Hide Toolbar"]
        return scene
    }

    static func main() async throws {
        if let index = CommandLine.arguments.firstIndex(of: "--compare") {
            do { return try await PlannerCompare.run(CommandLine.arguments.suffix(from: index + 1).map { $0 }) }
            catch {
                print("Stopped:", error.localizedDescription)
                exit(1)
            }
        }
        let desktopMode = CommandLine.arguments.contains("--desktop")
        let heldOut = CommandLine.arguments.contains("--holdout")
        let prefixes = ["", "Please ", "Could you ", "Can you ", "Would you ", "Sally, please ",
                        "I want you to ", "I'd like you to ", "Could you please ", "Would you kindly "]
        let scene = desktopMode ? reader : practice
        let client = Glimmer()
        try await client.warm()
        var samples = [Int](), hits = 0
        for prefix in prefixes.prefix(CommandLine.arguments.contains("--full") ? 10 : 1) {
            for (phrase, expected) in desktopMode ? desktop : heldOut ? holdout : tests {
                if CommandLine.arguments.contains("--page-only") {
                    guard case .findInPage = expected else { continue }
                }
                let request = GoalRequest(goal: prefix + phrase, screen: scene)
                var conversation = Conversation(screen: scene.shown())
                try await client.read(conversation) // The app does this while the person is talking.
                let start = ContinuousClock.now
                conversation.ask(request.goal, screen: scene.shown(for: request.goal))
                var prediction = "error"
                var success = false
                do {
                    let step = try await client.next(conversation)
                    prediction = step.line
                    success = try request.move(for: step).action == expected
                } catch { prediction += " " + error.localizedDescription }
                let ms = Int((ContinuousClock.now - start) / .milliseconds(1))
                samples.append(ms)
                if success { hits += 1 }
                print(success ? "PASS" : "MISS", ms, request.goal, "=>", prediction)
            }
        }
        guard !samples.isEmpty else { throw SallyError("No matching scenarios.") }
        samples.sort()
        print("First step", hits, "/", samples.count, "p50", samples[samples.count/2], "p95", samples[samples.count*95/100], "ms")
    }
}
