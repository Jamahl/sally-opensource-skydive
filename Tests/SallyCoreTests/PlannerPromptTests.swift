import Foundation
import Testing
@testable import SallyCore

struct PlannerPromptTests {
    let request = GoalRequest(goal: "Bring up the place where my downloads land", screen: GoalScene(
        app: "Google Chrome", title: "Practice", controls: [.init(id: 1, role: "button", name: "Preview")]))

    /// Ollama generates fields in the order given, so the tool must be chosen before its arguments.
    @Test func replyFieldsKeepOneOrder() throws {
        let prompt = try PlannerPrompt(request, image: false)
        let places = try ["\"tool\":{", "\"id\":{", "\"value\":{"].map { try #require(prompt.format.range(of: $0)).lowerBound }
        #expect(places == places.sorted())
    }

    @Test func replyFormatOffersOnlyListedTools() throws {
        let prompt = try PlannerPrompt(request, image: false)
        let format = try #require(try JSONSerialization.jsonObject(with: Data(prompt.format.utf8)) as? [String: Any])
        #expect(format["required"] as? [String] == ["tool", "id", "value"])
        let fields = try #require(format["properties"] as? [String: [String: Any]])
        #expect(fields["tool"]?["enum"] as? [String] == request.suggestedTools(image: false).map(\.rawValue))
        #expect(fields["id"]?["type"] as? String == "integer")
        #expect(fields["value"]?["type"] as? String == "string")
    }

    @Test func requestBodyCarriesTheFormatInOrder() throws {
        let format = try PlannerPrompt(request, image: false).format
        let body = try Glimmer.body(["model": "m", "raw": true], format: format)
        #expect(String(decoding: body, as: UTF8.self).hasSuffix(",\"format\":\(format)}"))
        #expect((try JSONSerialization.jsonObject(with: body) as? [String: Any])?["format"] is [String: Any])
    }
}
