import Foundation
import Testing
import SallyCore

@Suite struct LessonTests {
    @Test func pairDemonstrations() throws {
        let words = [Lesson(seconds: 1, app: "Browser", heard: "Move down"),
                     Lesson(seconds: 4, app: "Browser", heard: "Next thing")]
        let events = [Lesson.Step(seconds: 0.6, app: "Browser", kind: "Scroll", command: "Scroll down"),
                      Lesson.Step(seconds: 4.1, app: "Browser", kind: "Click", point: .init(x: 42, y: 55)),
                      Lesson.Step(seconds: 19, app: "Finder", kind: "Shortcut", command: "Copy")]
        let result = Lesson.assemble(words, events: events)
        #expect(result.count == 3)
        #expect(try result[0].workflow.actions() == [.scroll("down")])
        #expect(result[1].commands.isEmpty)
        #expect(result[1].steps.first?.point?.x == 42)
        #expect(result[2].heard.isEmpty)
        #expect(result[2].commands == "Copy")
        #expect(Lesson.assemble([], events: events).count == events.count)
    }

    @Test func reviewedOnly() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var item = Lesson(seconds: 2, app: "Finder", preview: "Open", heard: "Open alarm")
        item.intention = "Open Ollama"
        item.microphone = "ABCD.wav"
        let saved = try Lesson.save([item], assets: ["ABCD.wav": Data([1]), "BB.jpg": Data([2])], in: root)
        let files = try FileManager.default.contentsOfDirectory(atPath: saved.path)
        #expect(Set(files) == ["examples.json", "ABCD.wav"])
        let rows = try JSONDecoder().decode([Lesson].self, from: Data(contentsOf: saved.appendingPathComponent("examples.json")))
        #expect(rows.first?.intention == "Open Ollama")
        #expect(rows.first?.heard == "Open alarm")
        item.microphone = "../ABCD.wav"
        #expect(throws: SallyError.self) { try Lesson.save([item], assets: ["../ABCD.wav": Data()], in: root) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).count == 1)
    }
}
