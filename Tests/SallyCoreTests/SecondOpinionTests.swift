import Testing
@testable import SallyCore

@Suite struct SecondOpinionTests {
    private let apps = { ["Stremio", "Google Chrome", "Finder"] }

    // Mishearings from real recordings, each with what was actually said.
    @Test(arguments: [("Presenter", "Press Enter."), ("Drug this to here", "Drag this to here."), ("Open desk", "Open this."), ("opener", "Open Stremio."),
                      ("Go to attack me and click on the first article in the newest section",
                       "Go to Tech Meme and click on the first article in the newest section.")])
    func replacesNonsense(_ first: String, _ second: String) {
        #expect(SecondOpinion.isDoubtful(first, apps: apps))
        #expect(SecondOpinion.prefers(second, over: first, apps: apps))
    }

    // Both make sense, so only Apple's own uncertainty shows that a word was misheard.
    @Test func rechecksUnsureWords() {
        let first = "Focus on the window under my casa"
        #expect(SecondOpinion.isNeeded(first, confidence: 0.82, apps: apps))
        #expect(!SecondOpinion.isNeeded(first, confidence: 0.95, apps: apps))
        #expect(SecondOpinion.prefers("Focus on the window under my cursor.", over: first, apps: apps))
    }

    @Test(arguments: ["Go back", "Open Stremio", "Open Chrome", "Click on the geek wire article", "Pause video", "Type I'll be there"])
    func trustsClearCommands(_ text: String) {
        #expect(!SecondOpinion.isNeeded(text, confidence: 0.95, apps: apps))
    }

    @Test func refusesUnsafeReplacements() {
        #expect(!SecondOpinion.prefers("Yes.", over: "Yeah so", apps: apps), "Noise must not approve an action")
        #expect(!SecondOpinion.prefers("Click send.", over: "Don't lick send", apps: apps), "A lost “don't” reverses the request")
        #expect(!SecondOpinion.prefers("Close this window.", over: "And then we had lunch", apps: apps), "Unrelated words")
        #expect(!SecondOpinion.prefers("Goodbye.", over: "Go back", apps: apps), "Nonsense must not replace a clear command")
        #expect(!SecondOpinion.prefers("Open Alama.", over: "Open alarm", apps: apps), "No clearer than the first")
    }
}
