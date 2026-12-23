import Foundation
import Testing
@testable import SallyCore

struct CommandLogTests {
    private let zero = ContinuousClock.now

    @Test func timesEachStageAndSkipsTheReview() {
        var timer = CommandTimer(heard: zero, start: zero + .milliseconds(350))
        timer.decide(.direct, [.click("Send to Sam")], at: zero + .milliseconds(360))
        timer.pause(at: zero + .milliseconds(400))
        timer.resume(at: zero + .milliseconds(5400))
        let record = timer.finish(.done, at: zero + .milliseconds(5500))
        #expect(record.listening == 350 && record.understanding == 10 && record.acting == 140 && record.total == 500)
        #expect(record.stage == .acting && record.route == .direct && record.spoken)
    }

    @Test func namesTheStageThatFailed() {
        var timer = CommandTimer(start: zero)
        #expect(timer.finish(.failed, at: zero + .seconds(1)).stage == .understanding)
        timer.decide(.planner, [.scroll("down")], at: zero)
        #expect(timer.finish(.failed, at: zero + .seconds(1)).stage == .acting)
        timer.pause(at: zero + .milliseconds(100))
        let expired = timer.finish(.cancelled, at: zero + .seconds(25))
        #expect(expired.stage == .review && expired.total == 100 && !expired.spoken && expired.listening == nil)
        // A stale or impossible microphone time is not a measurement.
        #expect(CommandTimer(heard: zero, start: zero + .seconds(60)).finish(.done, at: zero + .seconds(60)).listening == nil)
        #expect(CommandTimer(heard: zero + .seconds(1), start: zero).finish(.done, at: zero).listening == nil)
    }

    @Test func onlyTheFirstDecisionCounts() {
        var timer = CommandTimer(start: zero)
        timer.pause(at: zero + .milliseconds(100))
        timer.resume(at: zero + .milliseconds(5100))
        timer.decide(.router, [.scroll("down")], at: zero + .milliseconds(5200))
        timer.decide(.planner, [.closeTab], at: zero + .milliseconds(5250))
        let record = timer.finish(.done, at: zero + .milliseconds(5300))
        #expect(record.understanding == 200 && record.acting == 100 && record.total == 300)
        #expect(record.action == "scroll" && record.route == .router)
        // A missing app hands the command to the planner, which decides again.
        timer.choose(.planner)
        #expect(timer.undecided && timer.finish(.failed, at: zero + .seconds(6)).stage == .understanding)
        timer.decide(.planner, [.click("Preview")], at: zero + .seconds(6))
        #expect(timer.finish(.failed, at: zero + .seconds(7)).stage == .acting)
    }

    @Test func keepsRecordsAfterAnInterruptedWrite() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("{\"date\":\"20".utf8).write(to: url)
        try await CommandLog(url: url).append(CommandTimer().finish(.done))
        #expect(CommandLog.load(from: url).count == 1)
    }

    @Test func medianUsesTheMiddleOfAnEvenCount() {
        let records = [100, 900].map { CommandTimer(start: zero).finish(.done, at: zero + .milliseconds($0)) }
        #expect(CommandLog.summary(records).split(separator: "\n").last?.contains(" 500 ") == true)
    }

    @Test func neverStoresContent() throws {
        let secret = "zebra"
        let actions: [Action] = [.type(secret), .click(secret), .fill(secret, secret), .search(secret), .visit(secret), .launch(secret),
                                 .menu(secret, secret), .input(field: secret, value: secret), .focusWindow(secret), .shortcut(secret),
                                 .chromeTab(secret, 2), .sectionLink(2, secret), .selectText(secret), .describeDisplay(secret), .closeTab]
        for action in actions {
            var timer = CommandTimer()
            timer.decide(.direct, [action])
            let text = String(decoding: try JSONEncoder().encode(timer.finish(.done)), as: UTF8.self)
            #expect(!text.contains(secret))
        }
        #expect(CommandTimer.kind(.click(secret)) == "click")
        #expect(CommandTimer.kind(.closeTab) == "closeTab")
        #expect(CommandTimer.kind(.webLink(2)) == "webLink")
    }

    @Test func fileStaysSmallPrivateAndReadable() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("commands.jsonl")
        let log = CommandLog(url: url, limit: 4000)
        var timer = CommandTimer(heard: .now)
        timer.decide(.direct, [.click("Preview")])
        timer.prepared = true
        for _ in 0..<100 { try await log.append(timer.finish(.done)) }
        try await log.append(CommandTimer().finish(.failed))
        let records = CommandLog.load(from: url)
        #expect(records.count > 5 && records.count < 40)
        #expect(records.last?.outcome == .failed)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attributes[.size] as? Int ?? .max) < 5000)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
        let summary = CommandLog.summary(records)
        #expect(summary.contains("direct") && summary.contains("not understood") && summary.contains("understanding · no action"))
        #expect(CommandLog.summary([]) == "No commands recorded yet.")
    }
}
