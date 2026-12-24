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
        ("click Cancel I mean Save", [.click("Save")]),
        ("click Play, no, Stop", [.click("Stop")]),
        ("click record I mean stop", [.click("stop")]),
        ("click Yes wait No", [.click("No")]),
        ("click Yes, wait, No", [.click("No")]),
        ("click settings wait no profile", [.click("profile")]),
        ("click the first link in the second section actually the third section", [.sectionLink(1, "third")]),
        ("click the search button, no, the menu button", [.click("menu")]),
        ("click the first story under top stories actually the second", [.sectionLink(2, "top stories")]),
        ("open Safari I mean Chrome", [.launch("Chrome")]),
        ("click the first link uh actually the second", [.webLink(2)]),
        ("click the first link um no the second link", [.webLink(2)]),
        ("open Safari actually Chrome then go to techmeme.com", [.launch("Chrome"), .visit("https://techmeme.com")]),
        ("click the first actually the second link then type hello", [.webLink(2), .type("hello")]),
        ("search for cats then click the first actually the second result", [.search("cats"), .webLink(2)]),
        ("click the red button actually the blue button", [.click("blue button")]),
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
        ("click the art of saying no the right way", [.click("art of saying no the right way")]),
        ("click the EU says no the UK says yes", [.click("EU says no the UK says yes")]),
        ("click the day I said no the story of my life", [.click("day I said no the story of my life")]),
        ("click the good news actually the best news", [.click("good news actually the best news")]),
        ("click the link I mean it this time", [.click("link I mean it this time")]),
        ("click the article no wait times at the DMV", [.click("article no wait times at the DMV")]),
        ("click the headline oh no the economy", [.click("headline oh no the economy")]),
        ("click the EU says no the second time", [.click("EU says no the second time")]),
        ("click the post I mean business", [.click("post I mean business")]),
        ("open the article about scratch that itch", [.launch("the article about scratch that itch")]),
        ("type hello scratch that", [.type("hello scratch that")]),
        ("search for scratch that", [.search("scratch that")]),
        ("search for lock and open doors, sorry, windows", [.search("lock and open doors, sorry, windows")]),
        ("click the I mean it button", [.click("I mean it")]),
        ("click the Scratch that itch button", [.click("Scratch that itch")]),
        ("click there are apples or rather for sale", [.click("there are apples or rather for sale")]),
        ("open love actually review", [.launch("love actually review")]),
        ("open the Sorry app", [.launch("the Sorry app")]),
        ("open the no code app", [.launch("the no code app")]),
        ("open yes no maybe", [.launch("yes no maybe")]),
        ("open Mail no thanks", [.launch("Mail no thanks")]),
        ("search for dogs, I mean it", [.search("dogs, I mean it")]),
        ("search for the first, actually the second amendment", [.search("the first, actually the second amendment")]),
        ("click who won the first actually the second race", [.click("who won the first actually the second race")]),
        ("type hello then click the first actually the second", [.type("hello then click the first actually the second")]),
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
        #expect(Commands.parseSpeech("click Send I mean don't") == [.cancel])
        #expect(Commands.parseSpeech("click Send scratch that") == [.cancel])
        #expect(Commands.parseSpeech("click buy now wait no") == [.cancel])
        let send = Commands.parseSpeech("click Cancel, I mean Send")
        #expect(send == [.click("Send")])
        #expect(ActionPolicy.needsReview(send ?? [], planned: false))
    }

    @Test func unfinishedCorrectionsGoToThePlanner() {
        #expect(Commands.parseSpeech("click Save, actually find me the cheapest flight to Perth") == nil)
    }
}
