import Testing
@testable import SallyCore

struct ToolRegistryTests {
    @Test func everyCommandReachesItsAction() throws {
        var screen = GoalScene(app: "Google Chrome", title: "Practice", controls: [
            .init(id: 1, role: "button", name: "Card"), .init(id: 2, role: "button", name: "Tray"), .init(id: 3, role: "field", name: "City")])
        screen.menus = ["View > Zoom In"]
        let examples: [(String, Action)] = [
            ("click 1", .click("Card")), ("focus 3", .focus("City")), ("key command n", .shortcut("command n")), ("scroll down", .scroll("down")),
            ("menu view > zoom in", .menu("View", "Zoom In")), ("open Notes", .launch("Notes")), ("settings Displays", .settings(.displays)),
            ("folder downloads", .folder(.downloads)), ("window Notes", .focusWindow("Notes")), ("tab x.com", .chromeTab("x.com")),
            ("system set volume to 40", .volume(.level(40))), ("playback pause", .playback(playing: false)), ("history back", .history(forward: false)),
            ("article 3", .webLink(3)), ("find Perth", .findInPage("Perth")), ("selectParagraph 1", .selectParagraph(1, page: false)),
            ("copyParagraph 2", .copyParagraph(2)), ("selectText Perth", .selectText("Perth")), ("dismiss popup", .dismissOverlay("popup")),
            ("hover 1", .desktop(.gesture(.hover, "Card", nil))), ("drag 1 2", .desktop(.gesture(.drag, "Card", "Tray"))),
            ("arrange left", .desktop(.arrange(.left))), ("remind ring Dana", .remind(try Reminder("ring Dana")))
        ]
        let request = GoalRequest(goal: "do it, ring Dana", screen: screen)
        for (line, action) in examples {
            #expect(try request.move(for: #require(GoalStep(line: line))).action == action, "\(line)")
        }
        #expect(try request.move(for: #require(GoalStep(line: "replaceText replace Perth with Sydney"))).summary == "Replaced text")
        #expect(try request.move(for: #require(GoalStep(line: "editAddress replace au with uk in the address bar"))).summary == "Edited address")
    }

    /// Muse's ordinary steps run without asking. The ones that send, delete or buy never do.
    @Test func reviewsCoverConsequencesNotEveryStep() {
        for action in [Action.click("Add Reminder"), .fill("Title", "x"), .shortcut("command n"), .focus("City"), .menu("View", "Zoom In"), .folder(.music)] {
            if case .menu = action { continue }
            #expect(ActionPolicy.rules([action]).isEmpty, "\(action)")
        }
        for action in [Action.click("Send message"), .click("Buy now"), .click("Delete"), .shortcut("return"), .shortcut("command q"), .launch("Terminal"), .bluetooth(false)] {
            #expect(!ActionPolicy.rules([action]).isEmpty, "\(action)")
        }
    }
}
