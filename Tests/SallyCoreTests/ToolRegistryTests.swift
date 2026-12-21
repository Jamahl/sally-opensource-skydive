import Testing
@testable import SallyCore

struct ToolRegistryTests {
    let screen = GoalScene(app: "Google Chrome", title: "Practice", controls: [
        .init(id: 1, role: "button", name: "Preview"),
        .init(id: 2, role: "button", name: "Play")
    ])

    @Test func nativeTools() throws {
        let examples: [(String, GoalStep.Tool, String, Action)] = [
            ("Show the files I downloaded", .folder, "Downloads", .folder(.downloads)),
            ("Bring Notes to the front", .window, "Notes", .focusWindow("Notes")),
            ("Return to the x.com tab", .chromeTab, "x.com", .chromeTab("x.com")),
            ("Stop the video for a moment", .playback, "pause", .playback(playing: false)),
            ("Take me to the previous screen", .history, "back", .history(forward: false)),
            ("Select the opening paragraph", .paragraph, "1", .selectParagraph(1, page: false)),
            ("Copy paragraph two", .copyParagraph, "2", .copyParagraph(2)),
            ("Select Perth", .selectText, "Perth", .selectText("Perth")),
            ("Take me to the third story", .article, "3", .webLink(3)),
            ("Locate Perth within this page", .findInPage, "Perth", .findInPage("Perth")),
            ("Get this popup out of my way", .overlay, "banner", .dismissOverlay("popup"))
        ]
        for (goal, tool, value, expected) in examples {
            let request = GoalRequest(goal: goal, screen: screen)
            #expect(request.suggestedTools(image: false).contains(tool))
            #expect(try request.move(for: .init(tool, value: value)).action == expected)
        }
        let edits = GoalRequest(goal: "Swap Perth for Sydney", screen: screen)
        #expect(try edits.move(for: .init(.replaceText, value: "replace Perth with Sydney")).summary == "Replaced text")
        let address = GoalRequest(goal: "Swap au and uk in the URL", screen: screen)
        #expect(try address.move(for: .init(.editAddress, value: "replace au with uk in the address bar")).summary == "Edited address")
    }

    @Test func pageLookupCannotFillAForm() throws {
        let scene = GoalScene(app: "Safari", title: "", controls: [.init(id: 1, role: "field", name: "City")])
        let request = GoalRequest(goal: "Could you locate Perth within this page", screen: scene)
        #expect(!request.suggestedTools(image: false).contains(.fill))
        #expect(throws: SallyError.self) { try request.move(for: .init(.fill, id: 1, value: "Perth")) }
        #expect(throws: SallyError.self) { try request.move(for: .init(.shortcut, value: "return")) }
        #expect(try request.move(for: .init(.findInPage, value: "Perth")).action == .findInPage("Perth"))
    }

    @Test func predictionsRequireSingleIntent() throws {
        let request = try #require(GoalRequest.quickIntent("Let me see the files I downloaded", app: "Finder"))
        #expect(request.quickAction(.init(.folder, value: "downloads")) == .folder(.downloads))
        #expect(request.quickAction(.init(.open, value: "Finder")) == nil)
        #expect(!ActionPolicy.needsReview([.folder(.downloads)], planned: true, request: request.goal))
        #expect(ActionPolicy.rules([.folder(.music)], planned: true, request: request.goal).contains("Model-generated actions"))
        for text in ["Where are my downloads?", "Show Downloads and copy the file", "Type open downloads",
                     "Delete my downloads", "Don't open downloads", "Show downloads then play a video"] {
            #expect(GoalRequest.quickIntent(text, app: "Finder") == nil)
        }
    }

    @Test func rejectsUntrustedProposals() throws {
        let intent = GoalRequest(goal: "Get the video playing again", screen: screen)
        for step in [GoalStep(.folder, value: "/tmp"), .init(.folder, value: "documents"),
                     .init(.click, id: 1), .init(.article, value: "1"), .init(.playback, value: "toggle"),
                     .init(.window, value: "Terminal"), .init(.copyParagraph, value: "1"),
                     .init(.findInPage, value: "secret"), .init(.paragraph, value: "0")] {
            #expect(throws: SallyError.self) { try intent.move(for: step) }
        }
        let question = GoalRequest(goal: "Where is Downloads?", screen: screen)
        #expect(throws: SallyError.self) { try question.move(for: .init(.folder, value: "downloads")) }
        let native = GoalRequest(goal: "Locate Perth", screen: .init(app: "Notes", title: "", controls: []))
        #expect(throws: SallyError.self) { try native.move(for: .init(.findInPage, value: "Perth")) }
        let url = GoalRequest(goal: "Swap au to uk in URL", screen: screen)
        for suffix in [" and press Enter", ""] {
            let replacement = suffix.isEmpty ? "evil" : "uk"
            #expect(throws: SallyError.self) {
                try url.move(for: .init(.editAddress, value: "replace au with " + replacement + " in the address bar" + suffix))
            }
        }
    }

    @MainActor @Test func repairBeforeDispatch() async throws {
        var steps = [GoalStep(.click, id: 1), .init(.playback, value: "play"), .init(.done, value: "Playing")]
        var performed = [Action]()
        let result = try await GoalLoop.run(goal: "Get the video playing again", initial: screen,
            refresh: { screen }, decide: { request, _ in
                if steps.count == 2 { #expect(!request.feedback.isEmpty) }
                return steps.removeFirst()
            }, perform: { move, _ in
                performed.append(move.action)
                return .observed(screen, "player active")
            })
        #expect(result.actions == 1)
        #expect(performed == [.playback(playing: true)])
    }
}
