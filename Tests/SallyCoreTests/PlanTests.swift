import SallyCore
import Testing

@Suite struct PlanTests {
    @Test func visualAnswerIsNeverAnAction() throws {
        let plan = try Plan(modelJSON: #"{"actions":["answer","open Chrome"]}"#)
        #expect(plan.actions.isEmpty)
        #expect(plan.answer == "open Chrome")
        #expect(throws: SallyError.self) {
            try Plan(modelJSON: #"{"actions":["answer","describe","open Chrome"]}"#)
        }
    }

    @Test func form() throws {
        let plan = try Plan(modelJSON: #"{"actions":["fill First name with Sam","fill Email with sam@example.org"]}"#)
        #expect(plan.actions == [.fill("First name", "Sam"), .fill("Email", "sam@example.org")])
        #expect(ActionPolicy.needsReview(plan.actions, planned: true))
        #expect(ActionPolicy.needsReview([.click("Submit")], planned: false))
        #expect(ActionPolicy.needsReview([.shortcut("return")], planned: false))
        #expect(!ActionPolicy.needsReview([.fill("Email", "sam@example.org")], planned: false))
    }

    @Test(arguments: ["confirm","stop","cancel","type x\n","show grid","click 4","click","new tab then press return","visit file:///etc","run a shell"])
    func rejectInvalidBatch(_ command: String) {
        #expect(throws: SallyError.self) {
            try Plan(modelJSON: #"{"actions":["new tab","\#(command)"]}"#)
        }
    }
}

@Suite struct TabPolicy {
    @Test func conversationalBoundaries() {
        #expect(Commands.parse("close this tab too") == [.closeTab])
        #expect(Commands.parseSpeech("close this tab too then open a new tab") == [.closeTab, .shortcut("command t")])
        #expect(Commands.parseSpeech("reopen the last closed tab too") == [.shortcut("command shift t")])
        #expect(Commands.parseSpeech("open a new tab as well") == [.shortcut("command t")])
        #expect(Commands.parseSpeech("pause this video too") == [.playback(playing: false)])
        #expect(Commands.parseSpeech("scroll down too") == [.scroll("down")])
        #expect(Commands.parseSpeech("highlight the first paragraph too") == [.selectParagraph(1, page: false)])
        #expect(Commands.parseSpeech("type close this tab too") == [.type("close this tab too")])
        #expect(Commands.parseSpeech("fill notes with me too") == [.fill("notes","me too")])
        #expect(Commands.parseSpeech("search for me too") == [.search("me too")])
        #expect(Commands.parseSpeech("click Me Too") == [.click("Me Too")])
        #expect(Commands.parseSpeech("select me too") == [.selectText("me too")])
        #expect(Commands.parseSpeech("confirm too") != [.confirm])
        #expect(Commands.parseSpeech("close tab two") != [.closeTab])
        #expect(Commands.parseSpeech("don't close this tab too") != [.closeTab])
        #expect(Commands.parseSpeech("close this tab to the right") != [.closeTab])
        #expect(Commands.parseSpeech("close this window too") == [.closeWindow])
        #expect(ActionPolicy.needsReview([.closeWindow], planned: false))
    }

    @Test func tabHomophonesAreSpeechOnly() {
        #expect(Commands.parseSpeech("open a new tab two") == [.shortcut("command t")])
        #expect(Commands.parseSpeech("close this tab to then close this tab two") == [.closeTab, .closeTab])
        #expect(Commands.parseSpeech("reopen the last closed tattoo") == [.shortcut("command shift t")])
        #expect(Commands.parseSpeech("type close this tab two") == [.type("close this tab two")])
        #expect(Commands.parseSpeech("close this time to") != [.closeTab])
        #expect(Commands.parseSpeech("close tab 2") != [.closeTab])
        #expect(Commands.parse("close this tab two") != [.closeTab])
        #expect(Commands.parse("reopen the last closed tattoo") == nil)
    }

    @Test func closing() {
        for phrase in ["close this tab", "close the current tab", "close tab", "close my active tab please",
                       "close this tab too", "Close this tab, too.", "close this tab as well",
                       "Could you also close this tab please?", "and close this tab too please",
                       "close this tab to", "close the current tab two", "close this tab 2"] {
            #expect(Commands.parseSpeech(phrase) == [.closeTab])
            #expect(!ActionPolicy.needsReview([.closeTab], planned: false))
            #expect(!ActionPolicy.needsReview([.closeTab], planned: true, request: phrase))
        }
        #expect(!ActionPolicy.needsReview([.closeTab, .shortcut("command t")], planned: false))
        #expect(ActionPolicy.needsReview([.closeTab], planned: true, request: "describe this page"))
        #expect(ActionPolicy.needsReview([.shortcut("command w")], planned: false))
        #expect(ActionPolicy.needsReview([.closeWindow], planned: false))
    }
}
