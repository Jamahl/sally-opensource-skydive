import SallyCore
import Testing

@Suite struct AdaptiveTests {
    @Test func tasks() {
        #expect(Commands.parseSpeech("Fill my name and email without submitting") == [.form([.name,.email])])
        #expect(Commands.parseSpeech("Fill in this form with my details and stop before submitting.") == [.form([])])
        #expect(Commands.parseSpeech("Enter my first name, last name and email") == [.form([.first,.last,.email])])
        #expect(Commands.parseSpeech("Visit example.com then fill my name and email")?.last == .form([.name,.email]))
        #expect(Commands.parseSpeech("Find and click Leaderboards") == [.findClick("leaderboards")])
        #expect(Commands.parseSpeech("Check the Notifications checkbox") == [.setControl("notifications",true)])
        #expect(Commands.parseSpeech("Uncheck the Notifications checkbox") == [.setControl("notifications",false)])
        #expect(ActionPolicy.rules([.findClick("Submit")], planned: false).contains("submit"))
        #expect(ActionPolicy.rules([.setControl("agree",true)], planned: false).contains("agree"))
        #expect(Commands.requiresFillOnly("fill my details but don't submit"))
        #expect(!Commands.isFillOnly([.form([]), .shortcut("return")]))
        #expect(!Commands.isFillOnly([.click("Submit"),.form([])]))
        #expect(Commands.parse("type fill my name and email") == [.type("fill my name and email")])
    }

    @Test(arguments: ["Press enter on the input box", "Hit return in this text field.", "press enter in the field"])
    func fieldReturn(_ phrase: String) {
        #expect(Commands.parseSpeech(phrase) == [.fieldReturn])
        #expect(ActionPolicy.rules([.fieldReturn], planned: false).isEmpty)
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["\#(phrase)"]}"#) }
    }
}
