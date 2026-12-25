import SallyCore

// Runs only in the isolated, offline Chrome process started by search.sh.
@main struct SearchCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do { try await run() }
        catch { print("Search check stopped", error.localizedDescription); exit(1) }
    }

    @MainActor static func run() async throws {
        guard let pid = Int32(CommandLine.arguments[1]),
              let chrome = NSRunningApplication(processIdentifier: pid),
              chrome.bundleIdentifier == "com.google.Chrome", AXIsProcessTrusted() else { exit(2) }
        let controls = MacControls(pid: pid)
        let session = Session()
        if !chrome.isActive { _ = chrome.activate() }
        for _ in 0..<60 {
            if chrome.isActive, (try? controls.windowIdentity().document) == CommandLine.arguments[2] { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        func submit(_ phrase: String, from document: String) async throws {
            guard VoiceWorkflow.match(phrase) == nil, try controls.windowIdentity().document == document,
                  NSWorkspace.shared.frontmostApplication == chrome else { throw SallyError("Fixture lost focus.") }
            session.beginTyping()
            session.handleTyped(phrase)
            for _ in 0..<200 {
                if case .message(let title, let detail, let error) = session.phase {
                    guard !error else { throw SallyError(detail) }
                    print(phrase, title)
                    return
                }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw SallyError("Command did not finish automatically.")
        }
        func verify(_ terms: String) async throws -> String {
            for _ in 0..<100 {
                if let doc = try controls.windowIdentity().document,
                   let url = URLComponents(string: doc.replacingOccurrences(of: "+", with: "%20")),
                   url.host == "www.google.com", url.path == "/search",
                   url.queryItems?.filter({ $0.name == "q" }).map(\.value) == [terms] {
                    print("Verified Google query", terms)
                    return doc
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw SallyError("No matching Google query in the active tab.")
        }
        let fixture = CommandLine.arguments[2]
        if ProcessInfo.processInfo.environment["SALLY_SITE_CHECK"] == "1" {
            try await session.checkSites(controls, fixture: fixture)
            return
        }
        guard let focused = asElement(controls.app.read("AXFocusedUIElement")),
              Node(focused)?.label?.isAddressBar == true,
              focused.read("AXValue") as? String == "untouched" else { throw SallyError("Page field missing.") }
        try await submit("search for cafés and tea", from: fixture)
        let first = try await verify("cafés and tea")
        try await submit("open a new tab", from: first)
        for _ in 0..<50 {
            if try controls.windowIdentity().document == "chrome://newtab/" { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await submit("search for the best decision models", from: "chrome://newtab/")
        let second = try await verify("the best decision models")
        try await submit("open a new tab and search for example.com", from: second)
        let search = try await verify("example.com")
        try Keyboard.shortcut("command l", pid: pid)
        try await Task.sleep(for: .milliseconds(120))
        let original = "https://example.com/au/story?q=x%20y#section"
        guard let bar = asElement(controls.app.read("AXFocusedUIElement")),
              Node(bar)?.label?.isAddressBar == true,
              AXUIElementSetAttributeValue(bar, "AXValue" as CFString, original as CFString) == .success else {
            throw SallyError("Could not prepare test address.")
        }
        try await submit("replace au with uk in the address bar", from: search)
        guard bar.read("AXValue") as? String == "https://example.com/uk/story?q=x%20y#section",
              try controls.windowIdentity().document == search else { throw SallyError("Wrong edit or navigated early.") }
        try await submit("replace uk with fr in the address bar and press enter", from: search)
        for _ in 0..<100 {
            if try controls.windowIdentity().document == "https://example.com/fr/story?q=x%20y#section" {
                let loaded = "https://example.com/fr/story?q=x%20y#section"
                try await Task.sleep(for: .milliseconds(150))
                try await submit("change fr to au in the URL", from: loaded)
                guard let current = asElement(controls.app.read("AXFocusedUIElement")),
                      current.read("AXValue") as? String == original,
                      try controls.windowIdentity().document == loaded else {
                    throw SallyError("Edit from a loaded page did not preserve the URL.")
                }
                print("Verified address edit from page, edit in progress and explicit navigation")
                try await session.checkSpokenAddress(controls, pid: pid)
                return
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        throw SallyError("Edited address did not load.")
    }
}

// Feed final transcripts through the production speech path without opening a microphone.
extension Session {
    func checkSites(_ controls: MacControls, fixture: String) async throws {
        listening = true
        defer { stop() }
        func speak(_ phrase: String, from address: String) async throws {
            guard VoiceWorkflow.match(phrase) == nil, try controls.windowIdentity().document == address else { exit(2) }
            phase = .listening
            handlePartial(phrase)
            handleSpeech(Heard(text: phrase, pointed: []), lastVoice: nil)
            for _ in 0..<240 {
                if case .message(let title, let detail, let failed) = phase {
                    guard !failed else { throw SallyError(detail) }
                    print(phrase, title)
                    return
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw SallyError("No website result.")
        }
        let tech = "https://techmeme.com/"
        UserDefaults.standard.register(defaults: [GuardianEdition.preference: GuardianEdition.uk.rawValue])
        let ukEdition = "https://theguardian.com/uk"
        let originalWindow = try controls.windowIdentity().element
        func expectTab(_ address: String) async throws {
            for _ in 0..<75 {
                let window = try controls.windowIdentity()
                guard window.element == originalWindow else { throw SallyError("Wrong browser window.") }
                if window.document == address { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw SallyError("Wrong tab. Expected " + address)
        }
        guard Commands.parse("open techmeme.com") == [.visit("https://techmeme.com")],
              Commands.parse("open up the Guardian as well") == [.newTabVisit(ukEdition)] else { exit(2) }
        try await speak("open techmeme.com", from: fixture)
        try await expectTab(tech)
        try await speak("open up the Guardian as well", from: tech)
        try await expectTab(ukEdition)
        try await speak("Reddit too", from: ukEdition)
        try await expectTab("https://reddit.com/")
        try await speak("previous tab", from: "https://reddit.com/")
        try await expectTab(ukEdition)
        try await speak("previous tab", from: ukEdition)
        try await expectTab(tech)
        try await speak("previous tab", from: tech)
        try await expectTab(fixture)
        print("Verified separate Guardian UK and Techmeme tabs in the original window.")
    }

    func checkSpokenAddress(_ controls: MacControls, pid: pid_t) async throws {
        let au = "https://www.theguardian.com/au"
        let uk = "https://www.theguardian.com/uk"
        try controls.updateAddress(submit: true, sendKey: { try Keyboard.shortcut($0, pid: pid) }) { _ in au }
        for _ in 0..<100 {
            if try controls.windowIdentity().document == au { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(250))
        listening = true
        defer { stop() }
        let phrases = ["change au at the end of the URL to UK",
                       "Change are you at the end of the URL to UK",
                       "Replace IU with UK in the address bar",
                       "Replace a with UK in the address bar",
                       "Replace a.u. with UK in the address bar",
                       "replace you with UK in the address bar and presenter"]
        for (index, phrase) in phrases.enumerated() {
            let submit = index == phrases.count - 1
            guard try controls.windowIdentity().document == au, VoiceWorkflow.match(phrase) == nil,
                  case .editAddress = Commands.parseSpeech(phrase)?.first else { throw SallyError("Wrong test state") }
            reset()
            phase = .listening
            handlePartial(phrase)
            handleSpeech(Heard(text: phrase, pointed: []), lastVoice: nil)
            for _ in 0..<150 {
                if case .message(_, let detail, let error) = phase {
                    if error { throw SallyError(detail) }
                    break
                }
                try await Task.sleep(for: .milliseconds(10))
            }
            guard case .message(_, _, false) = phase else { throw SallyError("No address edit result") }
            if submit {
                for _ in 0..<100 {
                    if try controls.windowIdentity().document == uk { break }
                    try await Task.sleep(for: .milliseconds(20))
                }
                guard try controls.windowIdentity().document == uk else { throw SallyError("Navigation failed") }
            } else {
                guard try controls.windowIdentity().document == au,
                      let bar = asElement(controls.app.read("AXFocusedUIElement")),
                      bar.read("AXValue") as? String == uk else { throw SallyError("Wrong unsubmitted URL") }
                // Leave the last edit in place to test a repeated command adding Enter.
                if index < phrases.count - 2 {
                    try controls.updateAddress(submit: false, sendKey: { try Keyboard.shortcut($0, pid: pid) }) { _ in au }
                }
            }
            print("Verified", phrase)
        }
    }
}
