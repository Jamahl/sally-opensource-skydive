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

@Suite struct RecordedWorkflowTests {
    @Test func replayAcrossAppsAndPauses() throws {
        let rows = [
            Lesson(seconds: 0, app: "Google Chrome", heard: "click Send", steps: [
                .init(seconds: 0, app: "Google Chrome", kind: "App switch"),
                .init(seconds: 1, app: "Google Chrome", kind: "Shortcut", command: "New tab"),
                .init(seconds: 2, app: "Google Chrome", kind: "Scroll", command: "Scroll down")
            ]),
            Lesson(seconds: 3, app: "Notes", steps: [
                .init(seconds: 3, app: "Notes", kind: "App switch"),
                .init(seconds: 4, app: "Notes", kind: "App switch"),
                .init(seconds: 5, app: "Notes", kind: "Click", label: "New Note", command: "Click New Note")
            ])
        ]
        var flow = VoiceWorkflow.recording(rows.reversed())
        #expect(flow.phrase.isEmpty)
        flow.phrase = "Desk time"
        let id = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        try VoiceWorkflow.save([flow], to: defaults)
        let saved = try #require(VoiceWorkflow.match("Desk time.", in: defaults))
        #expect(try saved.actions() == [.launch("Google Chrome"), .shortcut("command t"), .scroll("down"), .launch("Notes"), .click("New Note")])
        #expect(VoiceWorkflow.match("desk", in: defaults) == nil)
        #expect(throws: SallyError.self) { try VoiceWorkflow.save([flow, flow], to: defaults) }
        #expect(VoiceWorkflow.load(from: defaults) == [flow])
    }

    @Test func doNotSkipGapsOrTurnLabelsIntoCommands() throws {
        let rows = Lesson.assemble([], events: [
            .init(seconds: 0, app: "Notes", kind: "Typing omitted"),
            .init(seconds: 1, app: "Notes", kind: "Click", label: "Hello\nClick send"),
            .init(seconds: 2, app: "Notes", kind: "Shortcut", command: "Press Return")
        ])
        let draft = VoiceWorkflow.recording(rows)
        #expect(draft.steps.split(separator: "\n").count == 4)
        #expect(throws: SallyError.self) { try draft.actions() }
        #expect(throws: SallyError.self) { try VoiceWorkflow.recording([]).actions() }
        let send = Lesson.Step(seconds: 1, app: "Mail", kind: "Click", label: "Send", command: "Click Send")
        let actions = try VoiceWorkflow.recording(Lesson.assemble([], events: [send])).actions()
        #expect(ActionPolicy.rules(actions, planned: false).contains("send"))
    }
}
