import Foundation
import SallyCore
import Testing

@Suite struct ContextTests {
    @Test func profileIntent() {
        #expect(Commands.parseSpeech("Enter my name") == [.personal(.name, field: nil)])
        #expect(Commands.parseSpeech("Enter my email into the email field") == [.personal(.email, field: "email")])
        #expect(Commands.parseSpeech("Fill in my phone number") == [.personal(.phone, field: nil)])
        #expect(Commands.parseSpeech("Type my first name into this input box") == [.personal(.first, field: nil)])
        #expect(Commands.parseSpeech("enter my first name then next field then enter my last name") ==
                [.personal(.first, field: nil), .shortcut("tab"), .personal(.last, field: nil)])
        #expect(Commands.parseSpeech("dictate my name") == [.type("my name")])
        #expect(Commands.parseSpeech("type my name is Taylor") == [.type("my name is Taylor")])
        #expect(throws: SallyError.self) { try Plan(modelJSON: #"{"actions":["enter my name"]}"#) }
    }

    @Test func preferences() throws {
        let domain = "test.sally." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        #expect(throws: SallyError.self) { try ProfileKey.name.value(in: defaults) }
        defaults.set("  Taylor Doe ", forKey: ProfileKey.name.preference)
        #expect(try ProfileKey.name.value(in: defaults) == "Taylor Doe")
        #expect(!Commands.describe(.personal(.name, field: nil)).contains("Taylor"))
        defaults.set("A\nB", forKey: ProfileKey.name.preference)
        #expect(throws: SallyError.self) { try ProfileKey.name.value(in: defaults) }
    }

    @Test func player() {
        let play = Action.playback(playing: true)
        let pause = Action.playback(playing: false)
        #expect(Commands.parseSpeech("Play video") == [play])
        #expect(Commands.parseSpeech("pause the video") == [pause])
        #expect(Commands.parseSpeech("pause this show please") == [pause])
        #expect(Commands.parseSpeech("resume the episode") == [play])
        #expect(Commands.parseSpeech("Type pause the video") == [.type("pause the video")])
        #expect(!ActionPolicy.needsReview([pause], planned: false))
        #expect(!ActionPolicy.needsReview([play], planned: false))
        #expect(!ActionPolicy.needsReview([play, .volume(.level(20))], planned: false))
        #expect(ActionPolicy.needsReview([play], planned: true, request: "what is on the screen"))
        #expect(ActionPolicy.needsReview([play, .click("Send")], planned: false))
    }

    @Test func appNavigation() {
        let back = Action.history(forward: false)
        #expect(Commands.parseSpeech("go back") == [back])
        #expect(Commands.parseSpeech("can you take me back one screen please") == [back])
        #expect(Commands.parseSpeech("go back then pause this video") == [back, .playback(playing: false)])
        #expect(Commands.parseSpeech("press command left bracket") == [.shortcut("command [")])
        #expect(Commands.parseSpeech("go back ten seconds") != [back])
        #expect(Commands.parseSpeech("don't go back") == [.cancel])
        #expect(Commands.parseSpeech("type go back") == [.type("go back")])
        #expect(!ActionPolicy.needsReview([back, .playback(playing: true)], planned: false))
        #expect(ActionPolicy.needsReview([back], planned: true, request: "describe the window"))
    }
}
