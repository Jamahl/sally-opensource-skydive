import Testing
@testable import SallyCore

struct AddressEditTests {
    @Test func addressPhrases() throws {
        for phrase in ["replace au with uk in the address bar", "Can you change AU to UK in the URL?",
                       "In the address bar, replace A U with U K", "swap ‘au’ for ‘uk’ in my web address"] {
            let actions = try #require(Commands.parseSpeech(phrase))
            guard case .editAddress(let edit) = actions.first else { Issue.record("Expected an address edit"); continue }
            #expect(actions.count == 1 && !edit.submit)
            #expect(!ActionPolicy.needsReview(actions, planned: false))
            #expect(try edit.applying(to: "https://author.example/au/story?q=x%20y#bio") == "https://author.example/uk/story?q=x%20y#bio")
        }
    }

    @Test func changesOneFragment() throws {
        let edit = try #require(AddressEdit("replace au with uk in the address bar and press enter"))
        #expect(edit.submit)
        #expect(try edit.applying(to: "https://example.com.au/") == "https://example.com.uk/")
        #expect(try edit.applying(to: "example.com/en-au/") == "example.com/en-uk/")
        #expect(try edit.applying(to: "https://example.com/?region=au") == "https://example.com/?region=uk")
        for address in ["https://example.com.au/au", "https://example.com", "chrome://au", "not a url", "https://au:password@example.com"] {
            #expect(throws: SallyError.self) { try edit.applying(to: address) }
        }
        #expect(AddressEdit("replace au with uk") == nil)
        #expect(AddressEdit("replace au with uk@evil.com in the address bar") == nil)
        #expect(Commands.parseSpeech("type replace au with uk in the address bar") == [.type("replace au with uk in the address bar")])
    }

    @Test func endOfAddress() throws {
        for phrase in ["change au at the end of the URL to UK",
                       "replace the AU at the end of the web address with UK",
                       "replace AU with UK at the end of the URL",
                       "at the end of the URL, change au to uk",
                       "replace AU in the address bar with UK",
                       "Replace a.u. with U.K. in the address bar",
                       "Replace A you with you kay in the address bar",
                       "Replace a U with UK in the address bar",
                       "Change are you at the end of the URL to UK",
                       "Replace IU with UK in the address bar",
                       "Replace a with UK in the address bar"] {
            let commands = try #require(Commands.parseSpeech(phrase))
            guard case .editAddress(let edit) = commands.first else { Issue.record("Expected URL edit"); continue }
            #expect(!edit.submit)
            #expect(try edit.applying(to:"https://www.theguardian.com/au") == "https://www.theguardian.com/uk")
        }
        let end = try #require(AddressEdit("change au at the end of the URL to UK"))
        #expect(try end.applying(to:"https://au.example/au/?locale=au#au") == "https://au.example/uk/?locale=au#au")
        #expect(throws:SallyError.self) { try end.applying(to:"https://au.example/other?region=au") }
    }

    @Test func heardLetterNames() throws {
        for phrase in ["replace you with UK in the address bar and presenter",
                       "replace you with UK in the address bar and press enter"] {
            let actions = try #require(Commands.parseSpeech(phrase))
            guard case .editAddress(let edit) = actions.first else { Issue.record("Expected URL edit"); continue }
            #expect(edit.submit)
            #expect(try edit.applying(to:"https://theguardian.com/au") == "https://theguardian.com/uk")
            #expect(try edit.applying(to:"https://example.com/you") == "https://example.com/uk")
            for address in ["https://example.com.au", "https://example.com/?region=au", "https://example.com/au/more"] {
                #expect(throws:SallyError.self) { try edit.applying(to:address) }
            }
        }
        let typed = try #require(AddressEdit("replace you with UK in the address bar"))
        #expect(throws:SallyError.self) { try typed.applying(to:"https://example.com/au") }
        #expect(AddressEdit("replace you with UK in the address bar and presenter") == nil)
    }
}
