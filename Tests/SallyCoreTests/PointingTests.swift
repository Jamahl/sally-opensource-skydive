import Foundation
import Testing
@testable import SallyCore

struct PointingTests {
    private let a = CGPoint(x: 10, y: 20), b = CGPoint(x: 300, y: 400)

    @Test func trailRemembersWhereThePointerWas() {
        var trail = PointerTrail()
        for tick in 0..<100 { trail.add(tick < 50 ? a : b, at: 1000 + Double(tick) * PointerTrail.interval) }
        #expect(trail.point(at: 1001) == a)
        #expect(trail.point(at: 1004) == b)
        #expect(trail.point(at: 990) == nil)
        trail.add(b, at: 1100)
        #expect(trail.point(at: 1001) == nil)
    }

    @Test(arguments: [("click this", Pointing.click), ("click hear", .click), ("right click that", .rightClick), ("open this", .link),
                      ("open that folder", .doubleClick), ("drag this to here", .drag), ("move that file over to hear", .drag),
                      ("focus on this window", .window)])
    func phrases(_ phrase: String, _ gesture: Pointing) {
        #expect(Commands.parseSpeech(phrase) == [.point(gesture)])
    }

    @Test func otherMeaningsOfThisAndThat() {
        for phrase in ["copy that", "undo that", "select this", "close this tab", "close this window", "type click this",
                       "move this window to the left", "dismiss this notification"] {
            let actions = Commands.parseSpeech(phrase) ?? []
            #expect(!actions.contains { if case .point = $0 { true } else { false } })
        }
    }

    @Test func eachWordKeepsItsOwnPosition() {
        #expect(Pointing.aim([.point(.drag)], at: [a, b]) == [.point(.drag, at: [a, b])])
        #expect(Pointing.aim([.point(.click), .point(.rightClick)], at: [a, b]) == [.point(.click, at: [a]), .point(.rightClick, at: [b])])
        #expect(Pointing.aim([.point(.link)], at: [a, b]) == [.point(.link, at: [b])])
        // One word was missed. Dragging from a guess could move the wrong thing.
        #expect(Pointing.aim([.point(.drag)], at: [a]) == [.point(.drag)])
        #expect(Pointing.aim([.scroll("down"), .point(.click)], at: [a, b]) == [.scroll("down"), .point(.click)])
    }

    @Test func modelsCannotPoint() {
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["click this"]}"#) }
        #expect(ActionPolicy.rules([.point(.drag, at: [a, b])], planned: false) == ["Grid drag"])
    }
}
