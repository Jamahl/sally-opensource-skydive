import Testing
@testable import SallyCore

struct SpokenAppTests {
    private let inventory = ["Devin", "WhatsApp", "Antigravity", "Antigravity IDE", "Spotify", "Stremio", "Google Chrome",
                             "Ollama", "The Unarchiver", "ChatGPT", "Terminal", "Notes", "Figma", "Figma 2"]

    private func route(_ input: String, spoken: Bool = true) throws -> [Action]? {
        try SpokenApp.bind(Commands.parseSpeech(input), input: input, spoken: spoken, names: { inventory })
    }

    @Test func commonPhrases() throws {
        for (phrase, expected) in [
            ("open the Spotify app", "Spotify"), ("could you pull up Chat GPT for me", "ChatGPT"),
            ("start Figma", "Figma"), ("bring up anti gravity", "Antigravity"),
            ("launch the Chrome app please", "Google Chrome"), ("open Figma, please", "Figma"),
            ("switch to Streamio", "Stremio"), ("open Devon", "Devin"), ("open a llama", "Ollama"),
            ("open Olama", "Ollama"), ("open spot if I", "Spotify"), ("open Stremeo", "Stremio"),
            ("open the Whats App please", "WhatsApp"), ("open The Unarchiver app", "The Unarchiver"),
            ("open The Unarchiver", "The Unarchiver"), ("open Figma 2", "Figma 2")
        ] {
            #expect(try route(phrase) == [.launch(expected)], Comment(rawValue: phrase))
        }
    }

    @Test func boundaries() throws {
        let matches = ["Devin", "Devan"]
        #expect(throws: SallyError.self) { try SpokenApp.resolve("Devon", among: matches, allowCorrection: true) }
        #expect(try SpokenApp.resolve("Devon", among: matches + ["Devon"], allowCorrection: true) == "Devon")
        #expect(throws: SallyError.self) { try route("open Terminel") }
        #expect(try route("open Devon", spoken: false) != [.launch("Devin")])
        #expect(try route("open Devon and type hi") != [.launch("Devin"), .type("hi")])
        #expect(try route("open the Notes app and type open Devon") == [.launch("Notes"), .type("open Devon")])
        #expect(try route("open the Terminal app") == [.launch("Terminal")])
        #expect(try route("open my downloads") == [.folder(.downloads)])
        #expect(try route("open spotify.com") == [.visit("https://spotify.com")])
        #expect(try route("type open Devon") == [.type("open Devon")])
        #expect(try route("don't open Spotify") != [.launch("Spotify")])
        #expect(try route("open the first file") != [.launch("Figma")])
        #expect(try route("open Figma 4") != [.launch("Figma 2")])
    }
}
