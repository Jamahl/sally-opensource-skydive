import Testing
@testable import SallyCore

struct TargetIntentTests {
    @Test func linkActions() {
        for (phrase, effect) in [("open the second link in a background tab", LinkEffect.background),
                                 ("command click the second link", .background),
                                 ("right-click the second link", .context),
                                 ("hover over the second link", .hover),
                                 ("copy the second link’s address", .copy),
                                 ("copy the address of the second article", .copy),
                                 ("copy the URL of the second link", .copy),
                                 ("open the second article in a new tab", .newTab)] {
            #expect(Commands.parseSpeech(phrase) == [.linkEffect(effect, 2, .main, nil)])
        }
        #expect(Commands.parseSpeech("copy the second link in the newest section") == [.linkEffect(.copy, 2, .main, "newest")])
        #expect(Commands.parseSpeech("open the first visible link in a background tab") == [.linkEffect(.background, 1, .visible, nil)])
        #expect(Commands.parseSpeech("type copy the second link") == [.type("copy the second link")])
        #expect(Commands.parseSpeech("click the second link") == [.webLink(2)])
    }

    @Test func textRanges() throws {
        let text = "🙂 Tuesday and Tuesday"
        let edit = try #require(TextReplacement("replace the second Tuesday with Friday"))
        #expect(Commands.parseSpeech("replace the second Tuesday with Friday") == [.replaceText(edit)])
        #expect(try edit.range(in:text).location == "🙂 Tuesday and ".utf16.count)
        let ambiguous = try #require(TextReplacement("replace Tuesday with Friday"))
        #expect(throws:SallyError.self) { try ambiguous.range(in:text) }
        #expect(TextReplacement("replace au with uk in the address bar") == nil)
        #expect(Commands.parseSpeech("type replace Tuesday with Friday") == [.type("replace Tuesday with Friday")])
    }

    @Test func finderDestinations() {
        for phrase in ["Open my downloads folder.", "open downloads", "open my download folder",
                       "show me Downloads", "go to downloads", "open downloads in Finder",
                       "in Finder, open Downloads", "take me to my downloads folder"] {
            #expect(Commands.parseSpeech(phrase) == [.folder(.downloads)], "\(phrase)")
        }
        #expect(Commands.parseSpeech("open Finder then open downloads") == [.launch("Finder"), .folder(.downloads)])
        #expect(Commands.parseSpeech("type open downloads") == [.type("open downloads")])
        #expect(Commands.parseSpeech("open Music") == [.launch("Music")])
        #expect(Commands.parseSpeech("open downloads in Chrome") != [.folder(.downloads)])
    }

    @Test func objectTypes() {
        #expect(Commands.parseSpeech("search this page for price") == [.findInPage("price")])
        #expect(Commands.parseSpeech("find Perth on this page") == [.findInPage("Perth")])
        #expect(Commands.parseSpeech("search this site for price") == nil)
        #expect(Commands.parseSpeech("open my downloads folder") == [.folder(.downloads)])
        #expect(Commands.parseSpeech("open Music") == [.launch("Music")])
        #expect(Commands.parseSpeech("open my music folder") == [.folder(.music)])
        for phrase in ["select Australia from the country dropdown", "select the first three files",
                       "select rows two through five", "set the date to next Friday", "set the slider to 30 percent",
                       "set brightness to 50 percent", "set playback speed to 1.5", "switch to desktop two"] {
            #expect(Commands.parseSpeech(phrase) == nil)
        }
    }
}

struct SearchScopeTests {
    @Test(arguments: [("search for coffee cups", true), ("search the web for coffee cups", false), ("search online for coffee cups", false),
                      ("go to amazon.com and search for coffee cups", true), ("open a new tab and search for coffee cups", false),
                      ("search for cups then click the first link", false), ("open Notes", false)])
    func onlyAnUnclearSearchIsWeighed(phrase: String, unclear: Bool) throws {
        #expect(Commands.mayMeanThisSite(try #require(Commands.parseSpeech(phrase)), said: phrase) == unclear)
    }
}
