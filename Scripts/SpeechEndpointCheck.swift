// Deterministic audio-frame tests. Compile with Sources/Sally/SpeechEngine.swift.
@main struct SpeechEndpointCheck {
    static func main() {
        let hints = SpeechEngine.hints(adding: ["  morning briefing ", "Morning Briefing", " ", "Stremio", "two\nlines"])
        precondition(hints.last == "morning briefing" && hints.filter { $0 == "Stremio" }.count == 1)
        precondition(SpeechEngine.hints(adding: (0..<100).map { "custom \($0)" }).count == 64)
        let endpoint = SpeechEndpoint()
        func speak(_ partial: String) {
            endpoint.update(partial: partial)
            precondition(!endpoint.observe(db: -20, duration: 0.1))
        }
        func silence(_ seconds: Double) -> Bool {
            endpoint.observe(db: -80, duration: seconds)
        }

        speak("Open Google Chrome.")
        precondition(silence(0.18) && endpoint.consume())
        precondition(!endpoint.consume(), "A pause can only trigger once")
        endpoint.update(partial: nil)
        precondition(!endpoint.observe(db: -20, duration: 0.04))
        precondition(!silence(0.38))
        precondition(!endpoint.observe(db: -20, duration: 0.04))
        precondition(!silence(0.38), "Isolated noise bursts must not accumulate")

        speak("open a new")
        precondition(!silence(0.24))
        precondition(silence(0.05))
        speak("open a new tab and go to")
        precondition(!endpoint.consume(), "Speech resumed while the callback was queued")
        precondition(!silence(0.30))
        precondition(silence(0.04) && endpoint.consume())

        for phrase in ["click", "Click Send", "click delete", "click submit", "type blue", "fill name", "search for"] {
            speak(phrase)
            precondition(!silence(0.40), "Premature end of \(phrase)")
            precondition(silence(0.05) && endpoint.consume())
        }

        speak("click on the first article")
        precondition(!silence(0.35))
        speak("click on the first article in the newest section")
        precondition(silence(0.23) && endpoint.consume())

        speak("new tab")
        precondition(silence(0.18))
        endpoint.update(partial: "new tab and")
        precondition(!endpoint.consume(), "A revision supersedes a queued short-command endpoint")
        precondition(silence(0.16) && endpoint.consume())
        print("Verified adaptive pauses, noise rejection, resumed speech and partial revisions.")
    }
}
