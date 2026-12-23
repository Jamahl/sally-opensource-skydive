import Foundation
import Testing
import SallyCore

@Suite struct RecentCommandsTests {
    @Test func fiveTurnsWithoutLiterals() throws {
        var memory = RecentCommands()
        let start = ContinuousClock.now
        let compound = UUID()
        memory.record(.folder(.downloads), app: "Finder", pid: 1, now: start)
        memory.record(.launch("Notes"), app: "Notes", pid: 2, turn: compound, now: start)
        memory.record(.type("secret"), app: "Notes", pid: 2, turn: compound, now: start)
        memory.record(.click("secret"), app: "Notes", pid: 2, now: start)
        memory.record(.visit("https://secret.com"), app: "Safari", pid: 3, now: start)
        memory.record(.search("secret"), app: "Safari", pid: 3, now: start)
        memory.record(.fill("secret","secret"), app: "Safari", pid: 3, now: start)
        let lines = try #require(memory.summaries(now: start))
        #expect(lines.count == 5)
        #expect(lines.first == "Notes · Focused application → Notes · Entered text")
        #expect(!lines.joined().contains("secret"))
        #expect(memory.previous(pid: 2, now: start) == nil)
        #expect(memory.previous(pid: 3, now: start) == "Entered text")
        #expect(memory.previous(pid: 3, now: start + .seconds(46)) == nil)
        #expect(memory.summaries(now: start + .seconds(120)) == nil)
    }

    @Test func playerAcrossVolumeChanges() throws {
        var memory = RecentCommands()
        let start = ContinuousClock.now
        memory.record(.desktop(.player(.spotify, playing: true)), app: "Chrome", pid: 1, now: start)
        memory.record(.volume(.adjust(10)), app: "Chrome", pid: 1, now: start)
        #expect(try memory.followUp("Now pause it.", pid: 1, window: { nil }) == .desktop(.player(.spotify, playing: false)))
        for phrase in ["type pause it", "don't pause it", "pause video", "pause Apple Music", "play the first song"] {
            #expect(try memory.followUp(phrase, pid: 1, window: { nil }) == nil)
        }
        #expect(try memory.followUp("pause it", pid: 2, window: { nil }) == nil)
        #expect(try memory.followUp("pause it", pid: 1, now: start + .seconds(121), window: { nil }) == nil)
        memory.record(.playback(playing: true), app: "Chrome", pid: 1)
        #expect(try memory.followUp("pause it", pid: 1, window: { nil }) == nil)
    }

    @Test func paragraphScope() throws {
        var memory = RecentCommands()
        memory.record(.selectParagraph(2, page: true), app: "Chrome", pid: 1, window: 123)
        #expect(try memory.followUp("now the next one", pid: 1, window: { 123 }) == .selectParagraph(3, page: true))
        #expect(try memory.followUp("copy the previous paragraph", pid: 1, window: { 123 }) == .copyParagraph(1))
        #expect(throws: SallyError.self) { try memory.followUp("select the next one", pid: 1, window: { 456 }) }
        memory.record(.search("new topic"), app: "Chrome", pid: 1)
        #expect(try memory.followUp("now the next one", pid: 1, window: { 123 }) == nil)
    }

    @MainActor @Test func plannerSeparatesPriorCommandsFromCurrentSteps() async throws {
        let screen = GoalScene(app: "Chrome", title: "", controls: [])
        let prior = ["Spotify · Focused application", "Chrome · Searched"]
        var calls = 0
        _ = try await GoalLoop.run(goal: "Scroll down", initial: screen, recentCommands: prior, refresh: { screen },
            decide: { request, _ in
                #expect(request.recentCommands == prior)
                #expect(request.history.count == calls)
                #expect(request.previousAction == nil)
                calls += 1
                return calls == 1 ? GoalStep(.scroll, value: "down") : GoalStep(.done, value: "Scrolled")
            }, perform: { _, _ in .observed(screen, "Scrolled") })
        #expect(calls == 2)
    }
}
