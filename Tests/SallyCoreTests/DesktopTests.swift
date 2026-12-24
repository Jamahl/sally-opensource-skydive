import Foundation
import Testing
import SallyCore

@Suite struct DesktopTests {
    @Test func cancelButtonIsSeparateFromSessionAndBannerDismissal() {
        for phrase in ["Press Cancel on that notification", "Click Cancel on this prompt", "Hit the Cancel button",
                       "Can you press cancel on the Touch ID prompt?", "Click on cancel in this dialog",
                       "Press cancel on the screen", "press cancel on that notifcation", "Cancel that notification", "Press cancel on the popup."] {
            #expect(Commands.parseSpeech(phrase) == [.pressPrompt("cancel", in: "")])
        }
        #expect(Commands.parseSpeech("clear that notification") == [.dismissNotification("")])
        #expect(Commands.parseSpeech("clear the Devin notification") == [.dismissNotification("devin")])
        #expect(Commands.parseSpeech("press Cancel on the Devin notification") == [.pressPrompt("cancel", in: "devin")])
        #expect(Commands.parseSpeech("click Cancel") == [.click("Cancel")])
        #expect(Commands.parseSpeech("cancel") == [.cancel])
        #expect(Commands.parseSpeech("dismiss that notification") == [.dismissNotification("")])
        #expect(Commands.parseSpeech("type press cancel on that notification") == [.type("press cancel on that notification")])
        #expect(Commands.parseSpeech("don't press cancel on that notification") != [.pressPrompt("cancel", in: "")])
        #expect(Commands.parseSpeech("click cancel subscription") != [.pressPrompt("cancel", in: "")])
        #expect(Commands.parseSpeech("press cancel on that notification then open Chrome") == nil)
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["press cancel on that notification"]}"#) }
    }

    @Test(arguments: [
        ("press cancel on the notification for the app update", "cancel", "app update"),
        ("press cancel on the app update notification", "cancel", "app update"),
        ("click later on the update popup", "later", "update"),
        ("press not now on that notification", "not now", ""),
        ("press install on the notification about Docker", "install", "docker")
    ])
    func promptButtons(_ phrase: String, _ button: String, _ description: String) {
        #expect(Commands.parseSpeech(phrase) == [.pressPrompt(button, in: description)])
    }

    @Test func promptButtonSafety() {
        #expect(ActionPolicy.needsReview([.pressPrompt("install", in: "docker")], planned: false))
        #expect(!ActionPolicy.needsReview([.pressPrompt("later", in: "")], planned: false))
        // Controls inside a page's own dialog stay ordinary clicks.
        #expect(Commands.parseSpeech("click save in the dialog") == [.click("save in the dialog")])
        #expect(Commands.parseSpeech("don't press later on the notification") != [.pressPrompt("later", in: "")])
    }

    @Test func promptDescriptions() throws {
        let docker = "Docker Desktop A new version is available. Install Later", mail = "Mail Couldn't connect to the server"
        #expect(try #require(VisibleBanner.fit("app update", docker)) >= #require(VisibleBanner.fit("app update", mail)))
        #expect(VisibleBanner.fit("docker update", mail) == nil)
        #expect(VisibleBanner.isButton("Name:Remind Me Later\nTarget:0x0", named: "remind me later"))
        #expect(!VisibleBanner.isButton("Name:Install\nTarget:0x0", named: "later"))
    }

    @Test func windowsAndRelativeClicks() {
        #expect(Commands.parseSpeech("switch to the Downloads window") == [.focusWindow("Downloads")])
        #expect(Commands.parseSpeech("focus the window on the right") == [.focusWindow("right")])
        #expect(Commands.parseSpeech("switch to the window under my mouse") == [.focusWindow("under the cursor")])
        #expect(Commands.parseSpeech("switch to the Cursor window") == [.focusWindow("Cursor")])
        #expect(Commands.parseSpeech("click Preview in the Notes window") == [.focusWindow("Notes"), .click("Preview")])
        #expect(Commands.parseSpeech("click Preview in the window on the left") == [.focusWindow("left"), .click("Preview")])
        #expect(Commands.parseSpeech("click Preview in this window") == [.click("Preview")])
        #expect(Commands.parseSpeech("the one underneath that") == [.click("one underneath that")])
        #expect(Commands.parseSpeech("click Alpha then click the button above Delta") == [.click("Alpha"), .click("button above Delta")])
        #expect(Commands.parseSpeech("click the gear icon") == [.click("gear")])
        #expect(Commands.parseSpeech("type the one underneath that") == [.type("the one underneath that")])
        #expect(Commands.parseSpeech("dictate click Preview in the Notes window") == [.type("click Preview in the Notes window")])
        #expect(ActionPolicy.rules([.focusWindow("Notes"), .click("Delete")], planned: false).contains("delete"))
        #expect(ActionPolicy.rules([.focusWindow("Notes"), .click("Preview")], planned: false).isEmpty)
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["focus the Finder window"]}"#) }
    }

    let update = VisibleBanner(id: "one", description: "Software Update, Close Apps Before Scheduled Update, Some apps may prevent your Mac from installing the software update later.", title: "Close Apps Before Scheduled Update")
    let message = VisibleBanner(id: "two", description: "Messages, Ben, Open System Settings and close the update notification.", title: "Ben")

    @Test func resolvesUpdateAcrossForegroundApps() throws {
        let command = "Close the Settings notification"
        #expect(Commands.parseSpeech(command) == [.dismissNotification("settings")])
        #expect(Commands.parse(command) == [.dismissNotification("settings")])
        #expect(BrowserRequest(command) == nil)
        for query in ["settings", "system settings", "update", "macOS update", "scheduled update", "software update"] {
            #expect(try VisibleBanner.select(query, from: [message, update]) == update)
        }
        let plain = VisibleBanner(id: "plain", description: "Close Apps Before Scheduled Update, Some apps may prevent installation.", title: update.title)
        #expect(try VisibleBanner.select("settings", from: [plain]) == plain)
        #expect(try VisibleBanner.select("messages", from: [update, message]) == message)
        #expect(try VisibleBanner.select("", from: [message]) == message)
    }

    @Test func rejectsMissingAmbiguousAndMisleadingBanners() {
        let other = VisibleBanner(id: "three", description: "System Settings, New sign-in", title: "New sign-in")
        let decoy = VisibleBanner(id: "four", description: "Slack, Close Apps Before Scheduled Update, System Settings", title: update.title)
        #expect(throws: SallyError.self) { try VisibleBanner.select("settings", from: [message, decoy]) }
        #expect(throws: SallyError.self) { try VisibleBanner.select("settings", from: [update, other]) }
        #expect(throws: SallyError.self) { try VisibleBanner.select("", from: [message, update]) }
        #expect(throws: SallyError.self) { try VisibleBanner.select("", from: []) }
        #expect(throws: SallyError.self) { try VisibleBanner.select("mail", from: [message]) }
        #expect(throws: SallyError.self) { try VisibleBanner.select("...", from: [other]) }
    }

    @Test func onlySingleDismissalActions() {
        #expect(VisibleBanner.isDismissal("Name:Close\nTarget:0x1234", stacked: false))
        #expect(VisibleBanner.isDismissal("AXDismiss", stacked: false))
        #expect(VisibleBanner.isDismissal("Name:Clear All\nTarget:0x0", stacked: true))
        for name in ["AXPress", "AXShowMenu", "Name:Clear All", "Name:Close All", "Name:Close Apps Before Scheduled Update", "Name:Install", "Name:Reply", "AXCancel"] {
            #expect(!VisibleBanner.isDismissal(name, stacked: false))
        }
        #expect(!ActionPolicy.needsReview([.dismissNotification("settings")], planned: false))
        #expect(ActionPolicy.needsReview([.dismissNotification("")], planned: true))
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["close the Settings notification"]}"#) }
    }

    @Test func keepsSystemAndWindowRequestsSeparate() {
        #expect(Commands.parse("describe my whole screen") == [.describeDisplay("describe my whole screen")])
        #expect(Commands.parse("What can you see on this screen?") == [.describeDisplay("what can you see on this screen")])
        #expect(Commands.parse("describe this window") == nil)
        #expect(Commands.parse("click Notifications") == [.click("Notifications")])
        #expect(Commands.parse("close the window") == [.closeWindow])
        #expect(Commands.parse("close this tab too") == [.closeTab])
        #expect(Commands.parse("read the Settings notification") == [.readNotification("settings")])
        #expect(Commands.parse("close the notification from Mail") == [.dismissNotification("mail")])
        #expect(Commands.parse("close all notifications") == nil)
        #expect(Commands.parse("dismiss the cookie banner") == [.dismissOverlay("cookie banner")])
        #expect(!Commands.unresolvedNotification("dismiss the cookie banner"))
        #expect(Commands.parse("dismiss the notification on this page") == nil)
        #expect(Commands.unresolvedNotification("please close all notifications"))
        #expect(!Commands.unresolvedNotification("type close all notifications"))
        #expect(Commands.parseSpeech("don't close that notification") != [.dismissNotification("")])
        #expect(Commands.parseSpeech("close the notification, no wait") != [.dismissNotification("")])
        #expect(Commands.parse("type into the input box close that notification") == [.input(field: nil, value: "close that notification")])
    }

    @Test func namedAlertScope() {
        #expect(Commands.parseSpeech("close that Antigravity notification") == [.dismissNotification("antigravity")])
        #expect(Commands.parseSpeech("close that anti gravity notification") == [.dismissNotification("anti gravity")])
        #expect(Commands.parseSpeech("close that Antigravity notification in the top right corner") ==
                [.dismissNotification("antigravity", bannerOnly: true)])
        #expect(VisibleBanner.sameName("anti gravity", "Antigravity"))
        #expect(!VisibleBanner.sameName("anti gravity", "Antigravity is installing an update"))
        #expect(!VisibleBanner.sameName("gravity", "Antigravity"))
    }

    @Test func namedSiteOverlays() throws {
        let phrase = "close that banner on the Guardian"
        #expect(Commands.parseSpeech(phrase) == [.dismissOverlay("banner on the guardian")])
        #expect(!Commands.unresolvedNotification(phrase))
        #expect(Commands.parseSpeech("collapse the appeal banner") == [.dismissOverlay("appeal banner")])
        #expect(Commands.parseSpeech("dismiss that cookie banner on example.com") == [.dismissOverlay("cookie banner on example.com")])
        #expect(try Commands.pageOverlay("banner on the guardian", at: URL(string: "https://www.theguardian.com/uk")) == "banner")
        #expect(try Commands.pageOverlay("cookie banner on example.com", at: URL(string: "https://www.example.com/")) == "cookie banner")
        #expect(throws: SallyError.self) { try Commands.pageOverlay("banner on the guardian", at: URL(string: "https://theguardian.com.example.org/")) }
        #expect(Commands.parseSpeech("close the settings banner") == [.dismissNotification("settings", bannerOnly: true)])
        #expect(Commands.parseSpeech("type close that banner on the Guardian") == [.type(phrase)])
    }

    @Test func cookieBannerChoices() throws {
        #expect(Commands.parseSpeech("close that cookie banner") == [.dismissOverlay("cookie banner")])
        #expect(try CookiePolicy.ask.select([.accept]) == nil)
        #expect(try CookiePolicy.accept.select([.necessary, .accept]) == 1)
        #expect(try CookiePolicy.preferNecessary.select([.accept, .necessary]) == 1)
        #expect(try CookiePolicy.preferNecessary.select([.accept]) == 0)
        #expect(throws: SallyError.self) { try CookiePolicy.accept.select([.accept, .accept]) }
        #expect(CookiePolicy.Choice("ACCEPT ALL COOKIES") == .accept)
        #expect(CookiePolicy.Choice("Accept necessary cookies only") == .necessary)
        for label in ["Manage cookies", "Accept terms", "Accept invitation", "Accept & pay", "Agree"] {
            #expect(CookiePolicy.Choice(label) == nil)
        }
    }

    @Test func pageOverlays() {
        #expect(Commands.parseSpeech("Can you get rid of that banner?") == [.dismissOverlay("banner")])
        #expect(Commands.parseSpeech("dismiss the donation pop up") == [.dismissOverlay("donation popup")])
        #expect(Commands.parseSpeech("close that cookie consent banner") == [.dismissOverlay("cookie consent banner")])
        #expect(Commands.parseSpeech("hide the banner at the bottom of the page") == [.dismissOverlay("banner at the bottom of the page")])
        #expect(Commands.parseSpeech("close the Settings banner") == [.dismissNotification("settings", bannerOnly: true)])
        #expect(Commands.parse("type get rid of that banner") == [.type("get rid of that banner")])
        #expect(Commands.parse("get rid of that banner then scroll down") == [.dismissOverlay("banner"), .scroll("down")])
        #expect(!ActionPolicy.needsReview([.dismissOverlay("banner")], planned: false))
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["dismiss the banner"]}"#) }
    }
}
