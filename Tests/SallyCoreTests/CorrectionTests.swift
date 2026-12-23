import Testing
@testable import SallyCore

struct CorrectionTests {
    @Test(arguments: [
        ("Click the first… actually the second link", [Action.webLink(2)]),
        ("click the first actually the second link", [.webLink(2)]),
        ("click the first link actually the second", [.webLink(2)]),
        ("Click the first link, I mean the third one", [.webLink(3)]),
        ("click the first link no the second link", [.webLink(2)]),
        ("click the first, no, the second, actually the third link", [.webLink(3)]),
        ("click the first link in the sidebar actually the second", [.sectionLink(2, "sidebar")]),
        ("click the first article in the newest section, sorry, the third article", [.sectionLink(3, "newest")]),
        ("click Cancel, no, Save", [.click("Save")]),
        ("click the save no the cancel button", [.click("cancel")]),
        ("open Safari, actually Chrome", [.launch("Chrome")]),
        ("open Safari actually open Chrome", [.launch("Chrome")]),
        ("open safari actually chrome", [.launch("chrome")]),
        ("click Cancel, I mean Save", [.click("Save")]),
        ("click the red button actually the blue button", [.click("blue")]),
        ("scroll down no scroll up", [.scroll("up")]),
        ("scroll down actually up", [.scroll("up")]),
        ("go back, actually go forward", [.history(forward: true)]),
        ("new tab actually new window", [.shortcut("command n")]),
        ("search for cats, actually search for dogs", [.search("dogs")]),
        ("set volume to fifty actually thirty", [.volume(.level(30))]),
        ("open Safari then click the first actually the second link", [.launch("Safari"), .webLink(2)]),
        ("can you click the first actually the second link", [.webLink(2)])
    ])
    func usesTheFinalChoice(_ phrase: String, _ expected: [Action]) {
        #expect(Commands.parseSpeech(phrase) == expected)
    }

    // Titles, searches and literal text can contain the same words.
    @Test(arguments: [
        ("click what actually happened to flight 370", [Action.click("what actually happened to flight 370")]),
        ("click who actually won the election", [.click("who actually won the election")]),
        ("click how founders actually close deals", [.click("how founders actually close deals")]),
        ("click is AI actually the future", [.click("is AI actually the future")]),
        ("click there is no going back", [.click("there is no going back")]),
        ("click love actually", [.click("love actually")]),
        ("search for love actually", [.search("love actually")]),
        ("search for what actually causes rain", [.search("what actually causes rain")]),
        ("search for no country for old men", [.search("no country for old men")]),
        ("search for things I mean to do", [.search("things I mean to do")]),
        ("click the best deal, no contract", [.click("best deal, no contract")]),
        ("click No, thanks", [.click("No, thanks")]),
        ("click there's no place like home", [.click("there's no place like home")]),
        ("click no", [.click("no")]),
        ("click the no button", [.click("no")]),
        ("type the first actually the second", [.type("the first actually the second")]),
        ("dictate open Safari, I mean Chrome", [.type("open Safari, I mean Chrome")])
    ])
    func leavesOrdinaryWordsAlone(_ phrase: String, _ expected: [Action]) {
        #expect(Commands.parseSpeech(phrase) == expected)
    }

    @Test func retractionsAndReviewsStillApply() {
        #expect(Commands.parseSpeech("click Send, actually don't") == [.cancel])
        #expect(Commands.parseSpeech("click the first link, no wait") == [.cancel])
        let send = Commands.parseSpeech("click Cancel, I mean Send")
        #expect(send == [.click("Send")])
        #expect(ActionPolicy.needsReview(send ?? [], planned: false))
    }

    @Test func unfinishedCorrectionsGoToThePlanner() {
        #expect(Commands.parseSpeech("click Save, actually find me the cheapest flight to Perth") == nil)
    }
}
