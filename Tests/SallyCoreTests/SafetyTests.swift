import Testing
@testable import SallyCore

struct SafetyTests {
    private let rule = "Terminal and automation apps"

    @Test(arguments: ["Terminal", "iTerm2", "Warp", "Ghostty", "kitty", "Script Editor", "Tabby",
                      "ターミナル com.apple.Terminal", "i term", "キティ net.kovidgoyal.kitty"])
    func textAndReturnNeedReviewInATerminal(_ app: String) {
        let risky: [Action] = [.type("rm -r notes"), .shortcut("return"), .fieldReturn, .shortcut("command v"),
                               .input(field: nil, value: "ls"), .fill("Search", "ls"), .personal(.email, field: nil)]
        for action in risky {
            #expect(ActionPolicy.rules([action], planned: false, app: app).contains(rule))
            #expect(ActionPolicy.needsReview([action], planned: false, app: app))
        }
        #expect(!ActionPolicy.needsReview([.scroll("down")], planned: false, app: app))
        #expect(!ActionPolicy.needsReview([.shortcut("command t")], planned: false, app: app))
    }

    @Test func ordinaryAppsAreUnchanged() {
        for app in ["Notes", "Google Chrome com.google.Chrome", "Mail", "Hello Kitty Island", "Parallels Desktop com.parallels.desktop.console", "Determinate"] {
            #expect(!ActionPolicy.needsReview([.type("hello")], planned: false, app: app))
            #expect(!ActionPolicy.entersTerminal([.fieldReturn], app: app))
        }
        #expect(ActionPolicy.rules([.type("hello")], planned: false).isEmpty)
    }

    @Test func theAppThatReceivesTheTextDecides() {
        #expect(!ActionPolicy.entersTerminal([.launch("Notes"), .type("hello")], app: "Terminal"))
        #expect(ActionPolicy.entersTerminal([.launch("Terminal"), .type("ls")], app: "Notes"))
        #expect(ActionPolicy.entersTerminal([.focusWindow("Terminal"), .type("ls"), .shortcut("return")], app: "Notes"))
        #expect(ActionPolicy.entersTerminal([.focusWindow("under the cursor"), .type("ls")], app: "Terminal"))
        #expect(!ActionPolicy.entersTerminal([.type("hello"), .launch("Terminal")], app: "Notes"))
    }

    @Test(arguments: ["merge pull request", "deploy", "replace", "replace all", "log out", "Log Out…", "block",
                      "uninstall", "shut down", "cancel subscription", "Cancel my subscription", "Cancel flight",
                      "Signout", "Restart…", "Check out", "Force push", "report spam"])
    func consequentialClicksNeedReview(_ label: String) {
        #expect(ActionPolicy.needsReview([.click(label)], planned: false))
        #expect(ActionPolicy.needsReview(Commands.parseSpeech("click " + label) ?? [], planned: false))
    }

    @Test(arguments: ["Cancel", "log", "Blog", "Report.pdf", "Release notes", "Order history", "Out of office", "Pull requests"])
    func similarLabelsKeepTheirRules(_ label: String) {
        let expected: Set<String> = label == "Order history" ? ["order"] : []
        #expect(ActionPolicy.rules([.click(label)], planned: false) == expected)
    }

    @Test(arguments: ["Check out our blog", "Restart video", "Cancel download of flight.pdf", "Cancel"])
    func harmlessLabelsNeedNoReview(_ label: String) {
        #expect(ActionPolicy.rules([.click(label)], planned: false).isEmpty)
    }

    @Test(arguments: ["Check out", "Check out now", "Restart", "Restart Now", "Cancel my free subscription"])
    func fullPhrasesNeedReview(_ label: String) {
        #expect(!ActionPolicy.rules([.click(label)], planned: false).isEmpty)
        #expect(Set(ActionPolicy.clickWords).isSuperset(of: ActionPolicy.rules([.click(label)], planned: false)))
    }
}
