import SallyCore
import Testing

@Suite struct BrowserRequestTests {
    @Test func browserPhrasesBeatAppLauncher() {
        #expect(Commands.parseSpeech("Can you switch to my next tab please") == [.shortcut("control tab")])
        #expect(Commands.parseSpeech("Switch to my previous tab") == [.shortcut("control shift tab")])
        #expect(Commands.parseSpeech("Open one more window") == [.shortcut("command n")])
        #expect(Commands.parseSpeech("Open up find on this page") == [.shortcut("command f")])
        #expect(Commands.parseSpeech("Switch to Notes") == [.launch("Notes")])
        #expect(Commands.parseSpeech("Could you highlight the address bar for me") == [.shortcut("command l")])
        #expect(Commands.parseSpeech("Can you select the web address please") == [.shortcut("command l")])
        #expect(Commands.parseSpeech("Would you switch to the tab before this one") == [.shortcut("control shift tab")])
    }

    @Test func requireOneMatchingNavigationToken() throws {
        let examples = [
            ("Can we focus the browser address field", "9", "command l"),
            ("Take me back to the previous web page", "A", "command ["),
            ("Please go one page forward", "B", "command ]"),
            ("Zoom this website in a little", "C", "command ="),
            ("Could you make the page smaller", "D", "command -")
        ]
        for (text, expected, keys) in examples {
            let request = try #require(BrowserRequest(text))
            for token in Array("0123456789ABCD").map(String.init) + ["A\n", "CC", ""] {
                #expect(request.verifiedAction(token: token) == (token == expected ? .shortcut(keys) : nil))
            }
        }
    }

    @Test func rejectMixedTargetsAndLiteralContent() {
        let rejected = [
            "Type go back one page", "I want you to enter zoom out in the field",
            "Can we go back one page and copy the link", "Go forward one page actually cancel",
            "Please fill the address field with Main Street", "I need to copy the current url",
            "Can you go back to the browser", "Zoom in on the map", "Don't make the page smaller",
            "Can you zoom out on the picture", "Zoom out twice", "Would you open zoom in a window",
            "Go forward one page then take me back", "Put zoom out in the input box"
        ]
        for text in rejected { #expect(BrowserRequest(text) == nil) }
    }

    @Test func neverRouteQuotesOrCorrections() {
        let rejected = ["Don't open a new tab", "Open a new tab actually cancel that",
                        "Please type open a new tab", "Dictate go down", "Is this a new window?",
                        "I need a new tab and then search online", "Move the current tab to the right",
                        "Give me a new tab with my email", "I want two new tabs", "You want a new tab",
                        "I want a new tab\nopen a window", "Please write I need another tab"]
        for text in rejected { #expect(BrowserRequest(text) == nil) }
        #expect(Commands.parseSpeech("I need a fresh tab actually don't") == [.cancel])
        #expect(Commands.parseSpeech("Do not refresh this page") == [.cancel])
        #expect(Commands.parseSpeech("Dictate open a new tab actually cancel that") ==
                [.type("open a new tab actually cancel that")])
    }

    @Test func neverExecuteAnUnverifiedToken() throws {
        let choices: [(String,Action)] = [
            ("Can I get one more tab please", .shortcut("command t")),
            ("I need a separate window", .shortcut("command n")),
            ("Take me to the next tab", .shortcut("control tab")),
            ("Take me to the previous tab", .shortcut("control shift tab")),
            ("Give this page a refresh", .shortcut("command r")),
            ("Go down a little bit", .scroll("down")), ("Go up a little bit", .scroll("up")),
            ("Bring up the find bar", .shortcut("command f"))
        ]
        for (index, pair) in choices.enumerated() {
            let request = try #require(BrowserRequest(pair.0))
            for token in ["0","1","2","3","4","5","6","7","8","9","11","1\n","", "click"] {
                #expect(request.verifiedAction(token: token) == (token == String(index + 1) ? pair.1 : nil))
            }
        }
        #expect(BrowserRequest("Open a new tab in a new window")?.verifiedAction(token:"1") == nil)
        #expect(BrowserRequest("Go down then up")?.verifiedAction(token:"6") == nil)
    }
}

extension BrowserRequestTests {
    @Test func existingTabRequests() {
        for phrase in ["We have an open tab in Chrome with x.com, can you find it?",
                       "Find the tab with X dot com", "Switch to my X tab in Google Chrome",
                       "Can you find the X.com tab?", "Find my Twitter tab"] {
            #expect(Commands.parseSpeech(phrase) == [.chromeTab("x.com")])
        }
        #expect(Commands.parseSpeech("find the second x.com tab") == [.chromeTab("x.com", 2)])
        #expect(Commands.parseSpeech("find the YouTube tab") == [.chromeTab("youtube.com")])
        #expect(Commands.parseSpeech("find the tab called Team roadmap") == [.chromeTab("team roadmap")])
        #expect(Commands.parseSpeech("type find the X.com tab") == [.type("find the X.com tab")])
        #expect(Commands.parseSpeech("don't find my x.com tab") != [.chromeTab("x.com")])
        #expect(Commands.tabMatches("x.com", address: "https://mobile.x.com/home", title: "Home"))
        #expect(!Commands.tabMatches("x.com", address: "https://notx.com/x.com", title: "x.com"))
        #expect(!Commands.tabMatches("x.com", address: "https://x.com.example.org/", title: "x.com"))
        #expect(Commands.tabMatches("team roadmap", address: "https://example.org/", title: "Team Roadmap – Docs"))
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["find the X.com tab"]}"#) }
    }
}
