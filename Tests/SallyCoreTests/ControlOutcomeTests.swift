import Testing
@testable import SallyCore

@Suite @MainActor struct ControlOutcomeTests {
    func scene(_ name: String, _ role: String, _ state: String, id: Int = 1) -> GoalScene {
        GoalScene(app: "Editor", title: "Document", controls: [.init(id: id, role: role, name: name, state: state)])
    }

    func run(_ goal: String, initial: GoalScene, refresh: () async throws -> GoalScene, decide: (Conversation) async throws -> GoalStep,
             perform: (GoalMove, Int) async throws -> GoalEffect) async throws -> GoalResult {
        var talk = Conversation(screen: initial)
        talk.ask(goal, screen: initial)
        return try await GoalLoop.run(GoalRequest(goal: goal, screen: initial), conversation: talk, refresh: refresh, decide: decide, perform: { move, step, _ in try await perform(move, step) })
    }

    @Test func outcomesAcrossControlTypes() async throws {
        for (goal, before, after) in [
            ("Make sure captions are on", scene("Captions","switch","off"), scene("Captions","switch","selected",id: 4)),
            ("I want autoplay disabled", scene("Autoplay","checkbox","selected"), scene("Autoplay","checkbox","off")),
            ("Hide the sidebar", scene("Hide sidebar","button","collapsed"), scene("Show sidebar","button","collapsed")),
            ("Expand the details", scene("Details","button","collapsed"), scene("Details","button","expanded")),
            ("Make sure weekly is selected", scene("Weekly","radio","off"), scene("Weekly","radio","selected")),
            ("I want changes selected", scene("Changes","tab","off"), scene("Changes","tab","selected"))
        ] {
            var calls = 0
            let result = try await run(goal, initial: before, refresh: { after },
                decide: { _ in Issue.record("Unnecessary inference for \(goal)"); return .init(.ask,value:"?") },
                perform: { move,_ in
                    calls += 1
                    #expect(move.requiresStateVerification)
                    return .observed(after, "changed")
                })
            #expect(result.actions == 1 && !result.needsInput && calls == 1)
            let again = try await run(goal, initial: after, refresh: { after },
                decide: { _ in Issue.record("No inference expected"); return .init(.ask,value:"?") },
                perform: { _,_ in Issue.record("Would undo a setting"); return .observed(before, "") })
            #expect(again.actions == 0 && !again.needsInput)
        }
    }

    @Test func unrelatedChangeDoesNotProveSuccess() async {
        let before = scene("Autoplay","switch","selected")
        var calls = 0
        await #expect(throws: SallyError.self) {
            _ = try await run("Turn off autoplay", initial: before, refresh: { before },
                decide: { _ in .init(.done,value:"Done") },
                perform: { _,_ in
                    calls += 1
                    return .observed(scene("Another","switch","off"), "visible content changed")
                })
        }
        #expect(calls == 1)
    }

    @Test func navigationRebindsAndSkipsExtraModelCalls() async throws {
        let start = scene("Settings","button","")
        let panel = scene("Subtitles","checkbox","off",id: 8)
        let end = scene("Subtitles","checkbox","selected",id: 7)
        var decisions = 0
        let result = try await run("Enable subtitles", initial: start, refresh: { end },
            decide: { _ in decisions += 1; return .init(.click,id:1) },
            perform: { move, step in
                #expect(move.control?.id == (step == 1 ? 1 : 8))
                return .observed(step == 1 ? panel : end, "changed")
            })
        #expect(decisions == 1 && result.actions == 2)
    }

    @Test func ambiguityAndContradictions() throws {
        let item = scene("Autoplay","switch","selected").controls[0]
        let duplicate = GoalScene(app:"Browser",title:"",controls:[item,item])
        #expect(throws: SallyError.self) { try ControlOutcome("disable autoplay")?.resolve(in: duplicate) }
        for phrase in ["type turn off autoplay","do not enable subtitles","enable subtitles and close this window","what is on?"] {
            #expect(ControlOutcome(phrase) == nil)
        }
    }
}
