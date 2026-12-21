import Foundation
import SallyCore
import Testing

@Suite struct WorkflowTests {
    @Test func phrases() throws {
        let id = UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: id))
        defer { prefs.removePersistentDomain(forName: id) }
        var flow = VoiceWorkflow(phrase: "Morning briefing", steps: "Open Chrome\nNew tab\nGo to Techmeme")
        try VoiceWorkflow.save([flow], to: prefs)
        let match = try #require(VoiceWorkflow.match("MORNING, briefing.", in: prefs))
        #expect(try match.actions() == [.launch("Chrome"), .shortcut("command t"), .visit("https://techmeme.com")])
        #expect(VoiceWorkflow.match("I said morning briefing", in: prefs) == nil)
        #expect(VoiceWorkflow.match("dictate morning briefing", in: prefs) == nil)
        #expect(throws: SallyError.self) { try VoiceWorkflow.save([flow, flow], to: prefs) }
        flow.steps = "enter my name\npress tab\nenter my email"
        try VoiceWorkflow.save([flow], to: prefs)
        #expect(try VoiceWorkflow.match("Morning briefing", in: prefs)?.actions() == [.personal(.name,field:nil),.shortcut("tab"),.personal(.email,field:nil)])
        try VoiceWorkflow.save([], to: prefs)
        #expect(VoiceWorkflow.match("Morning briefing", in: prefs) == nil)
    }

    @Test func invalid() throws {
        let id = UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: id))
        defer { prefs.removePersistentDomain(forName: id) }
        for phrase in ["stop", "cancel", "confirm", "please stop listening", "dictate my name", "hey sally"] {
            #expect(throws: SallyError.self) { try VoiceWorkflow.save([VoiceWorkflow(phrase: phrase, steps: "copy")], to: prefs) }
        }
        for steps in ["", "new tab\nconfirm", "start dictation", "do something magical", String(repeating: "copy\n", count: 13)] {
            #expect(throws: SallyError.self) { try VoiceWorkflow(phrase:"my routine",steps:steps).actions() }
        }
    }

    @Test func switches() throws {
        let id = UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: id))
        defer { prefs.removePersistentDomain(forName: id) }
        func review(_ action: Action, planned: Bool = false) -> Bool {
            ActionPolicy.needsReview([action], planned: planned, defaults: prefs)
        }
        #expect(review(.bluetooth(false)))
        #expect(review(.click("Send")))
        prefs.set(["Bluetooth", "send", "Command W"], forKey: ActionPolicy.preference)
        #expect(!review(.bluetooth(true)))
        #expect(!review(.click("Send")))
        #expect(review(.click("Send and publish")))
        #expect(review(.click("Send"), planned: true))
        #expect(!review(.shortcut("command w")))
        #expect(review(.shortcut("command q")))
        #expect(review(.closeWindow))
        prefs.set(["Model-generated actions"], forKey: ActionPolicy.preference)
        #expect(!review(.fill("city","Perth"), planned: true))
        #expect(review(.click("Send"), planned: true))
        prefs.removeObject(forKey: ActionPolicy.preference)
        #expect(review(.bluetooth(true)))
        #expect(review(.click("Send")))
    }
}
