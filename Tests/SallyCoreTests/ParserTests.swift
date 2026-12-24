import Foundation
import CoreGraphics
@testable import SallyCore
import Testing

@Suite struct ParserTests {
    @Test func blueInkOnLightAndDarkButtons() throws {
        let blue = try #require(ControlColour("blue icon"))
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for background: CGFloat in [0, 1] {
            context.setFillColor(gray: background, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            context.setFillColor(red: 0, green: 0.45, blue: 1, alpha: 1)
            context.fill(CGRect(x: 56, y: 56, width: 8, height: 8))
            let badge = try #require(context.makeImage())
            #expect(!blue.matches(badge))
            context.fillEllipse(in: CGRect(x: 15, y: 15, width: 34, height: 34))
            let icon = try #require(context.makeImage())
            #expect(blue.matches(icon))
            #expect(ControlColour("red icon")?.matches(icon) == false)
        }
    }

    @Test func colourTargets() {
        #expect(Commands.parseSpeech("click on the blue icon") == [.click("blue icon")])
        #expect(Commands.parseSpeech("click the blue icon on the right") == [.click("blue icon on the right")])
        #expect(Commands.parseSpeech("tap the green button") == [.click("green button")])
        #expect(Commands.parseSpeech("type click the blue icon") == [.type("click the blue icon")])
        #expect(Commands.parseSpeech("click the gear icon") == [.click("gear")])
    }

    @Test func telegramDrafts() {
        let text = "what is the profit and loss for each position"
        let expected = [Action.telegramDraft(text)]
        #expect(Commands.parseSpeech("write in telegram \"\(text)\"") == expected)
        #expect(Commands.parse("write in Telegram “\(text)”") == expected)
        #expect(Commands.parseSpeech("right in the telegram input what's the profit and loss each position") ==
            [.telegramDraft("what's the profit and loss each position")])
        #expect(Commands.parse("right in telegram hello") != [.telegramDraft("hello")])
        #expect(Commands.parseSpeech("write in Telegram Hello, then press enter and open Spotify") ==
            [.telegramDraft("Hello, then press enter and open Spotify")])
        #expect(Commands.parseSpeech("dictate write in telegram hello") == [.type("write in telegram hello")])
        #expect(Commands.parseSpeech("don't write in Telegram hello") != [.telegramDraft("hello")])
        #expect(!ActionPolicy.needsReview(expected, planned: false))
        #expect(ActionPolicy.needsReview(expected, planned: true))
    }

    @Test func personalEdition() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        func open(_ site: String) -> Action? { Commands.navigation("open " + site, defaults: defaults) }
        #expect(open("the Guardian") == .visit("https://theguardian.com"))
        defaults.set("uk", forKey: GuardianEdition.preference)
        #expect(open("the Guardian") == .visit("https://theguardian.com/uk"))
        #expect(open("the Guardian Australia") == .visit("https://theguardian.com/au"))
        #expect(open("theguardian.com") == .visit("https://theguardian.com"))
        defaults.set("invalid", forKey: GuardianEdition.preference)
        #expect(open("Guardian") == .visit("https://theguardian.com"))
    }

    @Test func additiveBrowsing() throws {
        #expect(Commands.parseSpeech("open up a new tab and browse to theguardian.com/uk") == [.shortcut("command t"), .visit("https://theguardian.com/uk")])
        let guardian = Action.newTabVisit("https://theguardian.com")
        for phrase in ["open up the Guardian as well", "also open the Guardian", "open the Guardian too",
                       "can you open the Guardian in a new tab please?", "open the Guardian, as well."] {
            #expect(Commands.parseSpeech(phrase) == [guardian], Comment(rawValue: phrase))
            #expect(Commands.parse(phrase) == [guardian])
        }
        #expect(!ActionPolicy.needsReview([guardian], planned: false))
        let uk = try #require(Commands.webURL("theguardian.com/uk"))
        #expect(Commands.addressMatches("https://www.theguardian.com/uk", requested: uk))
        #expect(!Commands.addressMatches("https://www.theguardian.com/au", requested: uk))
        #expect(!Commands.addressMatches("https://theguardian.com.example.com/uk", requested: uk))
        #expect(Commands.parseSpeech("open the Guardian") == [.visit("https://theguardian.com")])
        #expect(Commands.parseSpeech("open theguardian.com/au as well") == [.newTabVisit("https://theguardian.com/au")])
        #expect(Commands.parseSpeech("open example dot com/News too") == [.newTabVisit("https://example.com/News")])
        #expect(Commands.parseSpeech("also open Hacker News") == [.newTabVisit("https://news.ycombinator.com")])
        #expect(Commands.parseSpeech("type open up the Guardian as well") == [.type("open up the Guardian as well")])
        #expect(Commands.parseSpeech("don't open the Guardian too") != [guardian])
        var recent = RecentCommands()
        #expect(try recent.followUp("and the Guardian", pid: 1, window: { nil }) == nil)
        recent.record(.visit("https://techmeme.com"), app: "Chrome", pid: 1)
        #expect(try recent.followUp("and the Guardian", pid: 1, window: { nil }) == guardian)
        #expect(try recent.followUp("Reddit too", pid: 1, window: { nil }) == .newTabVisit("https://reddit.com"))
        #expect(try recent.followUp("and the Guardian", pid: 2, window: { nil }) == nil)
        #expect(try recent.followUp("and the unknown site", pid: 1, window: { nil }) == nil)
    }

    @Test func typingAfterLaunch() {
        let pair: [Action] = [.launch("Apps"), .type("Stremio")]
        #expect(Commands.parseSpeech("Open Apps and type in Stremio") == pair)
        #expect(Commands.parseSpeech("Open Apps then enter Stremio") == pair)
        #expect(Commands.parseSpeech("type in Stremio") == [.type("Stremio")])
        #expect(Commands.parseSpeech("enter blue shoes then click Send") == [.type("blue shoes then click Send")])
        #expect(Commands.parseSpeech("dictate in the morning") == [.type("in the morning")])
        #expect(Commands.parseSpeech("enter") == [.shortcut("return")])
        #expect(ActionPolicy.rules(pair, planned: false).isEmpty)
        #expect(!ActionPolicy.rules(pair, planned: true).isEmpty)
        #expect(!ActionPolicy.rules([.launch("Terminal"), .type("text")], planned: false).isEmpty)
        #expect(!ActionPolicy.rules(pair + [.shortcut("return")], planned: false).isEmpty)
    }

    @Test func visibleReferences() {
        #expect(Commands.parseSpeech("Click on the Guardian logo.") == [.click("Guardian logo")])
        #expect(Commands.parseSpeech("Click on the tweet by Marc") == [.click("tweet by Marc")])
        #expect(Commands.parseSpeech("Click on that article by Satya") == [.click("article by Satya")])
        #expect(Commands.parseSpeech("Open the story from Alex") == [.click("story from Alex")])
        #expect(Commands.parseSpeech("Click on the link in grid 20.") == [.grid("link 20")])
        #expect(Commands.parseSpeech("Click the button in grid cell twenty") == [.grid("button 20")])
        #expect(Commands.parseSpeech("Click grid 20") == [.grid("click 20")])
        #expect(Commands.parseSpeech("Click the link in grid 37") == nil)
    }

    @Test func scopedArticles() {
        #expect(Commands.parseSpeech("Click on the first article in the newest section.") == [.sectionLink(1, "newest")])
        #expect(Commands.parseSpeech("Can you click the 2nd story under Latest News?") == [.sectionLink(2, "latest news")])
        #expect(Commands.parse("open story number two from the Sports section") == [.sectionLink(2, "sports")])
        #expect(Commands.parseSpeech("open Techmeme then click the first link in Newest") ==
                [.visit("https://techmeme.com"), .sectionLink(1, "newest")])
        #expect(Commands.parse("click on the first article") == [.webLink(1)])
        #expect(Commands.parseSpeech("type click the first article in Newest") == [.type("click the first article in Newest")])
        #expect(Commands.parseSpeech("type open touch me") == [.type("open touch me")])
        #expect(Commands.parseSpeech("go to takememe.com") == [.visit("https://takememe.com")])
    }

    @Test func spokenRetractionsAndLiteralText() {
        for phrase in ["Click Send, actually, don’t.", "Close this tab, no, wait!",
                       "Press Delete, nevermind", "Please don't close this tab"] {
            #expect(Commands.parseSpeech(phrase) == [.cancel])
        }
        #expect(Commands.parseSpeech("type close this tab actually don't") == [.type("close this tab actually don't")])
        #expect(Commands.parseSpeech("Could you highlight the address bar for me") == [.shortcut("command l")])
        #expect(Commands.parseSpeech("Can you select the web address please") == [.shortcut("command l")])
        #expect(Commands.parseSpeech("Would you switch to the tab before this one") == [.shortcut("control shift tab")])
        #expect(Commands.parseSpeech("Go to the browser tab after this one") == [.shortcut("control tab")])
        #expect(Commands.parseSpeech("highlight the web address in the document") == [.selectText("the web address in the document")])
    }

    @Test func controls() {
        #expect(Commands.parse("Stop listening.") == [.stop])
        #expect(Commands.parse("Show commands") == [.help])
        #expect(Commands.parse("confirm") == [.confirm])
        #expect(Commands.parse("CANCEL") == [.cancel])
        #expect(Commands.parse("Could you please switch to Chrome?") == [.launch("Chrome")])
        #expect(Commands.parse("open example dot com") == [.visit("https://example.com")])
        #expect(Commands.parse("Go to http://localhost:8080/Test") == [.visit("http://localhost:8080/Test")])
        for phrase in ["scroll down", "scroll down on the browser", "scroll the page down", "scroll down in this webpage"] {
            #expect(Commands.parseSpeech(phrase) == [.scroll("down")])
        }
        #expect(Commands.parseSpeech("scroll the browser up") == [.scroll("up")])
        #expect(Commands.parseSpeech("type scroll down") == [.type("scroll down")])
        #expect(Commands.parse("click on Save Changes") == [.click("Save Changes")])
        #expect(Commands.parse("click the Continue button") == [.click("Continue")])
        #expect(Commands.parse("open new tab") == [.shortcut("command t")])
        #expect(Commands.parse("focus the First Name field") == [.focus("First Name")])
    }

    @Test func speechPreservesLiterals() {
        #expect(Commands.parse("type Stop, then click Send!") == [.type("Stop, then click Send!")])
        #expect(Commands.parse("press tab then type Paß at + 3.14") == [.shortcut("tab"), .type("Paß at + 3.14")])
        #expect(Commands.parse("fill the Email field with Jam plus work at example dot org.") ==
                [.fill("Email", "Jam+work@example.org")])
        #expect(Commands.parse("fill Notes with Meet at nine.") == [.fill("Notes", "Meet at nine.")])
        #expect(Commands.parse("put Perth in the city field") == [.fill("city", "Perth")])
        #expect(Commands.describe(.fill("Name", "Jane")) == "Fill “Name” with “Jane”")
    }

    @Test func chains() {
        #expect(Commands.parse("Open Safari, and then new tab") == [.launch("Safari"), .shortcut("command t")])
        #expect(Commands.parse("fill name with Ari then fill city with London") ==
                [.fill("name", "Ari"), .fill("city", "London")])
        #expect(Commands.parse("next field then press enter") == [.shortcut("tab"), .shortcut("return")])
    }

    @Test func shortcuts() {
        #expect(Commands.parse("Press Shift Command T.") == [.shortcut("command shift t")])
        #expect(Commands.normalizeShortcut("ctrl+alt+cmd+left arrow") == "command control option left")
        #expect(Commands.normalizeShortcut("forward delete") == "forwarddelete")
        #expect(Commands.normalizeShortcut("cmd left bracket") == "command [")
        #expect(Commands.normalizeShortcut("command shift ;") == "command shift ;")
        #expect(Commands.normalizeShortcut("Command shift f12") == "command shift f12")
        #expect(Commands.normalizeShortcut("cmd cmd x") == nil)
        #expect(Commands.normalizeShortcut("shift") == nil)
        #expect(Commands.normalizeShortcut("command foo") == nil)
    }

    @Test func pointerAndGrid() {
        #expect(Commands.parse("show grid then zoom fourteen then click seven") ==
                [.grid("show"), .grid("zoom 14"), .grid("click 7")])
        #expect(Commands.parse("drag 7 to 12") == [.grid("drag 7 to 12")])
        #expect(Commands.parse("right click") == [.pointer("right click")])
        #expect(Commands.parse("double click here") == [.pointer("double click")])
        #expect(Commands.parse("double click twenty-six") == [.grid("double click 26")])
        #expect(Commands.parse("move to thirty six") == [.grid("move 36")])
    }

    @Test(arguments: [
        "open Safari then sort this calendar", "copy then confirm", "stop then click", "cancel then type yes",
        "press command return and delete", "click 37", "drag 0 to 1", "zoom 300",
        "type foo\npress enter", "open /Applications/TextEdit.app", "open Foo; launch Safari",
        "open $(whoami)", "open file:///tmp/foo", "visit javascript:alert(1)", "open https://good.test@evil.test"
    ])
    func noPartialActions(_ request: String) {
        #expect(Commands.parse(request) == nil)
    }

    @Test(arguments: [
        "file://example.org", "data:text/html,hi", "https://user:pass@test.com", "http://example.com:0",
        "https://go%6fgle.com", "https://evil.test\\@safe.test", "https://untrusted..com",
        "https://-test.example", "google.com:65536", "https://192.168.999.3", "https://example.com/a b"
    ])
    func rejectAmbiguousSites(_ site: String) {
        #expect(Commands.webURL(site) == nil)
    }
}

@Suite struct BrowserCommands {
    @Test(arguments: ["open a new tab", "Open new tab.", "new tab", "Open up a new tab", "create a new tab please"])
    func tab(_ text: String) {
        #expect(Commands.parse(text) == [.shortcut("command t")])
    }

    @Test(arguments: ["open Chrome and open a new tab", "open Chrome open a new tab", "new tab in Chrome", "open Chrome then new tab"])
    func browserSequence(_ text: String) throws {
        let actions = try #require(Commands.parse(text))
        #expect(actions == [.launch("Chrome"), .shortcut("command t")])
        #expect(!ActionPolicy.needsReview(actions, planned: false))
        #expect(!ActionPolicy.needsReview(actions, planned: true))
    }
    @Test func preserveIntent() {
        #expect(Commands.parse("tab") == [.shortcut("tab")])
        #expect(Commands.parse("type open a new tab") == [.type("open a new tab")])
        #expect(ActionPolicy.needsReview([.launch("Chrome"), .shortcut("return")], planned: false))
    }
}

@Suite struct LinkCommands {
    @Test(arguments: ["click the second link", "Click on the second main link.",
                      "open the 2nd headline", "click link number two", "follow the second story",
                      "click the main link 2", "could you open the second article?"])
    func ordinal(_ text: String) {
        #expect(Commands.parse(text) == [.webLink(2)])
    }

    @Test func intent() {
        #expect(Commands.parse("click the second page link") == [.webLink(2, order: .page)])
        #expect(Commands.parse("click 2") == [.grid("click 2")])
        #expect(Commands.parse("click Second Avenue") == [.click("Second Avenue")])
        #expect(Commands.parse("type click the second link") == [.type("click the second link")])
    }

    @Test func rankedStories() {
        #expect(Commands.parseSpeech("click on the second link") == [.webLink(2)])
        #expect(Commands.parseSpeech("click the second visible link") == [.webLink(2, order: .visible)])
        #expect(Commands.parseSpeech("open story #2") == [.webLink(2)])
        #expect(Commands.parseSpeech("open story number 42") == [.webLink(42)])
        #expect(Commands.parseSpeech("click 42") == nil)
        #expect(Commands.parseSpeech("open Hacker News then click on the second link") == [.visit("https://news.ycombinator.com"), .webLink(2)])
        #expect(Commands.parseSpeech("go to hacker news dot com") == [.visit("https://hackernews.com")])
    }
}

@Suite struct BrowserInputs {
    @Test func browserSearch() {
        let search = Action.search("the best decision models")
        #expect(Commands.parseSpeech("search for the best decision models") == [search])
        #expect(Commands.parseSpeech("Could you please search for the best decision models?") == [search])
        #expect(Commands.parseSpeech("open a new tab and search for the best decision models") == [.shortcut("command t"), search])
        #expect(Commands.parseSpeech("search for the best decision models then press enter") == [search])
        #expect(Commands.parseSpeech("search for the best decision models then click the first link") == [search, .webLink(1)])
        #expect(Commands.parseSpeech("search for copy and paste in C++") == [.search("copy and paste in C++")])
        #expect(Commands.parse("search for cafés & tea") == [.search("cafés & tea")])
        #expect(Commands.parseSpeech("search for cats actually don't") == [.cancel])
        #expect(Commands.parseSpeech("don't search for cats") == [.cancel])
        #expect(Commands.parseSpeech("dictate search for cats") == [.type("search for cats")])
        #expect(Commands.parseSpeech("type search for cats") == [.type("search for cats")])
        #expect(ActionPolicy.rules([.shortcut("command t"), search], planned: false).isEmpty)
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["search for something else"]}"#) }
    }

    @Test func namedInputs() {
        #expect(Commands.parse("Type local AI into the search box") == [.fill("search", "local AI")])
        #expect(Commands.parse("search this site for Local AI") == [.fill("Search", "Local AI")])
        #expect(Commands.parse("Fill username with sam underscore lee") == [.fill("username", "sam_lee")])
        #expect(Commands.parse("Enter Jam dot H into the user name field") == [.fill("user name", "Jam.H")])
        #expect(Commands.parse("Type into the search bar Perth cafés") == [.fill("search", "Perth cafés")])
        #expect(Commands.parse("Click on the search box") == [.focus("search")])
        #expect(Commands.parse("Type Sam in the username box") == [.fill("username", "Sam")])
        #expect(Commands.parse("dictate Sam in the username box") == [.type("Sam in the username box")])
        #expect(Commands.parse("Type try this in the morning") == [.type("try this in the morning")])
    }
}

@Suite struct MacRequests {
    @Test(arguments: ["go to tech meme.com", "navigate to Tech Meme dot com", "take me to Techmeme",
                      "visit the website techmeme.com", "Techmeme dot com", "can you please go to techmeme.com?"])
    func navigate(_ phrase: String) throws {
        let actions = try #require(Commands.parse(phrase))
        #expect(actions == [.visit("https://techmeme.com")])
        #expect(!ActionPolicy.needsReview(actions, planned: true))
    }
    @Test func browser() throws {
        #expect(Commands.parse("open example dot com/News in Chrome") == [.browserVisit("https://example.com/News","chrome")])
        #expect(Commands.parse("click on the first main link") == [.webLink(1)])
        #expect(Commands.parse("type example.com") == [.type("example.com")])
        #expect(Commands.parse("go to https://good.com@bad.com") == nil)
        let plan = try Plan(modelJSON: #"{"actions":["navigate to tech meme.com"]}"#)
        #expect(!ActionPolicy.needsReview(plan.actions, planned: true))
    }
    @Test func namedNavigation() {
        #expect(Commands.parse("click on Leaderboards") == [.click("Leaderboards")])
        #expect(!ActionPolicy.needsReview([.click("Leaderboards")], planned: true, request: "go to the menu and click on leaderboards"))
        #expect(ActionPolicy.needsReview([.click("Delete")], planned: true, request: "click Delete"))
        #expect(ActionPolicy.needsReview([.click("Other")], planned: true, request: "click Leaderboards"))
    }
    @Test func settings() {
        #expect(Commands.parse("Open Wi-Fi settings") == [.settings(.wifi)])
        #expect(Commands.parse("turn off Bluetooth") == [.bluetooth(false)])
        #expect(ActionPolicy.needsReview([.bluetooth(false)], planned: false))
        #expect(Commands.parse("turn the volume down by 10 percent") == [.volume(.adjust(-10))])
        #expect(Commands.parse("set volume to 40%") == [.volume(.level(40))])
        #expect(Commands.parse("set volume to 180%") == nil)
        #expect(Commands.parse("unmute") == [.volume(.muted(false))])
    }
}

@Suite struct Sequences {
    @Test func speechBoundaries() {
        #expect(Commands.parseSpeech("Open chrome go to touch me then click the first main link") ==
                [.launch("chrome"), .visit("https://techmeme.com"), .webLink(1)])
        #expect(Commands.parse("open Chrome go to example dot com") == [.launch("Chrome"), .visit("https://example.com")])
        #expect(Commands.parseSpeech("type go to touch me") == [.type("go to touch me")])
        #expect(Commands.parse("go to touch me") == nil)
        #expect(Commands.parseSpeech("go to touch me then click Submit") == nil)
    }
    @Test func browserAndForms() throws {
        let browser = try #require(Commands.parse("Open Chrome, go to Techmeme, then click the first main link"))
        #expect(browser == [.launch("Chrome"), .visit("https://techmeme.com"), .webLink(1)])
        #expect(!ActionPolicy.needsReview(browser, planned: false))
        let form = try #require(Commands.parse("Type blue shoes into the search box and fill city with Perth then click Preview"))
        #expect(form == [.fill("search", "blue shoes"), .fill("city", "Perth"), .click("Preview")])
        #expect(!ActionPolicy.needsReview(form, planned: false))
        #expect(ActionPolicy.needsReview(form + [.click("Submit")], planned: false))
        #expect(Commands.parse("open Safari and open a new tab then scroll down") == [.launch("Safari"), .shortcut("command t"), .scroll("down")])
        #expect(Commands.parse("go to Techmeme and click on Leaderboards") == [.visit("https://techmeme.com"), .click("Leaderboards")])
        #expect(Commands.parse("dictate click here and open Chrome") == [.type("click here and open Chrome")])
        #expect(Commands.parse("scroll down then do something strange") == nil)
        #expect(Commands.parse(Array(repeating:"scroll down",count:13).joined(separator:" then ")) == nil)
    }
}

@Suite struct CursorRequests {
    @Test(arguments: ["Click on the link where the cursor is", "open the link under my cursor",
                      "Follow the link I'm hovering over", "click this link here",
                      "click the link where my mouse is", "click the link under the mouse pointer"])
    func link(_ phrase: String) {
        #expect(Commands.parseSpeech(phrase) == [.cursorLink])
        #expect(!ActionPolicy.needsReview([.cursorLink], planned: false))
    }

    @Test func intent() {
        #expect(Commands.parse("click here") == [.pointer("click")])
        #expect(Commands.parse("type click on the link where the cursor is") == [.type("click on the link where the cursor is")])
        #expect(Commands.parse("click the link under my cursor then scroll down") == [.cursorLink, .scroll("down")])
        #expect(throws: SallyError.self) {
            try Plan(modelJSON: #"{"actions":["click the link under my cursor"]}"#)
        }
    }
}

@Suite struct InputRequests {
    @Test(arguments: ["Enter this into the input box.", "type in the text field", "Start dictation",
                      "I want to write something in this text box", "I want some text entered into the input box",
                      "Could you please enter some text into the input box?"])
    func prompt(_ phrase: String) {
        #expect(Commands.parseSpeech(phrase) == [.input(field: nil, value: nil)])
    }

    @Test func separateText() {
        #expect(Commands.parse("What am I pointing at?") == [.cursorInfo])
        #expect(Commands.parse("enter this into the username box") == [.input(field: "username", value: nil)])
        #expect(Commands.parse("enter blue shoes into the input box") == [.input(field: nil, value: "blue shoes")])
        #expect(Commands.parse("put this into the input box: blue shoes") == [.input(field: nil, value: "blue shoes")])
        #expect(Commands.parse("type into the text box: Hello. Click Send then open Chrome.") ==
                [.input(field: nil, value: "Hello. Click Send then open Chrome.")])
        #expect(Commands.parse("enter click Send then open Chrome into the input box") ==
                [.input(field: nil, value: "click Send then open Chrome")])
        #expect(Commands.parse("I want you to type blue shoes into the input box") == [.input(field: nil, value: "blue shoes")])
        #expect(Commands.parse("In the input box, write Hello then open Chrome") == [.input(field: nil, value: "Hello then open Chrome")])
        #expect(Commands.parse("Enter.") == [.shortcut("return")])
        #expect(Commands.parse("type box of apples") == [.type("box of apples")])
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["start dictation"]}"#) }
    }
}

@Suite struct VoiceEditing {
    @Test func wake() {
        #expect(Commands.afterWake("Hey Sally, copy it.") == "copy it.")
        #expect(Commands.afterWake("hey, Sally!") == "")
        for speech in ["open chrome", "Sally, copy", "hey sallyann", "she said hey sally paste"] {
            #expect(Commands.afterWake(speech) == nil)
        }
    }

    @Test func editing() {
        #expect(Commands.parse("highlight all the text and copy it") == [.shortcut("command a"), .shortcut("command c")])
        #expect(Commands.parse("highlight the last three words then cut that") == [.selectText("the last three words"), .shortcut("command x")])
        #expect(Commands.parse("select the second link") == [.webLink(2)])
        #expect(Commands.parse("paste here") == [.shortcut("command v")])
        #expect(Commands.parse("choose Export from the File menu") == [.menu("File", "Export")])
        #expect(Commands.parse("type select everything and copy it") == [.type("select everything and copy it")])
        #expect(!ActionPolicy.needsReview([.selectText("blue shoes"), .shortcut("command x")], planned: false))
        #expect(ActionPolicy.needsReview([.shortcut("command v")], planned: true))
    }
}

@Suite struct PageTextRequests {
    @Test func paragraphSelection() {
        for phrase in ["highlight the first paragraph", "Select the 1st paragraph.", "highlight the paragraph at the top"] {
            #expect(Commands.parseSpeech(phrase) == [.selectParagraph(1, page: false)])
        }
        #expect(Commands.parse("highlight the second paragraph on this page") == [.selectParagraph(2, page: true)])
        for phrase in ["highlight the opening paragraph of the story", "select the first paragraph of text in this news article"] {
            #expect(Commands.parseSpeech(phrase) == [.selectParagraph(1, page: true)])
        }
        #expect(Commands.parse("select the last visible paragraph") == [.selectParagraph(-1, page: true)])
        #expect(Commands.parse("highlight the first paragraph and copy it") == [.selectParagraph(1, page: false), .shortcut("command c")])
        #expect(!ActionPolicy.needsReview([.selectParagraph(1, page: false), .shortcut("command c")], planned: false))
        #expect(Commands.parse("type highlight the first paragraph") == [.type("highlight the first paragraph")])
        #expect(Commands.parse("highlight this paragraph") == [.selectText("this paragraph")])
    }

    @Test func paragraphs() {
        for phrase in ["copy the paragraph at the top", "copy the top paragraph", "copy the first paragraph on this page"] {
            #expect(Commands.parseSpeech(phrase) == [.copyParagraph(1)])
        }
        #expect(Commands.parse("copy the second paragraph") == [.copyParagraph(2)])
        #expect(Commands.parse("copy the paragraph at the bottom of the page") == [.copyParagraph(-1)])
        #expect(Commands.parse("copy the selected text") == [.shortcut("command c")])
        #expect(Commands.parse("type copy the paragraph at the top") == [.type("copy the paragraph at the top")])
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["copy the first paragraph"]}"#) }
    }
}

@Suite struct DirectClicks {
    @Test(arguments: ["Click where the mouse is", "click where my cursor is.", "click where the pointer is",
                      "click on where my mouse is right now", "click at the mouse pointer",
                      "click where I'm pointing", "left click here", "click here please"])
    func pointer(_ phrase: String) {
        #expect(Commands.parseSpeech(phrase) == [.pointer("click")])
    }

    @Test func destinations() {
        #expect(Commands.parse("double-click where the mouse is") == [.pointer("double click")])
        #expect(Commands.parse("right click where my mouse is") == [.pointer("right click")])
        #expect(Commands.parse("tap on the button that says Learn more") == [.click("Learn more")])
        #expect(Commands.parse("type click where the mouse is") == [.type("click where the mouse is")])
        #expect(Commands.parse("click on the link where the mouse is") == [.cursorLink])
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["click where the mouse is"]}"#) }
    }
}

@Suite struct WindowRequests {
    @Test func close() {
        #expect(Commands.parseSpeech("close this window") == [.closeWindow])
        #expect(ActionPolicy.needsReview([.closeWindow], planned: false))
        #expect(Commands.parseSpeech("close the current tab") == [.closeTab])
        #expect(Commands.parseSpeech("type close this window") == [.type("close this window")])
    }
}

extension ParserTests {
    @Test func speechBoundaries() {
        #expect(Commands.parseSpeech("Could you just click the first link, I mean the third one") == [.webLink(3)])
        #expect(Commands.parseSpeech("type the words click Send then click Preview") == [.type("click Send then click Preview")])
        #expect(Commands.parseSpeech("please type the first link, I mean the third one") == [.type("the first link, I mean the third one")])
        #expect(Commands.parseSpeech("click the second link in a new tab") == [.linkEffect(.newTab, 2, .main, nil)])
        #expect(Commands.parseSpeech("the one just below my mouse") == [.click("one just below my mouse")])
        #expect(Commands.parseSpeech("turn the volume up to forty-five percent") == [.volume(.level(45))])
        #expect(Commands.parseSpeech("turn the volume up by 5 percent") == [.volume(.adjust(5))])
    }
}
